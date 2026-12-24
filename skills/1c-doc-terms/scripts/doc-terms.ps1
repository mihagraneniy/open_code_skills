# doc-terms: английские названия из выгрузки 1С в документации -> русские термины
param(
	[Parameter(Mandatory = $true)][string]$Path,
	[string]$IndexPath,
	[switch]$Fix,
	[int]$MaxItems = 100
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Stop-WithError([string]$message) {
	[Console]::Error.WriteLine($message)
	exit 2
}

function New-Map { return ,(New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)) }
function New-Set { return ,(New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)) }

# --- Словарь ---
$termsPath = Join-Path (Split-Path $PSScriptRoot -Parent) "references\terms.json"
if (-not (Test-Path -LiteralPath $termsPath)) { Stop-WithError "Terms file not found: $termsPath" }
$terms = [System.IO.File]::ReadAllText($termsPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json

$typeCode = New-Map      # Catalog, CatalogRef -> имя в полном имени и в коде
$termCode = New-Map      # термин -> замена внутри `кода`
$termText = New-Map      # термин -> замена в ячейке таблицы и подсказка для текста
$parts = New-Map
$moduleCode = New-Map
$standard = New-Map
$primitives = New-Map
function Add-Term([string]$name, [string]$code, [string]$text) {
	if (-not $termCode.ContainsKey($name)) { $termCode[$name] = $code; $termText[$name] = $text }
}
foreach ($p in $terms.types.PSObject.Properties) {
	$typeCode[$p.Name] = $p.Value[0]
	Add-Term $p.Name $p.Value[0] $p.Value[1]
	foreach ($s in $terms.typeSuffixes.PSObject.Properties) { $typeCode[$p.Name + $s.Name] = $p.Value[0] + $s.Value }
}
foreach ($p in $terms.parts.PSObject.Properties) { $parts[$p.Name] = $p.Value }
foreach ($p in $terms.modules.PSObject.Properties) { $moduleCode[$p.Name] = $p.Value[0]; Add-Term $p.Name $p.Value[0] $p.Value[1] }
foreach ($p in $terms.standardNames.PSObject.Properties) { $standard[$p.Name] = $p.Value; Add-Term $p.Name $p.Value $p.Value }
foreach ($p in $terms.primitives.PSObject.Properties) { $primitives[$p.Name] = $p.Value; Add-Term $p.Name $p.Value $p.Value }
foreach ($p in $terms.values.PSObject.Properties) { Add-Term $p.Name $p.Value $p.Value }
foreach ($p in $terms.events.PSObject.Properties) { Add-Term $p.Name $p.Value $p.Value }
$allowed = New-Set
foreach ($a in $terms.allowed) { [void]$allowed.Add($a) }

# --- Имена, которые разработчики сами задали латиницей ---
$ownNames = New-Set
$objectKeys = New-Set
$hasIndex = $false
if ($IndexPath) {
	if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) { Stop-WithError "Index file not found: $IndexPath" }
	try { $index = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $IndexPath).ProviderPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
	catch { Stop-WithError "Index file could not be read: $IndexPath" }
	if (-not $index.objects) { Stop-WithError "Index file has no objects: $IndexPath" }
	$hasIndex = $true
	$notNames = @("standardAttributes", "standardTabularSections", "valueType", "props", "refs")
	foreach ($o in $index.objects.PSObject.Properties) {
		[void]$objectKeys.Add($o.Name)
		$keyParts = $o.Name.Split('.')
		for ($i = 1; $i -lt $keyParts.Length; $i += 2) { [void]$ownNames.Add($keyParts[$i]) }
		foreach ($bucket in $o.Value.PSObject.Properties) {
			if ($notNames -contains $bucket.Name) { continue }
			if ($bucket.Value -is [System.Management.Automation.PSCustomObject]) {
				foreach ($n in $bucket.Value.PSObject.Properties) {
					[void]$ownNames.Add($n.Name)
					if ($bucket.Name -eq "tabularSections" -and $n.Value.attributes) {
						foreach ($c in $n.Value.attributes.PSObject.Properties) { [void]$ownNames.Add($c.Name) }
					}
				}
			} else {
				foreach ($n in @($bucket.Value)) { if ($n -is [string]) { [void]$ownNames.Add($n) } }
			}
		}
	}
	if ($index.commonModules) {
		foreach ($m in $index.commonModules.PSObject.Properties) { foreach ($n in @($m.Value)) { if ($n -is [string]) { [void]$ownNames.Add($n) } } }
	}
}

# --- Регулярные выражения ---
$prefix = '(?:(?:cfg|v8|xs|d\d+p\d+):)?'
$chainPattern = '(?<![\w./\\:-])' + $prefix + '(?<type>[A-Z][A-Za-z]+)(?<rest>(?:\.\w+)+)'
$chainRegex = [regex]$chainPattern
$chainFull = [regex]('^' + $prefix + '(?<type>[A-Z][A-Za-z]+)(?<rest>(?:\.\w+)+)$')
$skipPattern = '(?<skip>https?://[^\s)|]+|\]\([^)]*\)|<!--.*?-->|</?[a-z][^>]*>|[^\s|`(]*[\\/][^\s|`)]*\.[a-zA-Z]{2,4}(?::\d+)?\b|\b[A-Z][A-Za-z]+s[\\/][^\s|`)]*)'
$wordPattern = '(?<word>(?<![\w.@#$%&-])' + $prefix + '[A-Za-z][A-Za-z0-9]*(?:[-_][A-Za-z0-9]+)*(?!\w))'
$proseRegex = [regex]($skipPattern + '|(?<code>``[^`]+``|`[^`]+`)|(?<chain>' + $chainPattern + ')|' + $wordPattern)
$codeLike = [regex]'[\\/=;<>&"]|\w\(|\.(?:xml|bsl|json|md|epf|erf|mxl|ps1|py|xlsx?|docx?|pdf|txt|html)\b|^-'
$fileExt = [regex]'^\.(?:xml|bsl|json|md|epf|erf|mxl|ps1|py|xlsx?|docx?|pdf|txt|html)$'
$typedPrimitive = [regex]'^(?:xs:)?(?<name>[a-zA-Z]+)(?<size>\([\d,\s]+\))$'

# --- Накопление результата ---
$items = New-Object System.Collections.ArrayList
$unknown = New-Object 'System.Collections.Generic.SortedDictionary[string,int]' ([StringComparer]::Ordinal)
$script:file = ""; $script:line = 0; $script:headingChanged = $false
$script:autoCount = 0; $script:manualCount = 0
function Add-Item([string]$kind, [string]$from, [string]$to) {
	if ($kind -eq "auto") { $script:autoCount++ } else { $script:manualCount++ }
	[void]$items.Add([pscustomobject]@{ File = $script:file; Line = $script:line; Kind = $kind; From = $from; To = $to })
}
function Add-Unknown([string]$word) {
	if ($allowed.Contains($word) -or $ownNames.Contains($word) -or $word -cmatch '^[A-Z0-9_-]+$' -or $word.Length -lt 2) { return }
	if ($unknown.ContainsKey($word)) { $unknown[$word]++ } else { $unknown[$word] = 1 }
}

# Полное имя: возвращает замену или $null, если менять нечего
function Convert-Chain($match, [bool]$report) {
	$type = $match.Groups["type"].Value
	$rest = $match.Groups["rest"].Value
	if (-not $typeCode.ContainsKey($type) -or $fileExt.IsMatch($rest)) { return $null }
	$names = $rest.Substring(1).Split('.')
	$latinName = $names[0] -cmatch '^[A-Za-z_][A-Za-z0-9_]*$'
	$base = $type -creplace '(RecordSet|RecordKey|RecordManager|Ref|Object|Manager|List|Selection)$', ''
	if (-not $typeCode.ContainsKey($base)) { $base = $type }
	if ($latinName -and -not ($hasIndex -and $objectKeys.Contains("$base.$($names[0])"))) {
		if ($report) { Add-Item "manual" $match.Value "$($typeCode[$type])$rest - имя латиницей, сверьте с выгрузкой" }
		return $null
	}
	$out = New-Object System.Collections.ArrayList
	[void]$out.Add($typeCode[$type]); [void]$out.Add($names[0])
	$i = 1
	while ($i -lt $names.Length) {
		$n = $names[$i]
		$hasNext = ($i + 1) -lt $names.Length
		if ($hasNext -and $parts.ContainsKey($n)) {
			$next = $names[$i + 1]
			if ($n -ceq "StandardAttribute" -and $standard.ContainsKey($next)) { $next = $standard[$next] }
			[void]$out.Add($parts[$n]); [void]$out.Add($next); $i += 2; continue
		}
		if ($moduleCode.ContainsKey($n)) { $n = $moduleCode[$n] }
		elseif ($standard.ContainsKey($n) -and -not $ownNames.Contains($n)) { $n = $standard[$n] }
		[void]$out.Add($n); $i++
	}
	return ($out -join '.')
}

# Значение целиком (ячейка или код): термин, полное имя, тип с размером либо их список
function Convert-Value([string]$value, [bool]$asCode) {
	$pieces = [regex]::Split($value, '(\s*(?:,(?![^()]*\))|;|/|\+)\s*)')
	$changed = $false; $out = New-Object System.Text.StringBuilder
	for ($i = 0; $i -lt $pieces.Length; $i++) {
		$piece = $pieces[$i]
		if ($i % 2 -eq 1) { [void]$out.Append($piece); continue }
		$bare = $piece -creplace '^(?:cfg|v8|xs|d\d+p\d+):', ''
		$new = $null
		if ($termCode.ContainsKey($bare)) {
			if ($ownNames.Contains($bare)) { return $null }
			if ($asCode) { $new = $termCode[$bare] } else { $new = $termText[$bare] }
		} elseif ($typedPrimitive.IsMatch($piece)) {
			$m = $typedPrimitive.Match($piece)
			if ($primitives.ContainsKey($m.Groups["name"].Value)) { $new = $primitives[$m.Groups["name"].Value] + $m.Groups["size"].Value }
		} elseif ($chainFull.IsMatch($piece)) {
			$new = Convert-Chain $chainFull.Match($piece) $false
		} elseif ($piece -match '^[\u0400-\u04FF][\w. -]*$') { $new = $piece }
		if ($null -eq $new) { return $null }
		if ($new -cne $piece) { $changed = $true }
		[void]$out.Append($new)
	}
	if ($changed) { return $out.ToString() }
	return $null
}

function Convert-Chains([string]$text) {
	$sb = New-Object System.Text.StringBuilder; $pos = 0
	foreach ($m in $chainRegex.Matches($text)) {
		$new = Convert-Chain $m $true
		if ($null -ne $new -and $new -cne $m.Value) {
			[void]$sb.Append($text.Substring($pos, $m.Index - $pos)).Append($new); $pos = $m.Index + $m.Length
			Add-Item "auto" $m.Value $new
		}
	}
	return $sb.Append($text.Substring($pos)).ToString()
}

function Convert-Code([string]$span) {
	$ticks = if ($span.StartsWith('``')) { '``' } else { '`' }
	$inner = $span.Substring($ticks.Length, $span.Length - 2 * $ticks.Length)
	$value = Convert-Value $inner.Trim() $true
	if ($null -ne $value) { Add-Item "auto" $span "$ticks$value$ticks"; return "$ticks$value$ticks" }
	if ($codeLike.IsMatch($inner)) { return $span }
	$trimmed = $inner.Trim()
	if ($termCode.ContainsKey($trimmed)) {
		Add-Item "manual" $span "$($termCode[$trimmed]) - в конфигурации есть такое же имя, проверьте, о чем речь"
		return $span
	}
	$new = Convert-Chains $inner
	if ($new -ceq $inner -and $trimmed -cmatch '^[A-Za-z][A-Za-z0-9]*$') { Add-Unknown $trimmed }
	return "$ticks$new$ticks"
}

function Convert-Prose([string]$text) {
	$sb = New-Object System.Text.StringBuilder; $pos = 0
	foreach ($m in $proseRegex.Matches($text)) {
		$new = $m.Value
		if ($m.Groups["code"].Success) { $new = Convert-Code $m.Value }
		elseif ($m.Groups["chain"].Success) {
			$c = Convert-Chain $m $true
			if ($null -ne $c -and $c -cne $m.Value) { $new = $c; Add-Item "auto" $m.Value $c }
		}
		elseif ($m.Groups["word"].Success) {
			$w = $m.Value -creplace '^(?:cfg|v8|xs|d\d+p\d+):', ''
			if ($typeCode.ContainsKey($w) -and -not $termText.ContainsKey($w)) { Add-Item "manual" $m.Value $typeCode[$w] }
			elseif ($termText.ContainsKey($w)) {
				$hint = $termText[$w]
				if ($ownNames.Contains($w)) { $hint += " - в конфигурации есть такое же имя, проверьте, о чем речь" }
				Add-Item "manual" $m.Value $hint
			}
			else { Add-Unknown $w }
		}
		[void]$sb.Append($text.Substring($pos, $m.Index - $pos)).Append($new); $pos = $m.Index + $m.Length
	}
	return $sb.Append($text.Substring($pos)).ToString()
}

function Convert-Row([string]$text) {
	# Черта внутри `кода` и экранированная \| ячейки не делит
	$cells = [regex]::Matches($text, '(?:`[^`]*`|\\\||[^|])+|\|')
	$sb = New-Object System.Text.StringBuilder
	foreach ($cell in $cells) {
		$raw = $cell.Value
		$m = [regex]::Match($raw, '^(?<l>\s*(?:\*\*)?)(?<v>.*?)(?<r>(?:\*\*)?\s*)$')
		$value = $m.Groups["v"].Value
		$new = $null
		if ($raw -ne '|' -and $value -and $value -notmatch '`') { $new = Convert-Value $value $false }
		if ($null -ne $new) {
			Add-Item "auto" $value $new
			[void]$sb.Append($m.Groups["l"].Value).Append($new).Append($m.Groups["r"].Value)
		} elseif ($raw -eq '|') { [void]$sb.Append($raw) }
		else { [void]$sb.Append((Convert-Prose $raw)) }
	}
	return $sb.ToString()
}

# --- Обход файлов ---
if (Test-Path -LiteralPath $Path -PathType Leaf) { $files = @((Resolve-Path -LiteralPath $Path).ProviderPath) }
elseif (Test-Path -LiteralPath $Path -PathType Container) {
	$files = @(Get-ChildItem -LiteralPath $Path -Recurse -File | Where-Object { $_.Extension -eq ".md" } | Sort-Object FullName | ForEach-Object { $_.FullName })
	if ($files.Count -eq 0) { Stop-WithError "No .md files in: $Path" }
} else { Stop-WithError "Path not found: $Path" }

foreach ($f in $files) {
	$script:file = $f; $script:line = 0
	$bytes = [System.IO.File]::ReadAllBytes($f)
	$bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
	$text = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
	$lines = $text.Split("`n")
	$fence = ""; $mermaid = $false; $off = $false
	$front = $lines[0].TrimEnd("`r") -eq "---"
	for ($i = 0; $i -lt $lines.Length; $i++) {
		$script:line = $i + 1
		$cr = if ($lines[$i].EndsWith("`r")) { "`r" } else { "" }
		$body = $lines[$i].TrimEnd("`r")
		if ($front) { if ($i -gt 0 -and $body -eq "---") { $front = $false }; continue }
		# Участок с чужими именами (поля JSON, ответы внешней системы) не трогаем
		if ($body -match '^\s*<!--\s*doc-terms:\s*(off|on)\s*-->\s*$') { $off = $Matches[1] -eq "off"; continue }
		if ($off) { continue }
		$open = [regex]::Match($body, '^\s*(?:>\s*)?(?<f>`{3,}|~{3,})\s*(?<lang>\w*)')
		if ($open.Success) {
			$mark = $open.Groups["f"].Value
			if (-not $fence) { $fence = $mark; $mermaid = $open.Groups["lang"].Value -eq "mermaid" }
			elseif ($mark[0] -eq $fence[0] -and $mark.Length -ge $fence.Length -and -not $open.Groups["lang"].Value) { $fence = "" }
			continue
		}
		if ($fence) {
			if ($mermaid) { $new = Convert-Chains $body } else { continue }
		}
		elseif ($body -match '^\s*\|') { $new = Convert-Row $body }
		else { $new = Convert-Prose $body }
		if ($new -cne $body) {
			if ($body -match '^#') { $script:headingChanged = $true }
			$lines[$i] = $new + $cr
		}
	}
	$result = $lines -join "`n"
	if ($Fix -and $result -cne $text) { [System.IO.File]::WriteAllText($f, $result, (New-Object System.Text.UTF8Encoding($bom))) }
}

# --- Отчет ---
$autoTitle = if ($Fix) { "Исправлено" } else { "Можно исправить автоматически (-Fix)" }
foreach ($group in @(@("auto", $autoTitle), @("manual", "Исправить вручную"))) {
	$list = @($items | Where-Object { $_.Kind -eq $group[0] })
	if ($list.Count -eq 0) { continue }
	Write-Host "$($group[1]): $($list.Count)"
	foreach ($it in ($list | Select-Object -First $MaxItems)) {
		$name = if ($files.Count -gt 1) { $it.File } else { Split-Path $it.File -Leaf }
		Write-Host "  ${name}:$($it.Line)  $($it.From) -> $($it.To)"
	}
	if ($list.Count -gt $MaxItems) { Write-Host "  [ОБРЕЗАНО] Показано $MaxItems из $($list.Count)" }
	Write-Host ""
}
if ($unknown.Count -gt 0) {
	$words = @($unknown.Keys | ForEach-Object { if ($unknown[$_] -gt 1) { "$_ ($($unknown[$_]))" } else { $_ } })
	Write-Host "Латиница не из словаря, решите сами: $($words.Count)"
	Write-Host "  $(($words | Select-Object -First $MaxItems) -join ', ')"
	Write-Host ""
}
if ($script:headingChanged -and $script:autoCount -gt 0) { Write-Host "Заголовки меняются: проверьте ссылки оглавления." }
if (-not $hasIndex) { Write-Host "Индекс не передан: имена, заданные в конфигурации латиницей, от терминов не отличены." }

$left = $script:manualCount
if (-not $Fix) { $left += $script:autoCount }
if ($left -eq 0) { Write-Host "Английских терминов 1С не осталось."; exit 0 }
Write-Host "Осталось исправить: $left"
exit 1
