# Đóng gói bản phát hành vào C:\dev\MrT_Tube_release
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$out = 'C:\dev\MrT_Tube_release'
$stage = Join-Path $root 'buildmrt_stage'
Remove-Item -Recurse -Force $stage, $out -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$stage\MrT Tube", $out | Out-Null

# Windows: app + VC++ runtime (app-local) + script cài
Copy-Item "$root\build\windows\x64\runner\Release\*" "$stage\MrT Tube" -Recurse -Exclude '*.WebView2'
$crt = Get-ChildItem 'C:\Program Files\Microsoft Visual Studio\2022\Professional\VC\Redist\MSVC\*\x64\Microsoft.VC143.CRT' -Directory | Select-Object -Last 1
Copy-Item "$($crt.FullName)\msvcp140*.dll", "$($crt.FullName)\vcruntime140*.dll" "$stage\MrT Tube"
Copy-Item "$PSScriptRoot\CaiDat-MrT-Tube.cmd", "$PSScriptRoot\install.ps1" $stage
Compress-Archive -Path "$stage\*" -DestinationPath "$out\MrT-Tube-Windows.zip" -CompressionLevel Optimal

# Android
$apk = "$root\build\app\outputs\flutter-apk"
Copy-Item "$apk\app-arm64-v8a-release.apk" "$out\MrT-Tube-Android.apk"
Copy-Item "$apk\app-armeabi-v7a-release.apk" "$out\MrT-Tube-Android-may-cu-32bit.apk"
Copy-Item "$PSScriptRoot\HUONG-DAN.txt" $out

Remove-Item -Recurse -Force $stage
Get-ChildItem $out | Select-Object Name, @{n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } }
