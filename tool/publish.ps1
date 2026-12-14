# Phát hành bản mới lên GitHub → app trên điện thoại / TV / máy tính tự hỏi cập nhật.
# Cách dùng:  & C:\dev\adfree_tube\tool\publish.ps1 -Version 1.2.0 -Notes "Sửa lỗi ..."
param(
  [Parameter(Mandatory = $true)][string]$Version,
  [string]$Notes = 'Bản cập nhật mới.',
  [switch]$BuildOnly  # chỉ ghi phiên bản + build, chưa đưa lên GitHub
)
$ErrorActionPreference = 'Stop'
$root = 'C:\dev\adfree_tube'
$out = 'C:\dev\MrT_Tube_release'
Set-Location $root

# 1. Ghi số phiên bản: pubspec (versionCode tăng dần) + hằng số trong app.
$pub = Get-Content pubspec.yaml -Raw -Encoding UTF8
if ($pub -notmatch '(?m)^version:\s*[\d.]+\+(\d+)') { throw 'Không đọc được version trong pubspec.yaml' }
$build = [int]$Matches[1] + 1
$pub = $pub -replace '(?m)^version:.*$', "version: $Version+$build"
[IO.File]::WriteAllText("$root\pubspec.yaml", $pub, (New-Object Text.UTF8Encoding $false))
$upd = Get-Content lib\updater.dart -Raw -Encoding UTF8
$upd = $upd -replace "const appVersion = '[^']*';", "const appVersion = '$Version';"
[IO.File]::WriteAllText("$root\lib\updater.dart", $upd, (New-Object Text.UTF8Encoding $false))
"Phiên bản $Version (build $build)"

# 2. Build.
$ErrorActionPreference = 'Continue'
& "$root\tool\build_release.ps1"
if ($LASTEXITCODE -ne 0) { 'BUILD_FAILED'; exit 1 }
Set-Location $root
if ($BuildOnly) { "BUILD_ONLY_DONE v$Version"; exit 0 }

# 3. Cần đăng nhập GitHub trong terminal này một lần: gh auth login Lưu mã lên GitHub.
git add -A
git commit -m "Phát hành $Version" -m $Notes
git push origin HEAD
if ($LASTEXITCODE -ne 0) { 'PUSH_FAILED'; exit 1 }

# 4. Tạo bản phát hành kèm tệp cài.
gh release create "v$Version" --title "MrT Tube $Version" --notes $Notes `
  "$out\MrT-Tube-Android.apk" "$out\MrT-Tube-Android-may-cu-32bit.apk" "$out\MrT-Tube-Windows.zip" "$out\HUONG-DAN.txt"
if ($LASTEXITCODE -ne 0) { 'RELEASE_FAILED'; exit 1 }
"PUBLISH_DONE v$Version"
