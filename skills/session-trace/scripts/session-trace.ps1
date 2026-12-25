# session-trace: что агент OpenCode делал на самом деле - разбор выгрузки сессии (opencode session export)
param(
	[Parameter(Mandatory = $true)][string]$Path,
	[string]$Scenario,
	[string]$Object,
	[string]$OutFile,
	[int]$MaxRows = 300
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$inv = [System.Globalization.CultureInfo]::InvariantCulture

function Stop-WithError([string]$message) {
	[Console]::Error.WriteLine($message)
	exit 2
}

# ---------- Чтение ----------

# ConvertFrom-Json в Windows PowerShell 5.1 не берет большие файлы, поэтому там свой разборщик
function Read-Json([string]$file) {
	$text = [System.IO.File]::ReadAllText($file)
	if ($PSVersionTable.PSVersion.Major -ge 6) { return ConvertFrom-Json $text -AsHashtable -Depth 100 }
	Add-Type -AssemblyName System.Web.Extensions
	$parser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
	$parser.MaxJsonLength = [int]::MaxValue
	$parser.RecursionLimit = 1000
	return $parser.DeserializeObject($text)
}

function Get-Short([string]$text, [int]$limit = 110) {
	$line = ($text -replace '\s+', ' ').Trim()
	if ($line.Length -gt $limit) { $line = $line.Substring(0, $limit - 3) + "..." }
	return $line.Replace('|', '\|').Replace('`', "'")
}

function Get-Clock($ms) {
	if ($null -eq $ms) { return "" }
	return ([datetime]'1970-01-01T00:00:00Z').ToUniversalTime().AddMilliseconds([double]$ms).ToLocalTime().ToString("HH:mm:ss")
}

function Format-Size([double]$chars) {
	if ($chars -ge 1000) { return ($chars / 1000).ToString("0.0", $inv) + " тыс." }
	return [string][int]$chars
}

function Get-ContentText($content) {
	$parts = foreach ($item in @($content)) { if ($item -and $item["type"] -eq "text") { [string]$item["text"] } }
	return (@($parts) -join "`n")
}

$files = New-Object System.Collections.Generic.List[string]
foreach ($part in ($Path -split ';')) {
	$part = $part.Trim().Trim('"')
	if (-not $part) { continue }
	if (Test-Path -LiteralPath $part -PathType Container) {
		Get-ChildItem -LiteralPath $part -Filter *.json -File | Sort-Object Name | ForEach-Object { $files.Add($_.FullName) }
	} elseif (Test-Path -LiteralPath $part -PathType Leaf) {
		$files.Add((Resolve-Path -LiteralPath $part).ProviderPath)
	} else { Stop-WithError "Не найдено: $part" }
}
if ($files.Count -eq 0) { Stop-WithError "В указанной папке нет файлов .json" }

$setRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../../.."))
$scenarioFile = Join-Path $setRoot "rules/workflow/1c-scenarios.json"
$expected = $null
if ($Scenario) {
	if (-not (Test-Path -LiteralPath $scenarioFile)) { Stop-WithError "Нет списка ожиданий: $scenarioFile" }
	$all = Read-Json $scenarioFile
	$expected = $all["scenarios"][$Scenario]
	if (-not $expected) { Stop-WithError ("Сценария «$Scenario» нет. Есть: " + ((@($all["scenarios"].Keys) | Sort-Object) -join ", ")) }
}

# ---------- Разбор одного вызова ----------

$scriptPattern = '(?i)skills[\\/]+([\w.-]+)[\\/]+scripts[\\/]+([\w.-]+?)\.(ps1|py)\b'
$rulePattern = '(?i)(?:^|[\\/"''\s])rules[\\/]+([\w-]+[\\/]+[\w.-]+\.md)'
$ownCodePattern = '(?i)\b(python3?|py)(\.exe)?\s+(-\S+\s+)*(-c\b|-\s*<<|-\s*$)|\bnode(\.exe)?\s+(-e|--eval)\b|-EncodedCommand\b|\b(powershell|pwsh)(\.exe)?\b.*\s-(c|Command)\b'
$searchPattern = '(?i)(^|[\s;|&(])(rg|grep|findstr|Select-String|sls)(\.exe)?\s'
$policyPattern = '(?i)PSSecurityException|about_Execution_Policies|UnauthorizedAccess\b|выполнение сценариев отключено|running scripts is disabled'
$crashPattern = '(?i)FullyQualifiedErrorId|Traceback \(most recent call last\)|CommandNotFoundException'
$emptyPattern = '(?i)не найден[оаы]?\b|ничего не знает'
# У этих скриптов код 1 - найденные замечания, а не сбой
$findingsPattern = '(?i)validate$|^doc-terms$|^bsp-api$'

function Get-InputLabel([string]$tool, $data) {
	if ($data -isnot [System.Collections.IDictionary]) { return "" }
	switch ($tool) {
		"skill" { return [string]$data["id"] }
		"shell" { return [string]$data["command"] }
		"read" { return [string]$data["path"] }
		"write" { return [string]$data["path"] }
		"edit" { return [string]$data["path"] }
		"subagent" { return ([string]$data["agent"] + ": " + [string]$data["description"]) }
		"patch" { return ((Get-PatchedFiles ([string]$data["patchText"])) -join ", ") }
	}
	$pairs = foreach ($key in $data.Keys) {
		$value = $data[$key]
		if ($null -eq $value) { continue }
		if ($value -is [string] -or $value -is [ValueType]) { "$key=" + (Get-Short ([string]$value) 60) }
	}
	return (@($pairs) -join "; ")
}

function Get-PatchedFiles([string]$patch) {
	return @([regex]::Matches($patch, '(?m)^\*\*\* (?:Add|Update|Move to)(?: File)?: (.+?)\s*$') | ForEach-Object { $_.Groups[1].Value })
}

function Read-Call($part, $message) {
	$state = $part["state"]
	$tool = [string]$part["name"]
	$data = $state["input"]
	$meta = $state["metadata"]
	$status = [string]$state["status"]
	$text = Get-ContentText $state["content"]
	$note = ""
	$result = "сделано"
	if ($status -eq "error") {
		$result = "сбой"
		$note = Get-Short ([string]$state["error"]["message"]) 120
	} elseif ($status -ne "completed") {
		$result = "не завершен"
	}
	$scripts = @()
	$rules = @()
	$written = @()
	$ownCode = $false
	$search = $tool -eq "grep"
	if ($tool -eq "shell" -and $data -is [System.Collections.IDictionary]) {
		$command = [string]$data["command"]
		$scripts = @([regex]::Matches($command, $scriptPattern) | ForEach-Object { [pscustomobject]@{ Skill = $_.Groups[1].Value.ToLower(); Name = $_.Groups[2].Value.ToLower() } })
		$rules = @([regex]::Matches($command, $rulePattern) | ForEach-Object { $_.Groups[1].Value })
		$ownCode = $scripts.Count -eq 0 -and $command -match $ownCodePattern
		$search = -not $ownCode -and $scripts.Count -eq 0 -and $command -match $searchPattern
		# Команда с ненулевым кодом возврата записана как completed: сбой виден только по metadata.exit
		$exit = $null
		if ($meta) { $exit = $meta["exit"] }
		if ($result -eq "сделано") {
			if ($text -match $policyPattern) { $result = "сбой"; $note = "запуск сценариев запрещен политикой Windows" }
			elseif ($meta -and $meta["timeout"]) { $result = "сбой"; $note = "не уложился в отведенное время" }
			elseif ($meta -and $meta["status"] -eq "running") { $result = "не завершен"; $note = "ушел в фон, итог по этому вызову не виден" }
			elseif ($text -match $crashPattern) { $result = "сбой"; $note = "ошибка выполнения" + $(if ($null -ne $exit) { ", код $exit" }) }
			elseif ($null -ne $exit -and [int]$exit -ne 0) {
				if ([int]$exit -eq 1 -and $scripts.Count -gt 0 -and @($scripts | Where-Object { $_.Name -notmatch $findingsPattern }).Count -eq 0) { $note = "код 1: есть замечания или не найден вход" }
				elseif ([int]$exit -eq 1 -and $search) { $note = "ничего не найдено (код 1)" }
				else { $result = "сбой"; $note = "код $exit" }
			} elseif ($meta -and ($meta["signal"] -or $meta["killed"])) { $result = "сбой"; $note = "прерван" }
		}
	} elseif ($tool -eq "read" -and $data -is [System.Collections.IDictionary]) {
		$rules = @([regex]::Matches([string]$data["path"], $rulePattern) | ForEach-Object { $_.Groups[1].Value })
	} elseif ($tool -in @("write", "edit") -and $data -is [System.Collections.IDictionary]) {
		$written = @([string]$data["path"])
	} elseif ($tool -eq "patch" -and $data -is [System.Collections.IDictionary]) {
		$written = @(Get-PatchedFiles ([string]$data["patchText"]))
	}
	$empty = $false
	if ($tool -like "onec_*" -and $tool -ne "onec_check_code" -and $result -eq "сделано") {
		$head = $text.Substring(0, [Math]::Min(400, $text.Length))
		$empty = $head -match $emptyPattern
		if ($empty) { $note = "пустой ответ" }
	}
	$duration = $null
	$time = $part["time"]
	if ($time["completed"]) {
		$begin = $time["ran"]
		if (-not $begin) { $begin = $time["created"] }
		$duration = ([double]$time["completed"] - [double]$begin) / 1000
	}
	$child = $null
	if ($tool -eq "subagent" -and $meta) { $child = [string]$meta["sessionID"] }
	$label = Get-InputLabel $tool $data
	return [pscustomobject]@{
		Time = [double]$time["created"]; Agent = [string]$message["agent"]; Tool = $tool; Label = $label
		Result = $result; Note = $note; Duration = $duration; Size = $text.Length
		Scripts = $scripts; Rules = @($rules | ForEach-Object { ($_ -replace '[\\/]+', '/').ToLower() }); Written = $written
		OwnCode = $ownCode; Search = $search; Empty = $empty; Child = $child
		Key = [string]$message["agent"] + "|" + $tool + "|" + $label; Repeat = $false
	}
}

# ---------- Разбор сессии ----------

function Read-Session([string]$file) {
	try { $root = Read-Json $file } catch { Stop-WithError "Не читается как JSON: $file. $($_.Exception.Message)" }
	if ($root -isnot [System.Collections.IDictionary] -or -not $root["info"] -or $null -eq $root["messages"]) {
		Stop-WithError "Это не выгрузка сессии OpenCode: $file. Нужен вывод команды opencode session export."
	}
	$calls = New-Object System.Collections.Generic.List[object]
	$loaded = New-Object System.Collections.Generic.List[object]
	$problems = New-Object System.Collections.Generic.List[string]
	$tokens = @{ input = 0.0; output = 0.0; reasoning = 0.0; read = 0.0; write = 0.0 }
	$peak = 0.0; $steps = 0; $compactions = 0; $retries = 0; $garbled = $false
	foreach ($message in @($root["messages"])) {
		switch ([string]$message["type"]) {
			"user" {
				if ([string]$message["text"] -match '[╨╤][^\s]') { $garbled = $true }
				foreach ($skill in @($message["skills"])) { if ($skill) { $loaded.Add([pscustomobject]@{ Id = [string]$skill["id"]; How = "назван пользователем"; Ok = $true }) } }
			}
			"skill" { $loaded.Add([pscustomobject]@{ Id = [string]$message["skill"]; How = "назван пользователем"; Ok = $true }) }
			"compaction" { if ($message["status"] -eq "completed") { $compactions++ } }
			"idle" {
				if ($message["outcome"] -ne "succeeded") {
					$reason = if ($message["error"]) { ": " + (Get-Short ([string]$message["error"]["message"]) 120) } else { "" }
					$outcome = if ($message["outcome"] -eq "failed") { "ход завершился ошибкой" } else { "ход прерван" }
					$problems.Add((Get-Clock $message["time"]["created"]) + " " + $outcome + $reason)
				}
			}
			"assistant" {
				$steps++
				if ($message["retry"]) { $retries++ }
				$usage = $message["tokens"]
				if ($usage) {
					$tokens.input += [double]$usage["input"]; $tokens.output += [double]$usage["output"]; $tokens.reasoning += [double]$usage["reasoning"]
					$tokens.read += [double]$usage["cache"]["read"]; $tokens.write += [double]$usage["cache"]["write"]
					$peak = [Math]::Max($peak, [double]$usage["input"] + [double]$usage["cache"]["read"] + [double]$usage["cache"]["write"])
				}
				foreach ($part in @($message["content"])) {
					if (-not $part -or $part["type"] -ne "tool") { continue }
					$data = $part["state"]["input"]
					if ($data -is [System.Collections.IDictionary] -and [string]$data["redacted"] -like "tool-input:*") {
						Stop-WithError "Выгрузка обезличена (--sanitize): входы вызовов скрыты, разбирать нечего. Выгрузите сессию без этого ключа: $file"
					}
					$call = Read-Call $part $message
					$calls.Add($call)
					if ($call.Tool -eq "skill") { $loaded.Add([pscustomobject]@{ Id = $call.Label; How = "выбран моделью"; Ok = $call.Result -eq "сделано" }) }
					elseif ($call.Tool -eq "read" -and $call.Label -match '(?i)skills[\\/]+([\w.-]+)[\\/]+SKILL\.md$') { $loaded.Add([pscustomobject]@{ Id = $Matches[1]; How = "прочитан как файл"; Ok = $call.Result -eq "сделано" }) }
				}
			}
		}
	}
	$info = $root["info"]
	return [pscustomobject]@{
		Id = [string]$info["id"]; Parent = [string]$info["parentID"]; Title = [string]$info["title"]; File = $file
		Agent = [string]$info["agent"]; Model = $(if ($info["model"]) { [string]$info["model"]["providerID"] + "/" + [string]$info["model"]["id"] } else { "" })
		Started = $info["time"]["created"]; Calls = $calls; Loaded = $loaded; Problems = $problems; Tokens = $tokens; Peak = $peak
		Steps = $steps; Compactions = $compactions; Retries = $retries; Garbled = $garbled
	}
}

$sessions = [ordered]@{}
foreach ($file in $files) {
	$session = Read-Session $file
	if (-not $sessions.Contains($session.Id)) { $sessions[$session.Id] = $session }
}
# Сессия без родителя среди файлов - главная, остальные присоединяются к ней
$roots = @($sessions.Values | Where-Object { -not $_.Parent -or -not $sessions.Contains($_.Parent) })

function Get-Family($root) {
	$family = New-Object System.Collections.Generic.List[object]
	$queue = New-Object System.Collections.Queue
	$queue.Enqueue($root)
	while ($queue.Count) {
		$current = $queue.Dequeue()
		$family.Add($current)
		foreach ($other in $sessions.Values) { if ($other.Parent -eq $current.Id) { $queue.Enqueue($other) } }
	}
	return $family
}

# ---------- Отчет ----------

$out = New-Object System.Text.StringBuilder
function Add-Line([string]$line = "") { [void]$out.AppendLine($line) }

function Get-StepStatus($step, $calls, $loaded) {
	$names = @($step["any"])
	switch ([string]$step["kind"]) {
		"навык" { $hits = @($loaded | Where-Object { $names -contains $_.Id }); $good = @($hits | Where-Object { $_.Ok }) }
		"скрипт" { $hits = @($calls | Where-Object { @($_.Scripts | Where-Object { $names -contains $_.Name }).Count -gt 0 }); $good = @($hits | Where-Object { $_.Result -eq "сделано" }) }
		"правило" { $hits = @($calls | Where-Object { @($_.Rules | Where-Object { $names -contains $_ }).Count -gt 0 }); $good = @($hits | Where-Object { $_.Result -eq "сделано" }) }
		"инструмент" { $hits = @($calls | Where-Object { $names -contains $_.Tool }); $good = @($hits | Where-Object { $_.Result -eq "сделано" }) }
		"файл" {
			$masks = @($names | ForEach-Object { $_.Replace("{object}", $(if ($Object) { [System.Management.Automation.WildcardPattern]::Escape($Object) } else { "" })) })
			$hits = @($calls | Where-Object { $call = $_; @($call.Written | Where-Object { $leaf = ($_ -split '[\\/]')[-1]; @($masks | Where-Object { $leaf -like $_ }).Count -gt 0 }).Count -gt 0 })
			$good = @($hits | Where-Object { $_.Result -eq "сделано" })
			if ($hits.Count -eq 0) {
				$words = @($masks | ForEach-Object { ($_ -split '\*')[0] } | Where-Object { $_ })
				$mention = @($calls | Where-Object { $call = $_; $call.Tool -eq "shell" -and $call.Result -eq "сделано" -and @($words | Where-Object { $call.Label.Contains($_) }).Count -gt 0 })
				if ($mention.Count) { return "проверить", "имя есть в команде, запись файла не видна" }
			}
		}
		default { Stop-WithError ("Неизвестный вид шага в списке ожиданий: " + $step["kind"]) }
	}
	if ($good.Count) {
		if ($good.Count -lt $hits.Count) { return "сделано", "удачно $($good.Count) из $($hits.Count)" }
		return "сделано", ""
	}
	if ($hits.Count) { return "сбой", $(if ($hits[-1].PSObject.Properties["Note"]) { $hits[-1].Note } else { "не загрузился" }) }
	return "пропущено", ""
}

Add-Line "# Трасса работы агента"
Add-Line
Add-Line "Построено скриптом по записи OpenCode. Показывает, что использовалось, а не то, насколько хорош результат."
Add-Line

$allLoaded = New-Object System.Collections.Generic.HashSet[string]
foreach ($root in $roots) {
	$family = @(Get-Family $root)
	$calls = @($family | ForEach-Object { $_.Calls } | Sort-Object Time)
	$loaded = @($family | ForEach-Object { $_.Loaded })
	foreach ($item in $loaded) { if ($item.Ok) { [void]$allLoaded.Add($item.Id) } }
	foreach ($call in $calls) { foreach ($script in $call.Scripts) { [void]$allLoaded.Add($script.Skill) } }

	Add-Line ("## " + $(if ($root.Title) { (Get-Short $root.Title 90).Replace("\|", "|") } else { $root.Id }))
	Add-Line
	Add-Line ("Сессия ``$($root.Id)``, начало " + ([datetime]'1970-01-01T00:00:00Z').ToUniversalTime().AddMilliseconds([double]$root.Started).ToLocalTime().ToString("yyyy-MM-dd HH:mm") + ", модель ``$($root.Model)``, файлов записи: $($family.Count).")
	Add-Line

	$warnings = New-Object System.Collections.Generic.List[string]
	if ($root.Parent) { $warnings.Add("Это сессия субагента, основная (``$($root.Parent)``) не передана.") }
	foreach ($call in $calls) {
		if ($call.Child -and -not $sessions.Contains($call.Child)) { $warnings.Add("Нет записи субагента «$(Get-Short $call.Label 60)»: его вызовы не учтены. Выгрузите ``$($call.Child)`` и повторите разбор.") }
	}
	if (@($family | Where-Object { $_.Garbled }).Count) { $warnings.Add("Русский текст в записи испорчен кодировкой: имена файлов и «пустые ответы» могут не распознаться. Выгрузите через cmd /c.") }
	if (@($calls | Where-Object { $_.Tool -eq "execute" }).Count) { $warnings.Add("Есть вызовы ``execute``: инструменты, вызванные внутри кода, отдельно не видны.") }
	if (@($calls | Where-Object { $_.Tool -eq "shell" -and $_.Label -match '(?i)-(ExecutionPolicy|ep|ex)\s+(Bypass|Unrestricted)' }).Count) { $warnings.Add("Агент обходил запрет на сценарии ключом запуска: набор это запрещает.") }
	foreach ($session in $family) { foreach ($problem in $session.Problems) { $warnings.Add($problem) } }
	if ($warnings.Count) {
		Add-Line "**Внимание**"
		foreach ($warning in @($warnings | Select-Object -Unique)) { Add-Line "- $warning" }
		Add-Line
	}

	$onec = @($calls | Where-Object { $_.Tool -like "onec_*" })
	$scriptCalls = @($calls | Where-Object { $_.Scripts.Count })
	$ownCode = @($calls | Where-Object { $_.OwnCode })
	$searches = @($calls | Where-Object { $_.Search })
	$seen = New-Object System.Collections.Generic.HashSet[string]
	foreach ($call in $calls) {
		if ($call.Written.Count) { $seen.Clear(); continue }
		if (-not $seen.Add($call.Key)) { $call.Repeat = $true }
	}
	$repeats = @($calls | Where-Object { $_.Repeat })
	# Навык со скриптом загружен, но ни один его скрипт не отработал
	$idleSkills = @($loaded | Where-Object { $_.Ok } | ForEach-Object { $_.Id } | Sort-Object -Unique | Where-Object {
		$id = $_
		(Test-Path -LiteralPath (Join-Path $setRoot "skills/$id/scripts")) -and
		@($scriptCalls | Where-Object { $_.Result -eq "сделано" -and @($_.Scripts | Where-Object { $_.Skill -eq $id }).Count }).Count -eq 0
	})

	$steps = @()
	$order = 0
	if ($expected) {
		$steps = @(foreach ($step in @($expected["steps"])) {
			$status, $note = Get-StepStatus $step $calls $loaded
			$order++
			[pscustomobject]@{ Order = $order; Kind = $step["kind"]; Name = (@($step["any"]) -join " или ").Replace("{object}", $Object); When = [string]$step["when"]; Status = $status; Note = $note }
		})
	}
	$must = @($steps | Where-Object { -not $_.When })
	$done = @($must | Where-Object { $_.Status -eq "сделано" })

	Add-Line "### Показатели"
	Add-Line
	Add-Line "| Показатель | Значение |"
	Add-Line "|---|---|"
	if ($must.Count) { Add-Line ("| Охват сценария «$Scenario» | $($done.Count) из $($must.Count) (" + [int](100 * $done.Count / $must.Count) + "%) |") }
	Add-Line ("| Навыки: загружено | " + @($loaded | Where-Object { $_.Ok } | ForEach-Object { $_.Id } | Sort-Object -Unique).Count + " |")
	Add-Line ("| Навыки вхолостую (ни один скрипт не отработал) | " + $(if ($idleSkills.Count) { "$($idleSkills.Count): " + ($idleSkills -join ", ") } else { "0" }) + " |")
	Add-Line ("| Запуски скриптов: всего / сбои | $($scriptCalls.Count) / " + @($scriptCalls | Where-Object { $_.Result -eq "сбой" }).Count + " |")
	Add-Line ("| Вызовы onec: всего / сбои / пустые ответы | $($onec.Count) / " + @($onec | Where-Object { $_.Result -eq "сбой" }).Count + " / " + @($onec | Where-Object { $_.Empty }).Count + " |")
	Add-Line ("| Свой код вместо навыка (возможный обход) | $($ownCode.Count) |")
	Add-Line ("| Поиск вручную / поиск через onec | $($searches.Count) / " + @($onec | Where-Object { $_.Tool -in @("onec_code_search", "onec_find_callers") }).Count + " |")
	Add-Line ("| Повторы того же вызова без правок между ними | $($repeats.Count) |")
	$sum = @{}
	foreach ($key in "input", "output", "reasoning", "read", "write") { $sum[$key] = 0.0; foreach ($session in $family) { $sum[$key] += $session.Tokens[$key] } }
	Add-Line ("| Токены: вход новый / из кэша / выход | " + (Format-Size ($sum.input + $sum.write)) + " / " + (Format-Size $sum.read) + " / " + (Format-Size ($sum.output + $sum.reasoning)) + " |")
	Add-Line ("| Наибольший контекст / сжатий контекста | " + (Format-Size (($family | Measure-Object Peak -Maximum).Maximum)) + " / " + ($family | Measure-Object Compactions -Sum).Sum + " |")
	Add-Line ("| Шагов модели / повторных обращений к модели | " + ($family | Measure-Object Steps -Sum).Sum + " / " + ($family | Measure-Object Retries -Sum).Sum + " |")
	Add-Line

	if ($steps.Count) {
		Add-Line "### Ожидалось и сделано"
		Add-Line
		Add-Line "| Вид | Что | Итог | Примечание |"
		Add-Line "|---|---|---|---|"
		foreach ($step in ($steps | Sort-Object @{ Expression = { [bool]$_.When } }, @{ Expression = { @("сбой", "пропущено", "проверить", "сделано").IndexOf($_.Status) } }, Order)) {
			$status = if ($step.Status -eq "сделано") { "сделано" } elseif ($step.When -and $step.Status -eq "пропущено") { "не было" } else { "**$($step.Status)**" }
			$notes = @($(if ($step.When) { "нужно, если " + $step.When }), $step.Note | Where-Object { $_ }) -join "; "
			Add-Line ("| $($step.Kind) | ``$($step.Name)`` | $status | $notes |")
		}
		Add-Line
	}

	if ($loaded.Count) {
		Add-Line "### Навыки"
		Add-Line
		Add-Line "| Навык | Как загружен | Раз | Запусков скриптов / сбоев |"
		Add-Line "|---|---|---|---|"
		foreach ($group in ($loaded | Group-Object Id | Sort-Object Name)) {
			$runs = @($scriptCalls | Where-Object { @($_.Scripts | Where-Object { $_.Skill -eq $group.Name }).Count })
			$how = (@($group.Group | ForEach-Object { $_.How + $(if (-not $_.Ok) { " (сбой)" }) }) | Select-Object -Unique) -join ", "
			Add-Line ("| ``$($group.Name)`` | $how | $($group.Count) | $($runs.Count) / " + @($runs | Where-Object { $_.Result -eq "сбой" }).Count + " |")
		}
		Add-Line
	}
	$rulesRead = @($calls | Where-Object { $_.Result -eq "сделано" } | ForEach-Object { $_.Rules } | Sort-Object -Unique)
	Add-Line ("**Прочитанные правила:** " + $(if ($rulesRead.Count) { ($rulesRead | ForEach-Object { "``$_``" }) -join ", " } else { "нет" }) + ". Подключенные через ``instructions`` в записи не видны.")
	Add-Line

	if ($calls.Count) {
		Add-Line "### Инструменты"
		Add-Line
		Add-Line "| Инструмент | Вызовов | Сбоев | Ответы, символов | Время, с |"
		Add-Line "|---|---|---|---|---|"
		foreach ($group in ($calls | Group-Object Tool | Sort-Object { -($_.Group | Measure-Object Size -Sum).Sum })) {
			Add-Line ("| ``$($group.Name)`` | $($group.Count) | " + @($group.Group | Where-Object { $_.Result -eq "сбой" }).Count + " | " + (Format-Size ($group.Group | Measure-Object Size -Sum).Sum) + " | " + ([double]($group.Group | Measure-Object Duration -Sum).Sum).ToString("0.0", $inv) + " |")
		}
		Add-Line
	}

	$attention = @($calls | Where-Object { $_.Result -ne "сделано" -or $_.Empty -or $_.OwnCode -or $_.Repeat })
	if ($attention.Count) {
		Add-Line "### Посмотреть глазами"
		Add-Line
		Add-Line "| Время | Инструмент | Вход | Почему |"
		Add-Line "|---|---|---|---|"
		foreach ($call in ($attention | Select-Object -First 60)) {
			$why = @($(if ($call.Result -ne "сделано") { $call.Result }), $call.Note, $(if ($call.OwnCode) { "свой код" }), $(if ($call.Repeat) { "повтор" }) | Where-Object { $_ }) -join ", "
			Add-Line ("| $(Get-Clock $call.Time) | ``$($call.Tool)`` | $(Get-Short $call.Label) | $why |")
		}
		if ($attention.Count -gt 60) { Add-Line; Add-Line "Показано 60 из $($attention.Count)." }
		Add-Line
	}

	if ($calls.Count -and $MaxRows -gt 0) {
		Add-Line "### Лента"
		Add-Line
		Add-Line "| Время | Агент | Инструмент | Вход | Итог | С | Символов |"
		Add-Line "|---|---|---|---|---|---|---|"
		foreach ($call in ($calls | Select-Object -First $MaxRows)) {
			$seconds = if ($null -ne $call.Duration) { $call.Duration.ToString("0.0", $inv) } else { "" }
			Add-Line ("| $(Get-Clock $call.Time) | $($call.Agent) | ``$($call.Tool)`` | $(Get-Short $call.Label) | $($call.Result) | $seconds | $($call.Size) |")
		}
		if ($calls.Count -gt $MaxRows) { Add-Line; Add-Line "Показано $MaxRows из $($calls.Count), остальное - через ``-MaxRows``." }
		Add-Line
	}
}

if ($roots.Count -gt 1) {
	$never = @(Get-ChildItem -LiteralPath (Join-Path $setRoot "skills") -Directory | ForEach-Object { $_.Name } | Where-Object { -not $allLoaded.Contains($_) })
	Add-Line "## Навыки, которые ни разу не использовались"
	Add-Line
	Add-Line ("По $($roots.Count) сессиям: " + $(if ($never.Count) { ($never | ForEach-Object { "``$_``" }) -join ", " } else { "таких нет" }) + ". Сначала проверьте, были ли подходящие задачи.")
}

$report = $out.ToString().TrimEnd() + "`n"
if ($OutFile) {
	$target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
	[System.IO.File]::WriteAllText($target, $report, (New-Object System.Text.UTF8Encoding($false)))
	Write-Output "Отчет: $target"
	Write-Output "Сессий: $($roots.Count), файлов записи: $($files.Count)"
} else { Write-Output $report }
exit 0
