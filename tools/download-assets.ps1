# Tải font + icon giao diện từ thi.trangnguyen.edu.vn về thư mục assets/ để chạy offline.
# Chạy: powershell -NoProfile -ExecutionPolicy Bypass -File tools\download-assets.ps1
$ErrorActionPreference = 'Continue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Split-Path $PSScriptRoot -Parent
$base = 'https://thi.trangnguyen.edu.vn'
$fontDir = Join-Path $root 'assets\fonts'
$imgDir = Join-Path $root 'assets\images'
New-Item -ItemType Directory -Force $fontDir, $imgDir | Out-Null

$fonts = @{
  'SNPro_Variable.woff2'   = '/_next/static/media/SNPro_Variable-s.p.437fsjnnq_u8y.woff2'
  'PaytoneOne_Regular.ttf' = '/_next/static/media/PaytoneOne_Regular-s.p.42vbxrj4vajnf.ttf'
}
$images = @('tnv_num.svg', 'tnv_num_active.svg', 'tnv_time.svg', 'tnv_gradua.svg', 'tnv_arrow_l_gray.svg',
            'tnv_arrow_2_l.svg', 'tnv_arrow_2_r.svg', 'tnv_arrow_r.svg', 'disabled_arrow_left.svg', 'tnv_close_remove.svg')

$log = New-Object Collections.ArrayList
function Get-File($url, $dst) {
  try {
    Invoke-WebRequest -Uri $url -OutFile $dst -UseBasicParsing -TimeoutSec 30 -Headers @{ 'User-Agent' = 'Mozilla/5.0' }
    [void]$log.Add("OK   $url -> $((Get-Item $dst).Length) bytes")
  } catch {
    [void]$log.Add("FAIL $url : $($_.Exception.Message)")
  }
}
foreach ($k in $fonts.Keys) { Get-File ($base + $fonts[$k]) (Join-Path $fontDir $k) }
foreach ($n in $images) { Get-File "$base/assets/images/$n" (Join-Path $imgDir $n) }

# Icon đã có sẵn trong bản lưu trang mẫu
$sample = Get-ChildItem 'D:\tools\hoandv\trangnguyen\sample' -Directory | Select-Object -First 1
foreach ($p in @(@('avatar.1ap-v1as280h8.svg', 'avatar.svg'), @('tnv_arrow_r.3ylk018pti0r-.svg', 'tnv_arrow_r.svg'), @('disabled_arrow_left.0hbl8735pgngb.svg', 'disabled_arrow_left.svg'))) {
  $src = Join-Path $sample.FullName $p[0]
  $dst = Join-Path $imgDir $p[1]
  if ((Test-Path $src) -and -not ((Test-Path $dst) -and (Get-Item $dst).Length -gt 0)) { Copy-Item $src $dst; [void]$log.Add("COPY $($p[0])") }
}
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'download.log'), ($log -join "`n"), [Text.Encoding]::UTF8)
