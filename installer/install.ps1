# Cài MrT Tube cho người dùng hiện tại (không cần quyền admin).
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'MrT Tube'
$dst = Join-Path $env:LOCALAPPDATA 'Programs\MrT Tube'
$exe = Join-Path $dst 'MrTTube.exe'

if (-not (Test-Path (Join-Path $src 'MrTTube.exe'))) {
    Write-Host 'Khong tim thay thu muc "MrT Tube" ben canh file cai dat. Hay giai nen toan bo file zip truoc.' -ForegroundColor Red
    exit 1
}

Get-Process MrTTube -ErrorAction SilentlyContinue | Stop-Process -Force
Write-Host "Dang chep ung dung vao $dst ..."
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force

$ws = New-Object -ComObject WScript.Shell
foreach ($dir in @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('Desktop'))) {
    $lnk = $ws.CreateShortcut((Join-Path $dir 'MrT Tube.lnk'))
    $lnk.TargetPath = $exe
    $lnk.WorkingDirectory = $dst
    $lnk.IconLocation = "$exe,0"
    $lnk.Description = 'Nghe nhac YouTube khong quang cao'
    $lnk.Save()
}

# Gỡ cài đặt: ghi script gỡ vào thư mục app
@"
Get-Process MrTTube -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-Item -Force (Join-Path ([Environment]::GetFolderPath('Programs')) 'MrT Tube.lnk') -ErrorAction SilentlyContinue
Remove-Item -Force (Join-Path ([Environment]::GetFolderPath('Desktop')) 'MrT Tube.lnk') -ErrorAction SilentlyContinue
Set-Location `$env:TEMP
Remove-Item -Recurse -Force '$dst'
Write-Host 'Da go MrT Tube.'
"@ | Set-Content -Encoding UTF8 (Join-Path $dst 'GoCaiDat.ps1')

# Chế độ HD cần Microsoft Edge WebView2 Runtime (Windows 11 có sẵn).
$wv = @(
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
  'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
  'HKCU:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
) | Where-Object { Test-Path $_ }
if (-not $wv) {
    Write-Host ''
    Write-Host 'Luu y: may chua co Microsoft Edge WebView2 Runtime (can cho che do HD).' -ForegroundColor Yellow
    Write-Host 'Tai mien phi tai: https://go.microsoft.com/fwlink/p/?LinkId=2124703' -ForegroundColor Yellow
    Write-Host 'Che do "Goc 360p" van chay binh thuong khi chua cai.' -ForegroundColor Yellow
}

Write-Host ''
Write-Host 'Cai dat xong! Mo "MrT Tube" tu Desktop hoac Start Menu.' -ForegroundColor Green
Start-Process $exe
