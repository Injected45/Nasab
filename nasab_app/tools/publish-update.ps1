param(
  [Parameter(Position = 0)][string]$Notes = '',
  [switch]$Optional,
  [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$rel = Join-Path $root 'release'
$info = Get-Content (Join-Path $rel 'build.json') -Raw | ConvertFrom-Json
$apks = @{ 'arm64-v8a' = "Nasab-64-$($info.versionName).apk"; 'armeabi-v7a' = "Nasab-32-$($info.versionName).apk" }
foreach ($f in $apks.Values) { if (-not (Test-Path (Join-Path $rel $f))) { throw "$f is missing: run build_apk_release.bat first" } }

$remote = (git -C $root remote get-url origin).Trim()
if ($remote -notmatch 'github\.com[:/]([^/]+)/([^/.]+)') { throw "not a GitHub remote: $remote" }
$slug = "$($Matches[1])/$($Matches[2])"
$rawBase = "https://raw.githubusercontent.com/$slug"
$name = (git -C $root config user.name).Trim(); $mail = (git -C $root config user.email).Trim()
if (-not $name) { $name = 'nasab-release' }; if (-not $mail) { $mail = 'release@nasab.local' }

if (-not $Notes) { $Notes = Read-Host 'What is new (shown to users, Enter to skip)' }

$hashes = @{}
foreach ($k in $apks.Keys) {
  $p = Join-Path $rel $apks[$k]
  $hashes[$k] = @{ sha = (Get-FileHash $p -Algorithm SHA256).Hash.ToLower(); size = (Get-Item $p).Length }
}
Write-Host "Build $($info.build) ($($info.versionName)) -> $slug (branch updates)"
foreach ($k in $apks.Keys) { Write-Host ("  {0}: {1} bytes  {2}" -f $apks[$k], $hashes[$k].size, $hashes[$k].sha) }
if ($DryRun) { Write-Host 'Dry run: nothing published.'; exit 0 }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("nasab-pub-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $tmp | Out-Null
try {
  Push-Location $tmp
  $g = @('-c', 'core.autocrlf=false', '-c', "user.name=$name", '-c', "user.email=$mail")
  git init -q; git checkout -q --orphan updates
  foreach ($f in $apks.Values) { Copy-Item (Join-Path $rel $f) . }
  git @g add -A; git @g commit -q -m "Build $($info.build) APKs"
  $apkCommit = (git rev-parse HEAD).Trim()   # URLs are pinned to this commit: immutable, no CDN staleness
  $assets = [ordered]@{}
  foreach ($k in $apks.Keys) {
    $assets[$k] = [ordered]@{ url = "$rawBase/$apkCommit/$($apks[$k])"; sha256 = $hashes[$k].sha; size = $hashes[$k].size }
  }
  $manifest = [ordered]@{
    build = [int]$info.build; versionName = $info.versionName; notes = $Notes
    mandatory = (-not $Optional.IsPresent); publishedAt = (Get-Date).ToString('o'); assets = $assets
  }
  [IO.File]::WriteAllText((Join-Path $tmp 'version.json'), ($manifest | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
  git @g add version.json; git @g commit -q -m "Publish build $($info.build)"
  git remote add origin $remote
  git push -q --force origin updates
  if ($LASTEXITCODE -ne 0) { throw 'git push failed' }
} finally { Pop-Location }

# Verify what phones will download: manifest + both APKs, byte for byte.
Write-Host 'Verifying the published files...'
$m = Invoke-RestMethod "$rawBase/updates/version.json?t=$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())"
if ($m.build -ne $info.build) { throw "published manifest has build $($m.build), expected $($info.build)" }
foreach ($k in $apks.Keys) {
  $dl = Join-Path $tmp "check-$k.apk"
  Invoke-WebRequest $m.assets.$k.url -OutFile $dl
  if ((Get-FileHash $dl -Algorithm SHA256).Hash.ToLower() -ne $hashes[$k].sha) { throw "downloaded $($apks[$k]) does not match" }
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Published build $($info.build). Phones update on their next launch."
