# Raises the build number in pubspec.yaml (version: 1.0.N+N) and prints "N 1.0.N".
$p = Join-Path $PSScriptRoot '..\pubspec.yaml'
$text = [IO.File]::ReadAllText($p)
if ($text -notmatch '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$') { Write-Error 'version line not found'; exit 1 }
$n = [int]$Matches[4] + 1
$name = "$($Matches[1]).$($Matches[2]).$n"
$text = [regex]::Replace($text, '(?m)^version:.*$', "version: $name+$n")
[IO.File]::WriteAllText($p, $text)
"$n $name"
