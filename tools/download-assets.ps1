# Tải font + icon giao diện từ thi.trangnguyen.edu.vn về thư mục assets/ để chạy offline,
# và tải Apache PDFBox (đọc chữ trong PDF) về tools/lib.
# Chạy: powershell -NoProfile -ExecutionPolicy Bypass -File tools\download-assets.ps1
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Split-Path $PSScriptRoot -Parent
$base = 'https://thi.trangnguyen.edu.vn'
$fontDir = Join-Path $root 'assets\fonts'
$imgDir = Join-Path $root 'assets\images'
$libDir = Join-Path $PSScriptRoot 'lib'
New-Item -ItemType Directory -Force $fontDir, $imgDir, $libDir | Out-Null

$log = New-Object Collections.ArrayList
function Get-File($url, $dst) {
  if ((Test-Path $dst) -and (Get-Item $dst).Length -gt 0) { [void]$log.Add("SKIP $dst"); return }
  try {
    Invoke-WebRequest -Uri $url -OutFile $dst -UseBasicParsing -TimeoutSec 120 -Headers @{ 'User-Agent' = 'Mozilla/5.0' }
    [void]$log.Add("OK   $url -> $((Get-Item $dst).Length) bytes")
  } catch {
    [void]$log.Add("FAIL $url : $($_.Exception.Message)")
  }
}

$fonts = @{
  'SNPro_Variable.woff2'   = '/_next/static/media/SNPro_Variable-s.p.437fsjnnq_u8y.woff2'
  'PaytoneOne_Regular.ttf' = '/_next/static/media/PaytoneOne_Regular-s.p.42vbxrj4vajnf.ttf'
}
foreach ($k in $fonts.Keys) { Get-File ($base + $fonts[$k]) (Join-Path $fontDir $k) }

$images = @('tnv_num.svg', 'tnv_num_active.svg', 'tnv_time.svg', 'tnv_gradua.svg', 'tnv_arrow_l_gray.svg',
            'tnv_arrow_2_l.svg', 'tnv_arrow_2_r.svg', 'tnv_arrow_r.svg', 'disabled_arrow_left.svg', 'tnv_close_remove.svg',
            'trang-nguyen-logo.svg')
foreach ($n in $images) { Get-File "$base/assets/images/$n" (Join-Path $imgDir $n) }

# Icon có sẵn trong các bản lưu trang mẫu (tên file có hậu tố hash -> đổi về tên gọn)
$sampleDirs = Get-ChildItem 'D:\tools\hoandv\trangnguyen\sample' -Directory
$wanted = @('avatar', 'tnv_arrow_r', 'disabled_arrow_left', 'icon-hoc-gioi', 'icon-luyen', 'icon-thi-hay', 'icon-game',
            'icon-notify', 'icon-arrow-down', 'reward', 'inprocess', 'yellow_l', 'yellow_r')
foreach ($d in $sampleDirs) {
  foreach ($f in (Get-ChildItem $d.FullName -Filter *.svg)) {
    $short = ($f.Name -split '\.')[0]
    if ($wanted -contains $short) {
      $dst = Join-Path $imgDir ($short + '.svg')
      if (-not (Test-Path $dst)) { Copy-Item $f.FullName $dst; [void]$log.Add("COPY $($f.Name) -> $short.svg") }
    }
  }
}

# Apache PDFBox (Apache License 2.0) từ Maven Central
Get-File 'https://repo1.maven.org/maven2/org/apache/pdfbox/pdfbox-app/3.0.3/pdfbox-app-3.0.3.jar' (Join-Path $libDir 'pdfbox-app.jar')

[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'download.log'), ($log -join "`n"), [Text.Encoding]::UTF8)
