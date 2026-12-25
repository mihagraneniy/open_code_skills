# role-access: кто и что может делать с объектом 1С - сводка по правам всех ролей выгрузки
param(
	[Parameter(Mandatory = $true)][string]$ConfigPath,
	[Parameter(Mandatory = $true)][string]$Object,
	[string]$Role,
	[int]$MaxCondition = 400,
	[string]$OutFile
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Stop-WithError([string]$message) {
	[Console]::Error.WriteLine($message)
	exit 2
}

# Вид в выгрузке -> вид по-русски, папка выгрузки
$kinds = [ordered]@{
	Catalog = "Справочник", "Catalogs"; Document = "Документ", "Documents"
	InformationRegister = "РегистрСведений", "InformationRegisters"; AccumulationRegister = "РегистрНакопления", "AccumulationRegisters"
	AccountingRegister = "РегистрБухгалтерии", "AccountingRegisters"; CalculationRegister = "РегистрРасчета", "CalculationRegisters"
	Constant = "Константа", "Constants"; Report = "Отчет", "Reports"; DataProcessor = "Обработка", "DataProcessors"
	ChartOfAccounts = "ПланСчетов", "ChartsOfAccounts"; ChartOfCharacteristicTypes = "ПланВидовХарактеристик", "ChartsOfCharacteristicTypes"
	ChartOfCalculationTypes = "ПланВидовРасчета", "ChartsOfCalculationTypes"; ExchangePlan = "ПланОбмена", "ExchangePlans"
	BusinessProcess = "БизнесПроцесс", "BusinessProcesses"; Task = "Задача", "Tasks"
	DocumentJournal = "ЖурналДокументов", "DocumentJournals"; Sequence = "Последовательность", "Sequences"
	CommonForm = "ОбщаяФорма", "CommonForms"; CommonCommand = "ОбщаяКоманда", "CommonCommands"
	CommonAttribute = "ОбщийРеквизит", "CommonAttributes"; SessionParameter = "ПараметрСеанса", "SessionParameters"
	FilterCriterion = "КритерийОтбора", "FilterCriteria"; Subsystem = "Подсистема", "Subsystems"
	WebService = "WebСервис", "WebServices"; HTTPService = "HTTPСервис", "HTTPServices"
	IntegrationService = "СервисИнтеграции", "IntegrationServices"
}
$rightNames = [ordered]@{
	Read = "Чтение"; Insert = "Добавление"; Update = "Изменение"; Delete = "Удаление"
	Posting = "Проведение"; UndoPosting = "Отмена проведения"; Start = "Старт"; Execute = "Выполнение"
	Use = "Использование"; Get = "Получение"; Set = "Установка"; View = "Просмотр"; Edit = "Редактирование"
	InputByString = "Ввод по строке"; TotalsControl = "Управление итогами"
}
$interactiveNames = [ordered]@{
	InteractiveInsert = "добавление"; InteractiveSetDeletionMark = "пометка удаления"; InteractiveClearDeletionMark = "снятие пометки"
	InteractiveDelete = "удаление"; InteractiveDeleteMarked = "удаление помеченных"; InteractivePosting = "проведение"
	InteractivePostingRegular = "неоперативное проведение"; InteractiveUndoPosting = "отмена проведения"
	InteractiveChangeOfPosted = "изменение проведенных"; InteractiveStart = "старт"; InteractiveActivate = "активация"
	InteractiveExecute = "выполнение"; InteractiveDeletePredefinedData = "удаление предопределенных"
	InteractiveSetDeletionMarkPredefinedData = "пометка предопределенных"
	InteractiveClearDeletionMarkPredefinedData = "снятие пометки предопределенных"
	InteractiveDeleteMarkedPredefinedData = "удаление помеченных предопределенных"
}
$partNames = @{
	StandardAttribute = "Стандартный реквизит"; Attribute = "Реквизит"; TabularSection = "Табличная часть"; Dimension = "Измерение"
	Resource = "Ресурс"; AddressingAttribute = "Реквизит адресации"; Command = "Команда"; Operation = "Операция"
	URLTemplate = "Шаблон URL"; Method = "Метод"; IntegrationServiceChannel = "Канал"; Subsystem = "Подсистема"
}

# --- Что ищем ---
if (-not (Test-Path -LiteralPath $ConfigPath)) { Stop-WithError "Путь не найден: $ConfigPath" }
$root = (Resolve-Path -LiteralPath $ConfigPath).ProviderPath
if (Test-Path -LiteralPath $root -PathType Leaf) { $root = Split-Path $root -Parent }
$rolesDir = Join-Path $root "Roles"
if (-not (Test-Path -LiteralPath $rolesDir -PathType Container)) { Stop-WithError "В выгрузке нет папки Roles: $root" }

$dot = $Object.IndexOf(".")
if ($dot -lt 1 -or $dot -eq $Object.Length - 1) { Stop-WithError "Укажите объект с видом: Документ.Имя или Document.Имя" }
$kindArg = $Object.Substring(0, $dot)
$name = $Object.Substring($dot + 1)
$kind = $null
foreach ($k in $kinds.Keys) { if ($k -eq $kindArg -or $kinds[$k][0] -eq $kindArg) { $kind = $k } }
if (-not $kind) {
	if (@("Enum", "Перечисление", "CommonModule", "ОбщийМодуль", "FunctionalOption", "ФункциональнаяОпция", "DefinedType", "ОпределяемыйТип") -contains $kindArg) {
		Stop-WithError "У объектов вида $kindArg прав в ролях нет."
	}
	Stop-WithError "Неизвестный вид объекта: $kindArg"
}
$kindRu = $kinds[$kind][0]
$objectDir = Join-Path $root $kinds[$kind][1]
$objectXml = $null
if (Test-Path -LiteralPath $objectDir) {
	$found = @(Get-ChildItem -LiteralPath $objectDir -Filter "*.xml" -File | Where-Object { $_.BaseName -eq $name })
	if ($found.Count) { $objectXml = $found[0].FullName; $name = $found[0].BaseName }
}
$fullName = "$kind.$name"
$marker = "<name>$fullName"

function Get-Synonym([string]$path) {
	if (-not $path -or -not (Test-Path -LiteralPath $path)) { return "" }
	$text = [System.IO.File]::ReadAllText($path)
	$block = [regex]::Match($text, '(?s)<Synonym>(.*?)</Synonym>')
	if (-not $block.Success) { return "" }
	$ru = [regex]::Match($block.Groups[1].Value, '(?s)<v8:lang>ru</v8:lang>\s*<v8:content>(.*?)</v8:content>')
	if ($ru.Success) { return [System.Net.WebUtility]::HtmlDecode($ru.Groups[1].Value).Trim() }
	return ""
}

function Get-PartName([string]$tail) {
	# "TabularSection.Товары.Attribute.Цена" -> "Табличная часть Товары, Реквизит Цена"
	$p = $tail.Split(".")
	$result = @()
	for ($i = 0; $i -lt $p.Count; $i += 2) {
		$label = if ($partNames.ContainsKey($p[$i])) { $partNames[$p[$i]] } else { $p[$i] }
		if ($i + 1 -lt $p.Count) { $label += " " + $p[$i + 1] }
		$result += $label
	}
	return $result -join ", "
}

function Get-RightName([string]$right) {
	if ($rightNames.Contains($right)) { return $rightNames[$right] }
	if ($interactiveNames.Contains($right)) { return "Интерактивно: " + $interactiveNames[$right] }
	return $right
}

# --- Чтение ролей ---
$total = 0
$rows = @()        # роли с правами на сам объект
$nested = @()      # права на части объекта
$conditions = New-Object 'System.Collections.Specialized.OrderedDictionary' ([StringComparer]::Ordinal)
$unread = @()
$newObjects = @()
foreach ($dir in Get-ChildItem -LiteralPath $rolesDir -Directory | Sort-Object Name) {
	if ($Role -and $dir.Name -ne $Role) { continue }
	$file = Join-Path $dir.FullName "Ext\Rights.xml"
	if (-not (Test-Path -LiteralPath $file)) { continue }
	$total++
	$text = [System.IO.File]::ReadAllText($file)
	if ($text.Contains("<setForNewObjects>true</setForNewObjects>")) { $newObjects += $dir.Name }
	$byDefault = -not $text.Contains("<setForAttributesByDefault>false</setForAttributesByDefault>")
	$pos = 0
	$row = $null
	while (($pos = $text.IndexOf($marker, $pos, [StringComparison]::Ordinal)) -ge 0) {
		$next = $text[$pos + $marker.Length]
		if ($next -ne "<" -and $next -ne ".") { $pos += $marker.Length; continue }
		$from = $text.LastIndexOf("<object>", $pos, [StringComparison]::Ordinal)
		$to = $text.IndexOf("</object>", $pos, [StringComparison]::Ordinal)
		if ($from -lt 0 -or $to -lt 0) { $unread += $dir.Name; break }
		$to += "</object>".Length
		$pos = $to
		try { $block = ([xml]$text.Substring($from, $to - $from)).DocumentElement } catch { $unread += $dir.Name; continue }
		$tail = $block.SelectSingleNode("name").InnerText.Substring($fullName.Length).TrimStart(".")
		$given = [ordered]@{}
		foreach ($right in $block.SelectNodes("right")) {
			$rightName = $right.SelectSingleNode("name").InnerText
			$given[$rightName] = $right.SelectSingleNode("value").InnerText -eq "true"
			if ($tail -or -not $given[$rightName]) { continue }
			foreach ($limit in $right.SelectNodes("restrictionByCondition")) {
				$conditionNode = $limit.SelectSingleNode("condition")
				if (-not $conditionNode) { continue }
				$fields = @($limit.SelectNodes("field") | ForEach-Object { $_.InnerText })
				$condition = ($conditionNode.InnerText -replace '\s+', ' ').Trim()
				if ($fields.Count) { $condition = "[поля: " + ($fields -join ", ") + "] " + $condition }
				if (-not $conditions.Contains($condition)) { $conditions[$condition] = New-Object System.Collections.ArrayList }
				$number = @($conditions.Keys).IndexOf($condition) + 1
				[void]$conditions[$condition].Add([pscustomobject]@{ Role = $dir.Name; Right = $rightName })
				if (-not $row) { $row = @{ Role = $dir.Name; Rights = $null; Limits = @{} } }
				if (-not $row.Limits.ContainsKey($rightName)) { $row.Limits[$rightName] = @() }
				$row.Limits[$rightName] += $number
			}
		}
		if ($tail) {
			foreach ($r in $given.Keys) {
				$nested += [pscustomobject]@{ Role = $dir.Name; Tail = $tail; Right = $r; Value = $given[$r]; ByDefault = $byDefault }
			}
		}
		else {
			if (-not $row) { $row = @{ Role = $dir.Name; Rights = $null; Limits = @{} } }
			$row.Rights = $given
		}
	}
	if ($row -and @($row.Rights.Values | Where-Object { $_ }).Count) { $rows += $row }
}
if ($Role -and -not $total) { Stop-WithError "Роль не найдена: $Role" }
if (-not $objectXml -and -not $rows.Count -and -not $nested.Count) { Stop-WithError "Объект не найден ни в выгрузке, ни в ролях: $kindRu.$name" }

# --- Вывод ---
$out = New-Object System.Collections.ArrayList
function Add-Line([string]$line = "") { [void]$out.Add($line) }

$synonym = Get-Synonym $objectXml
Add-Line ("Права на {0}.{1}{2}" -f $kindRu, $name, $(if ($synonym) { " ($synonym)" } else { "" }))
Add-Line ("Ролей в выгрузке: {0}, дают права на объект: {1}." -f $total, $rows.Count)
if (-not $objectXml) { Add-Line "Внимание: файла объекта в этой выгрузке нет, имя взято из ролей." }
Add-Line

if ($rows.Count) {
	$used = @($rightNames.Keys | Where-Object { $r = $_; @($rows | Where-Object { $_.Rights[$r] }).Count })
	$hasInteractive = @($rows | Where-Object { @($_.Rights.Keys | Where-Object { $interactiveNames.Contains($_) }).Count }).Count
	$others = @($rows | ForEach-Object { $_.Rights.Keys } | Where-Object { -not $rightNames.Contains($_) -and -not $interactiveNames.Contains($_) } | Sort-Object -Unique)
	$head = @("Роль") + @($used | ForEach-Object { $rightNames[$_] })
	if ($hasInteractive) { $head += "Интерактивные действия" }
	Add-Line "## Права на объект"
	Add-Line
	Add-Line ("| " + ($head -join " | ") + " |")
	Add-Line ("|" + ("---|" * $head.Count))
	foreach ($row in $rows) {
		$roleSynonym = Get-Synonym (Join-Path $rolesDir ($row.Role + ".xml"))
		$cells = @($(if ($roleSynonym) { "{0} (``{1}``)" -f $roleSynonym.Replace("|", "\|"), $row.Role } else { "``$($row.Role)``" }))
		foreach ($r in $used) {
			if (-not $row.Rights[$r]) { $cells += "-" }
			elseif ($row.Limits.ContainsKey($r)) { $cells += "да, огр. " + (($row.Limits[$r] | Sort-Object -Unique) -join ", ") }
			else { $cells += "да" }
		}
		if ($hasInteractive) {
			$list = @($interactiveNames.Keys | Where-Object { $row.Rights[$_] } | ForEach-Object { $interactiveNames[$_] })
			$cells += $(if ($list.Count) { $list -join ", " } else { "-" })
		}
		Add-Line ("| " + ($cells -join " | ") + " |")
	}
	Add-Line
	Add-Line "«-» - эта роль права не дает; его может дать другая роль."
	if ($others.Count) { Add-Line ("Прочие права (история данных и подобные): " + ($others -join ", ") + ".") }
	Add-Line
}
elseif (-not $nested.Count) { Add-Line "Ни одна роль прав на объект не дает."; Add-Line }

if ($conditions.Count) {
	Add-Line "## Ограничения на уровне записей"
	Add-Line
	$i = 0
	foreach ($condition in $conditions.Keys) {
		$i++
		$shown = if ($condition.Length -gt $MaxCondition) { $condition.Substring(0, $MaxCondition) + "... [ОБРЕЗАНО, -MaxCondition]" } else { $condition }
		Add-Line ("{0}. ``{1}``" -f $i, $shown)
		foreach ($group in $conditions[$condition] | Group-Object Role) {
			$list = @($group.Group | ForEach-Object { Get-RightName $_.Right } | Select-Object -Unique)
			Add-Line ("   - ``{0}``: {1}" -f $group.Name, ($list -join ", "))
		}
	}
	$free = @()
	foreach ($r in "Read", "Insert", "Update", "Delete") {
		$limited = @($rows | Where-Object { $_.Limits.ContainsKey($r) })
		$open = @($rows | Where-Object { $_.Rights[$r] -and -not $_.Limits.ContainsKey($r) } | ForEach-Object { $_.Role })
		if ($limited.Count -and $open.Count) { $free += "$($rightNames[$r]) - " + ($open -join ", ") }
	}
	if ($free.Count) {
		Add-Line
		Add-Line "Без ограничения (назначена вместе с ограниченной ролью - ограничение перестает действовать):"
		foreach ($line in $free) { Add-Line "- $line" }
	}
	Add-Line
}

if ($nested.Count) {
	Add-Line "## Права на части объекта"
	Add-Line
	Add-Line "| Часть | Право | Дают роли | Не дают роли |"
	Add-Line "|---|---|---|---|"
	foreach ($group in $nested | Group-Object { $_.Tail + "|" + $_.Right }) {
		$first = $group.Group[0]
		$yes = @($group.Group | Where-Object { $_.Value } | ForEach-Object { $_.Role })
		$no = @($group.Group | Where-Object { -not $_.Value } | ForEach-Object { $_.Role })
		Add-Line ("| {0} | {1} | {2} | {3} |" -f (Get-PartName $first.Tail), (Get-RightName $first.Right), $(if ($yes) { $yes -join ", " } else { "-" }), $(if ($no) { $no -join ", " } else { "-" }))
	}
	Add-Line
	Add-Line "Указаны только отличия от умолчания роли. «Не дают» - не запрет: право может дать другая роль."
	$closed = @($nested | Where-Object { -not $_.ByDefault } | ForEach-Object { $_.Role } | Select-Object -Unique)
	if ($closed.Count) { Add-Line ("У этих ролей реквизиты по умолчанию закрыты, открыто только перечисленное: " + ($closed -join ", ") + ".") }
	Add-Line
}

# --- Видимость и доступность по ролям внутри форм ---
$formLines = @()
$formsDir = Join-Path $objectDir "$name\Forms"
if (Test-Path -LiteralPath $formsDir) {
	foreach ($form in Get-ChildItem -LiteralPath $formsDir -Directory) {
		$formXml = Join-Path $form.FullName "Ext\Form.xml"
		if (-not (Test-Path -LiteralPath $formXml)) { continue }
		$hits = [regex]::Matches([System.IO.File]::ReadAllText($formXml), 'name="Role\.([^"]+)"')
		if ($hits.Count) {
			$formRoles = @($hits | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
			$formLines += "- ``$($form.Name)``: мест $($hits.Count), роли: $($formRoles -join ', ')"
		}
	}
}
if ($formLines.Count) {
	Add-Line "## Настройки по ролям внутри форм"
	Add-Line
	foreach ($line in $formLines) { Add-Line $line }
	Add-Line
}

if ($newObjects.Count) { Add-Line ("Роли, которые получают права на новые объекты автоматически: " + ($newObjects -join ", ") + ".") }
if ($unread.Count) { Add-Line ("Не разобраны права ролей: " + (($unread | Select-Object -Unique) -join ", ") + ".") }
Add-Line "Не видно из выгрузки: кому назначены роли, профили и группы доступа, проверки прав в коде."

$result = $out -join "`n"
if ($OutFile) {
	if (-not [System.IO.Path]::IsPathRooted($OutFile)) { $OutFile = Join-Path (Get-Location).Path $OutFile }
	[System.IO.File]::WriteAllText($OutFile, $result + "`n", (New-Object System.Text.UTF8Encoding($false)))
	Write-Output "Записано: $OutFile"
}
else { Write-Output $result }
exit 0
