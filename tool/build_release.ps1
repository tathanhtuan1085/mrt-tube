# Build bản phát hành: APK (32/64-bit) + Windows, rồi đóng gói vào C:\dev\MrT_Tube_release
$ErrorActionPreference = 'Continue'
$env:Path = "C:\dev\tools;C:\dev\flutter\bin;$env:Path"
$env:ANDROID_HOME = 'C:\dev\android'
$env:JAVA_HOME = 'C:\Program Files\Microsoft\jdk-17.0.21.21-hotspot'
Set-Location C:\dev\adfree_tube
Get-Process MrTTube -ErrorAction SilentlyContinue | Stop-Process -Force
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64
if ($LASTEXITCODE -ne 0) { 'APK_FAILED'; exit 1 }
flutter build windows --release
if ($LASTEXITCODE -ne 0) { 'WINDOWS_FAILED'; exit 1 }
powershell -ExecutionPolicy Bypass -File installer\package.ps1
if ($LASTEXITCODE -ne 0) { 'PACKAGE_FAILED'; exit 1 }
'RELEASE_DONE'
