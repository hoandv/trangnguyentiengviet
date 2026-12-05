# Chụp màn hình kiểm tra giao diện: shot.ps1 <rộng,cao> <tên file> <hash> [trang]
param([string]$size = '1440,900', [string]$name = 'shot', [string]$hash = '', [string]$page = 'index.html')
$e = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
if (-not (Test-Path $e)) { $e = 'C:\Program Files\Microsoft\Edge\Application\msedge.exe' }
$out = Join-Path $PSScriptRoot "$name.png"
if (Test-Path $out) { Remove-Item $out }
$url = 'file:///D:/tools/hoandv/trangnguyen/trangnguyentiengviet/' + $page + $hash
Start-Process -Wait -FilePath $e -ArgumentList '--headless', '--disable-gpu', '--hide-scrollbars',
  "--user-data-dir=$PSScriptRoot\edgeprof", "--window-size=$size", '--virtual-time-budget=6000',
  "--screenshot=$out", $url
Write-Output "SHOT $name exists=$(Test-Path $out)"
