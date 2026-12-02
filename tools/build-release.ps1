# Builds a signed Google Play release (.aab) of Sort Lab, pointing at the live server.
#
#   powershell -ExecutionPolicy Bypass -File "D:\SortChellenge Online\tools\build-release.ps1" -Version 1.0.1
#
# -Version sets the version people see (e.g. 1.0.1); the build number (after "+") goes up by 1 automatically.
# Leave -Version out to build the current pubspec version (only if it has NOT been uploaded to Play yet).
# Output: D:\Android\releases\sortlab-<version>+<build>.aab
param(
    [string]$Version,
    [string]$ApiBaseUrl = 'https://sortlab-501644792458.asia-south1.run.app'
)
$ErrorActionPreference = 'Stop'
$app = Join-Path $PSScriptRoot '..\app' | Resolve-Path
$pubspec = Join-Path $app 'pubspec.yaml'
$flutter = 'D:\dev\flutter\bin\flutter.bat'
$keytool = 'D:\Program Files\Android\Android Studio\jbr\bin\keytool.exe'
$releases = 'D:\Android\releases'

# 1. Version: "version: 1.0.1+2" -> name 1.0.1, build 2
$text = [IO.File]::ReadAllText($pubspec)
if ($text -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$') { throw "No 'version: x.y.z+n' line in pubspec.yaml" }
$name = $Matches[1]; $build = [int]$Matches[2]
if ($Version) {
    if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Version must look like 1.0.1" }
    $name = $Version; $build = $build + 1
    $text = [regex]::Replace($text, '(?m)^version:.*$', "version: $name+$build")
    [IO.File]::WriteAllText($pubspec, $text, (New-Object Text.UTF8Encoding $false))   # UTF-8 without BOM
}
Write-Host "Building Sort Lab $name (build $build) for $ApiBaseUrl" -ForegroundColor Cyan

# 2. Real AdMob ad unit ids must be filled in (app/lib/core/ads/ad_service.dart)
$adSource = [IO.File]::ReadAllText((Join-Path $app 'lib\core\ads\ad_service.dart'))
if ($adSource -match '/(BANNER|INTERSTITIAL|REWARDED)_ID') { throw "Real AdMob ad unit ids are still placeholders in ad_service.dart" }

# 2b. Signing key must be configured
if (-not (Test-Path (Join-Path $app 'android\key.properties'))) { throw "app\android\key.properties is missing (upload key settings)." }

# 3. Build
foreach ($k in 'ANDROID_HOME', 'ANDROID_SDK_ROOT', 'ANDROID_USER_HOME', 'GRADLE_USER_HOME', 'PUB_CACHE') {
    $v = [Environment]::GetEnvironmentVariable($k, 'User'); if ($v) { Set-Item "env:$k" $v }
}
Push-Location $app
try {
    & $flutter build appbundle --release "--dart-define=SORTLAB_API=$ApiBaseUrl" "--dart-define=REAL_ADS=true"
    if ($LASTEXITCODE -ne 0) { throw "flutter build failed" }
} finally { Pop-Location }

# 4. Copy to the releases folder with the version in the name, and check the signature
New-Item -ItemType Directory -Force $releases | Out-Null
$out = Join-Path $releases "sortlab-$name+$build.aab"
Copy-Item (Join-Path $app 'build\app\outputs\bundle\release\app-release.aab') $out -Force
$owner = (& $keytool -printcert -jarfile $out 2>&1 | Select-String 'Owner:' | Select-Object -First 1).Line
if (-not $owner) { throw "Could not read the signature of $out" }
if ($owner -match 'Android Debug') { throw "Signed with the DEBUG key - check app\android\key.properties" }

# 5. Checks inside the bundle
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($out)
try {
    $entry = $zip.GetEntry('base/lib/arm64-v8a/libapp.so')
    $reader = New-Object IO.StreamReader($entry.Open(), [Text.Encoding]::GetEncoding('iso-8859-1'))
    $bytes = $reader.ReadToEnd(); $reader.Close()
    $names = $zip.Entries | ForEach-Object FullName
    $manifest = $zip.GetEntry('base/manifest/AndroidManifest.xml')
    $mreader = New-Object IO.StreamReader($manifest.Open(), [Text.Encoding]::GetEncoding('iso-8859-1'))
    $mbytes = $mreader.ReadToEnd(); $mreader.Close()
} finally { $zip.Dispose() }
# The server address must be baked in (a build without it can't reach the server).
if (-not $bytes.Contains($ApiBaseUrl)) { throw "The AAB does not contain $ApiBaseUrl - do not upload it." }
# Ads: the real AdMob app id must be in the manifest (Play Console declares Ads = Yes, Advertising ID = Yes).
$admobApp = 'ca-app-pub-1071035360642387~8226663624'
if (-not ($mbytes -replace "`0", '').Contains($admobApp)) { throw "AdMob app id $admobApp not found in the manifest." }
# Package name is permanent on Play.
$pkg = 'com.sarmad.sortlab'
if (-not ($mbytes -replace "`0", '').Contains($pkg)) { throw "Package name $pkg not found in the manifest." }

Write-Host "Server: $ApiBaseUrl (checked)"
Write-Host "Package: $pkg, AdMob app $admobApp, real ad units (checked)"
Write-Host ""
Write-Host "Done: $out" -ForegroundColor Green
Write-Host "Signed by: $($owner.Trim())"
Write-Host "Next: Play Console > Test and release > Testing > Closed testing (or Internal) > Create new release > Upload this file."
