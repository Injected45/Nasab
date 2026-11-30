# Asks once for the phone and password used by the debug auto-login and saves them
# in dev_login.json (kept out of git). Delete that file to be asked again.
$p = Read-Host 'Phone for auto-login (e.g. +2189...), empty to skip'
if (-not $p) { exit 0 }
$s = Read-Host 'Password' -AsSecureString
$pw = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
$json = @{ DEV_PHONE = $p.Trim(); DEV_PASSWORD = $pw } | ConvertTo-Json
$path = Join-Path (Split-Path $PSScriptRoot -Parent) 'dev_login.json'
[IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding $false))
Write-Host "Saved $path (not committed to git)."
