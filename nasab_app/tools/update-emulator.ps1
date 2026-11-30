# Puts the SAME release app a phone runs onto the emulator: the signed APK from
# release\ (what publish_update.bat publishes). Signed like the phones' app, it then
# receives the published updates by itself, exactly like a phone.
#   update_emulator.bat [emulator-serial]
param([string]$Serial = '')
$ErrorActionPreference = 'Continue'  # adb writes progress to stderr; failures are checked below
$root = Split-Path $PSScriptRoot -Parent
$pkg = 'ly.baraas.nasab_app'

$adb = $null
foreach ($d in @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, (Join-Path $env:LOCALAPPDATA 'Android\Sdk'))) {
  if ($d -and (Test-Path (Join-Path $d 'platform-tools\adb.exe'))) { $adb = Join-Path $d 'platform-tools\adb.exe'; break }
}
if (-not $adb) { $c = Get-Command adb -ErrorAction SilentlyContinue; if ($c) { $adb = $c.Source } }
if (-not $adb) { throw 'adb was not found (install the Android SDK platform-tools).' }

$info = Get-Content (Join-Path $root 'release\build.json') -Raw | ConvertFrom-Json
$apk = Join-Path $root "release\Nasab-64-$($info.versionName).apk"
if (-not (Test-Path $apk)) { throw "$apk is missing: run build_apk_release.bat first." }

if (-not $Serial) {
  $Serial = (& $adb devices | Select-String '^(emulator-\d+)\s+device' | Select-Object -First 1).Matches.Groups[1].Value
}
if (-not $Serial) { throw 'No emulator is running. Start one (or run run_emulator.bat once), then try again.' }
$abis = (& $adb -s $Serial shell getprop ro.product.cpu.abilist).Trim()
if ($abis -notmatch 'arm64-v8a') { throw "The emulator $Serial cannot run the phones' 64-bit ARM build (ABIs: $abis). Use an image with ARM translation." }

Write-Host "Installing build $($info.build) ($($info.versionName)) on $Serial ..."
$out = (& $adb -s $Serial install -r -d $apk 2>&1) -join "`n"
if ($out -match 'INSTALL_FAILED_UPDATE_INCOMPATIBLE|INSTALL_FAILED_VERSION_DOWNGRADE') {
  Write-Host 'The emulator has a differently signed (debug) copy: removing it first (the data lives on the server).'
  & $adb -s $Serial uninstall $pkg | Out-Null
  $out = (& $adb -s $Serial install $apk 2>&1) -join "`n"
}
if ($out -notmatch 'Success') { throw "Install failed: $out" }
& $adb -s $Serial shell am start -n "$pkg/.MainActivity" | Out-Null
Write-Host "Done: $Serial runs the phones' build $($info.build). Log in once; from now on it updates itself like a phone."
