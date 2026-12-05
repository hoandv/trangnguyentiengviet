# Đọc toàn bộ thư mục documents -> data.js (window.EXAM_GROUPS) + img/
# Chạy: powershell -NoProfile -ExecutionPolicy Bypass -File tools\build-data.ps1
#
# Quy tắc:
#  - Mỗi mục cấp 1 trong documents là một nhóm (cột trái). Thư mục: tên thư mục; file: tên file bỏ đuôi, bỏ "(1)", "(2)".
#  - Đọc mọi file docx/pdf (kể cả file "đáp án"). Bỏ qua PDF dạng ảnh scan và file không có câu hỏi dạng chữ.
#  - "Vòng ôn số N" -> "Đề số N". File có "VÒNG N" -> vòng N; trong file có "ĐỀ SỐ M" thì tách từng đề.
#  - "CHUYÊN ĐỀ N: ..." + "1. MỤC" -> mỗi mục một đề; "CHỦ ĐIỂM N – ..." -> mỗi chủ điểm một đề.
#  - Gặp tiêu đề "HƯỚNG DẪN"/"ĐÁP ÁN" (sau phần câu hỏi) thì dừng đọc đề hiện tại; bỏ đoạn "Hướng dẫn giải" của từng câu.
#  - Mỗi đề lấy tối đa 30 câu đầu tiên.
Add-Type -AssemblyName System.IO.Compression
$ErrorActionPreference = 'Stop'
$MAX_Q = 30
$docs = 'D:\tools\hoandv\trangnguyen\documents'
$root = Split-Path $PSScriptRoot -Parent
$imgRoot = Join-Path $root 'img'
$jar = Join-Path $PSScriptRoot 'lib\pdfbox-app.jar'
$tmp = Join-Path $env:TEMP 'tntv_build'
New-Item -ItemType Directory -Force $imgRoot, $tmp | Out-Null
$log = New-Object Collections.ArrayList
function Log($m) { [void]$log.Add($m); Write-Output $m }
function NFC($s) { if ($null -eq $s) { return '' } return $s.Normalize([Text.NormalizationForm]::FormC) }

$IMG_RE = '\{\{IMG:([^}]+)\}\}'
$NOISE_PATTERNS = @('Nhóm tài liệu tiểu học', 'facebook\.com/groups', '^-[\s-]{10,}$', '^Đăng ký tài li', '^Liên hệ:?\s*zalo',
           '^\d{1,3}$', '^[\d\s\.]{9,}$', '968\.?089\.?869', 'MạnhTrường\s*$', '^Zalo:\s*Mạnh Trường',
           # chân trang / quảng cáo của bộ tài liệu ToanIQ (bản chuyển từ ảnh scan)
           '(?i)to[áa]n\s*[il]q|hệ thống phát triển toán', '0948\.?228|228\.?325|^[\d\.\s]{3,12}$', '(?i)^zalo$|quét mã qr',
           '(?i)^nghiêm cấm|đăng ký cập nhật đề thi|liên hệ trực tiếp đặt mua|^cô trang cung cấp|^hỗ trợ tư vấn học tập',
           '(?i)^(tel|email|website)\s*[–:-]', '^[•\*]\s*$')
$STOP_RE = '^(HƯỚNG DẪN( GIẢI)?|ĐÁP ÁN|LỜI GIẢI)\s*:?\s*$'
# câu bắt xem tranh / nghe âm thanh (chỉ xét dòng đề bài đầu tiên, tránh bắt nhầm chữ "bức tranh" trong đoạn văn)
$PICTURE_RE = '(?i)(bức tranh|hình ảnh|bức ảnh|tranh|hình)\s*(sau|dưới đây|bên|này)|quan sát (bức )?(tranh|hình|ảnh)|phù hợp với (bức )?(hình|tranh|ảnh)|^nghe |nghe (đoạn|bài|câu|âm thanh)'

function Clean-GroupName($name) {
  $n = NFC $name
  $n = $n -replace '(?i)\.(rar|zip|docx?|pdf)$', ''
  $n = $n -replace '\s*\(\d+\)', ''
  return ($n -replace '\s+', ' ').Trim()
}
function Sentence($s) {
  $t = (NFC $s).ToLower()
  if ($t.Length -gt 0) { $t = $t.Substring(0, 1).ToUpper() + $t.Substring(1) }
  return ($t -replace '\bvòng\b', 'Vòng' -replace '\bđề số\b', 'Đề số' -replace '\bchuyên đề\b', 'Chuyên đề')
}

# ---------- đọc file ----------
function Open-Zip($path) {
  $fs = New-Object IO.FileStream($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
  return @{ fs = $fs; zip = (New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Read)) }
}
function Read-Entry($zip, $name) {
  $e = $zip.GetEntry($name); if (-not $e) { return $null }
  $s = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); $t = $s.ReadToEnd(); $s.Close(); return $t
}

# docx -> danh sách đoạn văn; ảnh được lưu vào img/<key>/ và thay bằng {{IMG:url}}
function Read-Docx($path, $key) {
  $ns = New-Object Xml.XmlNamespaceManager (New-Object Xml.NameTable)
  $ns.AddNamespace('w', 'http://schemas.openxmlformats.org/wordprocessingml/2006/main')
  $ns.AddNamespace('a', 'http://schemas.openxmlformats.org/drawingml/2006/main')
  $ns.AddNamespace('v', 'urn:schemas-microsoft-com:vml')
  $ns.AddNamespace('wp', 'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing')
  $ns.AddNamespace('rel', 'http://schemas.openxmlformats.org/package/2006/relationships')
  $rNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
  $CM = 360000   # EMU / cm
  $z = Open-Zip $path
  try {
    $doc = New-Object Xml.XmlDocument; $doc.LoadXml((Read-Entry $z.zip 'word/document.xml'))
    $rels = New-Object Xml.XmlDocument; $rels.LoadXml((Read-Entry $z.zip 'word/_rels/document.xml.rels'))
    $map = @{}
    foreach ($r in $rels.SelectNodes('//rel:Relationship', $ns)) { $map[$r.GetAttribute('Id')] = $r.GetAttribute('Target') }
    $outDir = Join-Path $imgRoot $key
    $saved = @{}
    $paras = New-Object Collections.ArrayList
    foreach ($p in $doc.SelectNodes('//w:body//w:p', $ns)) {
      $sb = New-Object Text.StringBuilder
      foreach ($n in $p.SelectNodes('.//w:t | .//w:br | .//w:tab | .//a:blip | .//v:imagedata', $ns)) {
        switch ($n.LocalName) {
          't' { [void]$sb.Append($n.InnerText) }
          'br' { [void]$sb.Append("`n") }
          'tab' { [void]$sb.Append("`t") }
          default {
            $rid = if ($n.LocalName -eq 'blip') { $n.GetAttribute('embed', $rNs) } else { $n.GetAttribute('id', $rNs) }
            if (-not $rid -or -not $map[$rid]) { break }
            # ảnh trang trí: biểu tượng nhỏ (< 1cm) hoặc khung/nền phủ gần cả trang -> bỏ
            $ext = $n.SelectSingleNode('ancestor::wp:inline/wp:extent | ancestor::wp:anchor/wp:extent', $ns)
            if ($ext) {
              $cx = [double]$ext.GetAttribute('cx') / $CM; $cy = [double]$ext.GetAttribute('cy') / $CM
              if ($cx -lt 1 -or $cy -lt 1 -or ($cx -ge 14 -and $cy -ge 10)) { break }
            }
            if (-not $saved.ContainsKey($rid)) {
              $t = $map[$rid] -replace '^/?word/', ''
              $e = $z.zip.GetEntry('word/' + $t)
              if (-not $e) { break }
              $name = [IO.Path]::GetFileName($t)
              if ($name -match '\.(emf|wmf)$') { break }   # trình duyệt không hiển thị được
              New-Item -ItemType Directory -Force $outDir | Out-Null
              $in = $e.Open(); $fs = [IO.File]::Create((Join-Path $outDir $name)); $in.CopyTo($fs); $fs.Close(); $in.Close()
              $saved[$rid] = "img/$key/$name"
            }
            [void]$sb.Append('{{IMG:' + $saved[$rid] + '}}')
          }
        }
      }
      foreach ($line in ($sb.ToString() -split "`n")) { [void]$paras.Add((NFC $line)) }
    }
    return , $paras
  } finally { $z.zip.Dispose(); $z.fs.Close() }
}

function Test-PdfHasText($path) {
  $fs = [IO.File]::OpenRead($path)
  try {
    $len = [int][Math]::Min($fs.Length, 6MB); $buf = New-Object byte[] $len; [void]$fs.Read($buf, 0, $len)
  } finally { $fs.Close() }
  return ([Text.Encoding]::GetEncoding(28591).GetString($buf).Contains('/Font'))
}
$pdfN = 0
$pdfDump = Join-Path $PSScriptRoot 'PdfDump.java'
# PDF -> các dòng chữ, ảnh được lưu vào img/<key>/ và chèn đúng vị trí dưới dạng {{IMG:url}}
function Read-Pdf($path, $key) {
  $script:pdfN++
  # Java trên Windows dễ hỏng đường dẫn có dấu -> chép sang tên tạm không dấu
  $src = Join-Path $tmp "p$($script:pdfN).pdf"; $o = Join-Path $tmp "p$($script:pdfN).txt"
  Copy-Item $path $src -Force
  $outDir = Join-Path $imgRoot $key
  if (Test-Path $outDir) { Remove-Item -Recurse -Force $outDir }
  & java -cp $jar $pdfDump $src $o $outDir "img/$key/" 2>&1 | Out-Null
  Remove-Item $src -ErrorAction SilentlyContinue
  if (-not (Test-Path $o)) { return $null }
  $lines = [IO.File]::ReadAllLines($o, [Text.Encoding]::UTF8) | ForEach-Object { NFC $_ }
  Remove-Item $o
  return , @($lines)
}

# ---------- định dạng cũ (11 đề: "Câu N" / "Chọn một đáp án đúng" / "A" ...) ----------
function Parse-OldFormat($paras) {
  $questions = New-Object Collections.ArrayList
  $q = $null; $opt = $null
  foreach ($raw in $paras) {
    $imgs = @([regex]::Matches($raw, $IMG_RE) | ForEach-Object { $_.Groups[1].Value })
    $text = ([regex]::Replace($raw, $IMG_RE, '')).Trim()
    if ($text -match $STOP_RE) { break }
    if ($text -match '^Câu (\d+)$') {
      if ([int]$Matches[1] -eq 1 -and $questions.Count -gt 0) { break }   # sang phần đáp án
      $q = [ordered]@{ n = [int]$Matches[1]; text = ''; images = @(); type = 'input'; options = (New-Object Collections.ArrayList) }
      [void]$questions.Add($q); $opt = $null; continue
    }
    if (-not $q) { continue }
    if ($text -eq 'Chọn một đáp án đúng') { $q.type = 'mc'; continue }
    if ($text -eq 'Nhập đáp án') { $q.type = 'input'; continue }
    if ($q.type -eq 'mc' -and $text -cmatch '^[A-E]$') {
      $opt = [ordered]@{ key = $text; text = ''; images = @($imgs) }
      [void]$q.options.Add($opt); continue
    }
    $target = if ($opt) { $opt } else { $q }
    if ($text) { $target.text = (($target.text + "`n" + $text).Trim()) }
    if ($imgs.Count) { $target.images = @($target.images) + $imgs }
  }
  foreach ($x in $questions) { if ($x.type -eq 'mc' -and $x.options.Count -lt 2) { $x.type = 'input' } }
  for ($i = 0; $i -lt $questions.Count; $i++) { $questions[$i] = Convert-OldMatch $questions[$i] }
  return , (Set-Numbers @($questions | Select-Object -First $MAX_Q | Where-Object { $_.text -or $_.images.Count }))
}

# ---------- định dạng chung (PDF và docx dạng "Câu N. ... a. b. c. d.") ----------
function Join-Lines($lines) {
  $sb = New-Object Text.StringBuilder
  $prev = ''
  foreach ($l in $lines) {
    $t = ($l -replace '\t+', '   ' -replace '\s{2,}', ' ').Trim()
    if (-not $t) { continue }
    if ($sb.Length -eq 0) { [void]$sb.Append($t) }
    elseif ($prev -notmatch '[\.\?!:"”»\)…]$' -and $t -cmatch '^[\p{Ll}(,]') { [void]$sb.Append(' ' + $t) }
    # dòng kết thúc bằng số thứ tự câu "(3)" của đoạn văn -> câu tiếp theo cùng đoạn, không xuống dòng
    elseif ($prev -match '\(\d{1,2}\)$') { [void]$sb.Append(' ' + $t) }
    else { [void]$sb.Append("`n" + $t) }
    $prev = $t
  }
  return $sb.ToString()
}
# ---------- câu nối 2 cột ----------
$MATCH_RE = '(?i)\b(nối|ghép)\b'
function New-MatchQuestion($text, $images, $left, $right) {
  return [ordered]@{ n = 0; text = $text; images = @($images); type = 'match'; options = @();
                     left = @($left); right = @($right) }
}
function Item($t, $img) { return [ordered]@{ text = (($t -replace '\s+', ' ').Trim()); images = @($img | Where-Object { $_ }) } }

# Dạng PDF: "1. Bộ quân phục này a. Là người em ..." (vế trái đánh số, vế phải đánh chữ a/b/c; chữ dài xuống dòng)
#        hoặc "ghép hình ảnh với câu": N ảnh rồi N câu
function Try-Match($lines) {
  $plain = @($lines | ForEach-Object { ([regex]::Replace($_, $IMG_RE, '')).Trim() })
  if (($plain -join ' ') -notmatch $MATCH_RE) { return $null }
  $start = -1
  for ($i = 1; $i -lt $plain.Count; $i++) { if ($plain[$i] -match '^1\s*[\.\)/]\s*\S') { $start = $i; break } }
  if ($start -gt 0) {
    $qText = Join-Lines @($plain[0..($start - 1)])
    $qImgs = @([regex]::Matches(($lines[0..($start - 1)] -join "`n"), $IMG_RE) | ForEach-Object { $_.Groups[1].Value })
    $rest = ($plain[$start..($plain.Count - 1)] | Where-Object { $_ }) -join "`n"
    $ms = [regex]::Matches($rest, '(?<![\p{L}\p{N}])([1-9]|[a-e])\s*[\.\)/]\s*')
    $left = New-Object Collections.ArrayList; $right = New-Object Collections.ArrayList
    $nextNum = 1; $nextChr = [int][char]'a'
    $toks = New-Object Collections.ArrayList
    foreach ($m in $ms) {
      $v = $m.Groups[1].Value
      if ($v -match '^\d$' -and [int]$v -eq $nextNum) { [void]$toks.Add(@{ side = 'L'; m = $m }); $nextNum++ }
      elseif ($v -cmatch '^[a-e]$' -and [int][char]$v -eq $nextChr) { [void]$toks.Add(@{ side = 'R'; m = $m }); $nextChr++ }
    }
    for ($k = 0; $k -lt $toks.Count; $k++) {
      $s = $toks[$k].m.Index + $toks[$k].m.Length
      $e = if ($k + 1 -lt $toks.Count) { $toks[$k + 1].m.Index } else { $rest.Length }
      $t = $rest.Substring($s, $e - $s)
      if ($toks[$k].side -eq 'L') { [void]$left.Add((Item $t $null)) } else { [void]$right.Add((Item $t $null)) }
    }
    if ($left.Count -ge 2 -and $left.Count -eq $right.Count -and -not ($left + $right | Where-Object { -not $_.text })) {
      return (New-MatchQuestion $qText $qImgs $left $right)
    }
    return $null
  }
  # ghép hình ảnh: các dòng ảnh rồi các dòng câu
  $imgs = @([regex]::Matches(($lines -join "`n"), $IMG_RE) | ForEach-Object { $_.Groups[1].Value })
  $firstImg = -1
  for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match $IMG_RE) { $firstImg = $i; break } }
  if ($imgs.Count -ge 2 -and $firstImg -gt 0) {
    $after = @($plain[($firstImg)..($plain.Count - 1)] | Where-Object { $_ })
    if ($after.Count -eq $imgs.Count) {
      $left = @($imgs | ForEach-Object { Item '' $_ })
      $right = @($after | ForEach-Object { Item $_ $null })
      return (New-MatchQuestion (Join-Lines @($plain[0..($firstImg - 1)])) @() $left $right)
    }
  }
  return $null
}

# Dạng Word (11 đề): bảng 2 cột "1/bao la" | "a/êm đềm" nằm trong phần đề bài
function Convert-OldMatch($q) {
  $ls = @($q.text -split "`n")
  $L = @($ls | Where-Object { $_ -match '^\s*\d+\s*/' })
  $R = @($ls | Where-Object { $_ -cmatch '^\s*[a-e]\s*/' })
  if ($L.Count -lt 2 -or $L.Count -ne $R.Count -or ($q.text -notmatch $MATCH_RE)) { return $q }
  # bỏ các ô của bảng và các dòng đáp án dạng "A. 1-a, 2-b, 3-c" / "Chọn một đáp án đúng" bị gõ sai lọt vào đề bài
  $text = (($ls | Where-Object { $_ -notmatch '^\s*\d+\s*/' -and $_ -cnotmatch '^\s*[a-e]\s*/' -and
                                 $_ -notmatch '^\s*Chọn một đáp án' -and $_ -notmatch '^\s*[A-D]\s*\.?\s*\.?\s*\d\s*-\s*[a-e]' }) -join "`n").Trim()
  $m = New-MatchQuestion $text $q.images @($L | ForEach-Object { Item ($_ -replace '^\s*\d+\s*/', '') $null }) @($R | ForEach-Object { Item ($_ -replace '^\s*[a-e]\s*/', '') $null })
  $m.n = $q.n
  return $m
}

function Build-Question($lines, $hasImageSource) {
  $mq = Try-Match $lines
  if ($mq) { return $mq }
  # đáp án "A." nằm cùng dòng với đề bài ("...hoạt động? A. Bố chơi đàn...") -> tách ra dòng riêng
  $hasStart = [bool]($lines | Where-Object { ([regex]::Replace($_, $IMG_RE, '')).Trim() -cmatch '^[Aa]\s*[\.\)/]' })
  if (-not $hasStart) {
    $tmpL = New-Object Collections.ArrayList
    $done = $false
    foreach ($l in $lines) {
      $mm = [regex]::Match($l, '(?<=\S)\s+(?=A\s*[\.\)/]\s*\S)')
      if (-not $done -and $mm.Success -and ($lines -join ' ') -cmatch '(?<![\p{L}\p{N}])B\s*[\.\)/]') {
        [void]$tmpL.Add($l.Substring(0, $mm.Index)); [void]$tmpL.Add($l.Substring($mm.Index).Trim()); $done = $true
      } else { [void]$tmpL.Add($l) }
    }
    $lines = @($tmpL)
  }
  $all = ($lines -join "`n")
  $imgsAll = @([regex]::Matches($all, $IMG_RE) | ForEach-Object { $_.Groups[1].Value })
  # tìm dòng bắt đầu phần đáp án (A. / a. / a/)
  $start = -1; $upper = $true
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $t = ([regex]::Replace($lines[$i], $IMG_RE, '')).Trim()
    if ($t -cmatch '^A\s*[\.\)/]') { $start = $i; $upper = $true; break }
    if ($t -cmatch '^a\s*[\.\)/]') { $start = $i; $upper = $false; break }
  }
  $q = [ordered]@{ n = 0; text = ''; images = @(); type = 'input'; options = (New-Object Collections.ArrayList) }
  $textLines = if ($start -ge 0) { @($lines[0..([Math]::Max(0, $start - 1))]) } else { @($lines) }
  if ($start -eq 0) { $textLines = @() }
  $tl = $textLines -join "`n"
  $q.images = @([regex]::Matches($tl, $IMG_RE) | ForEach-Object { $_.Groups[1].Value })
  $q.text = Join-Lines (([regex]::Replace($tl, $IMG_RE, '')) -split "`n")
  if ($start -ge 0) {
    $optSrc = ($lines[$start..($lines.Count - 1)] -join "`n")
    $letters = if ($upper) { 'ABCDE' } else { 'abcde' }
    $re = if ($upper) { '(?<![\p{L}\p{N}])([A-E])\s*[\.\)/]' } else { '(?<![\p{L}\p{N}])([a-e])\s*[\.\)/]' }
    $ms = [regex]::Matches($optSrc, $re)
    # đáp án của 2 câu bị trộn vào nhau (bản chuyển từ ảnh scan: "a/ ... a/ ...") -> không dùng được
    $dup = $ms | Group-Object { $_.Groups[1].Value } | Where-Object { $_.Count -gt 1 }
    if ($dup -and $optSrc -match '/') { return $null }
    $accepted = New-Object Collections.ArrayList
    if ($dup) {
      $expect = 0
      foreach ($m in $ms) {
        if ($expect -lt 5 -and $m.Groups[1].Value -ceq $letters[$expect].ToString()) { [void]$accepted.Add($m); $expect++ }
      }
    } else {
      # mỗi chữ cái xuất hiện 1 lần; đáp án 2 cột có thể nằm lệch thứ tự ("a/ X  c/ Y" rồi "b/ Z  d/ W")
      $byLetter = @{}
      foreach ($m in $ms) { $byLetter[$m.Groups[1].Value] = $m }
      for ($x = 0; $x -lt 5; $x++) { $lt = $letters[$x].ToString(); if ($byLetter.ContainsKey($lt)) { [void]$accepted.Add($byLetter[$lt]) } else { break } }
    }
    $posOrder = @($accepted | Sort-Object Index)
    if ($accepted.Count -ge 2) {
      for ($k = 0; $k -lt $accepted.Count; $k++) {
        $s = $accepted[$k].Index + $accepted[$k].Length
        $nextM = $posOrder | Where-Object { $_.Index -gt $accepted[$k].Index } | Select-Object -First 1
        $e = if ($nextM) { $nextM.Index } else { $optSrc.Length }
        $isLastPos = -not $nextM
        $chunk = $optSrc.Substring($s, $e - $s)
        if ($isLastPos) {
          # đáp án cuối: chỉ giữ dòng đầu + các dòng bị ngắt (bắt đầu bằng chữ thường), bỏ phần bài tiếp theo bị dính vào
          $cl = $chunk -split "`n"
          $keep = New-Object Collections.ArrayList
          [void]$keep.Add($cl[0])
          for ($j = 1; $j -lt $cl.Count; $j++) {
            $tj = ([regex]::Replace($cl[$j], $IMG_RE, '')).Trim()
            $prevT = ([regex]::Replace($keep[$keep.Count - 1], $IMG_RE, '')).Trim()
            if (-not $tj -and $cl[$j] -match $IMG_RE) { [void]$keep.Add($cl[$j]); continue }
            if ($tj -cmatch '^[\p{Ll}(,]' -and $prevT -notmatch '[\.\?!]$') { [void]$keep.Add($cl[$j]) } else { break }
          }
          $chunk = $keep -join "`n"
        }
        $oimgs = @([regex]::Matches($chunk, $IMG_RE) | ForEach-Object { $_.Groups[1].Value })
        $otext = (([regex]::Replace($chunk, $IMG_RE, '')) -replace '\s+', ' ').Trim()
        # dãy tiếng xáo trộn của đề ("hát./em/Cô/tập/dạy") bị dính vào đáp án -> đưa về đề bài
        $sm2 = [regex]::Match($otext, '(?<!\S)(?:[^\s/]+/){3,}[^\s/]*(?!\S)')
        if ($sm2.Success) {
          if ($q.text -notmatch '(?:[^\s/]+/\s?){3,}') { $q.text = ($q.text + "`n" + $sm2.Value).Trim() }
          $otext = ($otext.Remove($sm2.Index, $sm2.Length) -replace '\s+', ' ').Trim()
        }
        [void]$q.options.Add([ordered]@{ key = 'ABCDE'[$k].ToString(); text = $otext; images = $oimgs })
      }
      $q.type = 'mc'
    } else {
      $q.text = Join-Lines (([regex]::Replace($all, $IMG_RE, '')) -split "`n")
    }
  }
  if (-not $q.text -and $q.images.Count -eq 0) { return $null }
  # câu nối/ghép mà không tách được 2 cột -> bỏ
  if ($q.text -match '(?i)ghép\s*(2|hai)\s*vế|^hãy ghép|^nối\s') { return $null }
  # câu cần tranh/âm thanh nhưng nguồn không có ảnh (PDF) -> bỏ
  if ($imgsAll.Count -eq 0 -and (($q.text -split "`n")[0]) -match $PICTURE_RE) { return $null }
  if ($q.type -eq 'mc' -and ($q.options | Where-Object { -not $_.text -and $_.images.Count -eq 0 })) { return $null }
  return $q
}
function Parse-Questions($lines, $hasImageSource) {
  $qs = New-Object Collections.ArrayList
  $cur = $null; $last = 0
  $explain = $false   # đang ở đoạn "Hướng dẫn giải" của câu hiện tại
  foreach ($raw in $lines) {
    $plain = ([regex]::Replace($raw, $IMG_RE, '')).Trim()
    if ($plain -match '^(?i:câu)(?:\s*(?i:hỏi))?\s*(\d+)\s*[\.:\)]\s*(.*)$' -or $plain -match '^(?i:câu)(?:\s*(?i:hỏi))?\s*(\d+)\s+(\S.*)$') {
      $n = [int]$Matches[1]
      if ($last -eq 0 -or $n -eq $last + 1 -or $n -eq 1) {
        if ($cur) { [void]$qs.Add($cur) }
        $imgPart = ([regex]::Matches($raw, $IMG_RE) | ForEach-Object { $_.Value }) -join ''
        $cur = @{ n = $n; lines = (New-Object Collections.ArrayList); hasOpt = $false }
        [void]$cur.lines.Add($Matches[2] + $imgPart)
        $last = $n; $explain = $false
        continue
      }
    }
    if ($plain -match '^(?i)hướng dẫn giải') { $explain = $true; continue }
    if ($explain) {
      # trong bản đáp án, có câu bị đặt đáp án A-D SAU phần hướng dẫn -> vẫn lấy đáp án
      if ($cur -and -not $cur.hasOpt -and $plain -cmatch '^[Aa]\s*[\.\)/]\s*\S') { $explain = $false } else { continue }
    }
    if ($cur) {
      if ($plain -cmatch '^[Aa]\s*[\.\)/]\s*\S') { $cur.hasOpt = $true }
      [void]$cur.lines.Add($raw)
    }
  }
  if ($cur) { [void]$qs.Add($cur) }
  $out = New-Object Collections.ArrayList
  # chỉ lấy 30 câu đầu tiên của đề (tính theo câu gốc, kể cả câu phải bỏ qua)
  foreach ($b in @($qs | Select-Object -First $MAX_Q)) {
    $q = Build-Question @($b.lines) $hasImageSource
    if ($q) { $q.n = $b.n; [void]$out.Add($q) }
  }
  return , (Set-Numbers @($out))
}

# Giữ số câu gốc nếu tăng dần (vd. "Câu hỏi 4" vẫn là câu 4); nếu đề đánh số lại theo từng bài thì đánh số liên tục 1..n
function Set-Numbers($qs) {
  $ok = $true; $prev = 0
  foreach ($q in $qs) { if (-not $q.n -or [int]$q.n -le $prev) { $ok = $false; break }; $prev = [int]$q.n }
  $i = 0
  foreach ($q in $qs) { $i++; if (-not $ok) { $q.n = $i } }
  return , @($qs)
}

# Tách 1 file thành các đề
function Split-Exams($lines, $fileTitle, $hasImageSource) {
  # tách các dòng bị dính (bản chuyển đổi hay gộp): "... lời giải Câu 3: ...", "... Hướng dẫn giải", "CHỦ ĐIỂM 2 – ... Câu 1: ..."
  $isAnswerFile = $fileTitle -match '(?i)đáp án'
  $split = New-Object Collections.ArrayList
  foreach ($l in $lines) {
    foreach ($piece in [regex]::Split($l, '\s+(?=Câu\s*(?:hỏi\s*)?\d+\s*:)|\s+(?=Hướng dẫn giải)|\s+(?=\*?\s*CHỦ ĐIỂM\s*\d)|\s+(?=Bài luyện tập\s*$)')) {
      # chỗ trống đã điền sẵn đáp án trong bản "đáp án": "...tr....ình tự" -> "......ình tự"
      $piece = [regex]::Replace($piece, '(\.{2,}|…+)\s*[\p{L}]{1,3}\s*(\.{2,}|…+)', '......')
      if ($isAnswerFile) {
        # "Chó ...treo........mèo", ".....soan....." -> "......"
        $piece = [regex]::Replace($piece, '(\.{2,}|…+)[\p{L}]{1,7}(\.{2,}|…+)', '......')
        # chỗ trống ngắn (1-4 chấm) dính liền với chữ đã điền: "học .một sàng", "và ...trồng" -> "......"
        $piece = [regex]::Replace($piece, '(?<=^|\s)\.{1,4}(?=\p{L})[\p{L}]+', '......')
        # rác OCR ở cuối dòng: "|| 7"
        $piece = $piece -replace '\s*\|\|.*$', ''
      }
      [void]$split.Add($piece)
    }
  }
  # dòng rác OCR trong bản chuyển từ ảnh scan (chữ ký "Cô Trang" bị cắt, chữ cái lẻ trong tranh...)
  $ANSWER_NOISE = '^(Cô\s*T\w{0,4}|Co|Tr|ar|[A-Z]{2,4}|\d{1,2}\s*:)$'
  $clean = New-Object Collections.ArrayList
  foreach ($l in $split) {
    $p = ([regex]::Replace($l, $IMG_RE, '')).Trim()
    $isNoise = $isAnswerFile -and $p -cmatch $ANSWER_NOISE
    foreach ($r in $NOISE_PATTERNS) { if ($p -match $r) { $isNoise = $true; break } }
    if (-not $isNoise) { [void]$clean.Add($l) }
  }
  $plainAll = @($clean | ForEach-Object { ([regex]::Replace($_, $IMG_RE, '')).Trim() })
  $sections = New-Object Collections.ArrayList   # @{ title; sort; lines }
  $cur = $null; $stopped = $false
  $hasOnTap = [bool]($plainAll | Where-Object { $_ -match '^Vòng ôn số\s*\d+' })
  $hasChuyenDe = [bool]($plainAll | Where-Object { $_ -match '^CHUYÊN ĐỀ\s*\d+\s*:' })
  $CHU_DIEM_RE = '^\*?\s*CHỦ ĐIỂM\s*(\d+)\s*[–\-:]\s*(.+)$'
  $hasChuDiem = -not $hasChuyenDe -and [bool]($plainAll | Where-Object { $_ -match $CHU_DIEM_RE })
  $vong = $null; $vongTitle = $null
  foreach ($p in $plainAll) { if ($p -match '^(?:TRẠNG NGUYÊN.*)?VÒNG\s*(\d+)') { $vong = [int]$Matches[1]; break } }
  foreach ($p in $plainAll) { if ($p -cmatch '^VÒNG\s*\d+.*' ) { $vongTitle = Sentence $p; break } }
  if (-not $vong -and $fileTitle -match '(?i)vòng\s*(\d+)') { $vong = [int]$Matches[1] }
  $cd = ''; $cdNum = 0
  for ($i = 0; $i -lt $clean.Count; $i++) {
    $raw = $clean[$i]; $p = $plainAll[$i]
    $newTitle = $null; $sort = 0
    if ($hasOnTap -and $p -match '^Vòng ôn số\s*(\d+)') {
      $newTitle = "Đề số $($Matches[1])"; $sort = [int]$Matches[1]
    } elseif ($hasChuyenDe -and $p -match '^CHUYÊN ĐỀ\s*(\d+)\s*:\s*(.+)$') {
      $cdNum = [int]$Matches[1]; $cd = Sentence $Matches[2]; continue
    } elseif ($hasChuyenDe -and $cdNum -gt 0 -and ($sm = [regex]::Match($p, '^(\d{1,2})\s*\.\s*(.{3,})$')).Success -and
              $sm.Groups[2].Value -cnotmatch '\p{Ll}' -and $sm.Groups[2].Value -match '\p{L}{2}') {
      $newTitle = "Chuyên đề $cdNum - ${cd}: $(Sentence $sm.Groups[2].Value)"; $sort = $cdNum * 100 + [int]$sm.Groups[1].Value
    } elseif ($hasChuDiem -and ($cm = [regex]::Match($p, $CHU_DIEM_RE)).Success) {
      $newTitle = "Chủ điểm $($cm.Groups[1].Value) - $(Sentence $cm.Groups[2].Value)"; $sort = [int]$cm.Groups[1].Value
    } elseif (-not $hasOnTap -and -not $hasChuyenDe -and -not $hasChuDiem -and $p -match '^ĐỀ SỐ\s*(\d+)') {
      $m = [int]$Matches[1]
      $newTitle = if ($vong) { "Vòng $vong - Đề số $m" } else { "$fileTitle - Đề số $m" }
      $sort = ([int]$vong) * 100 + $m
    }
    if ($newTitle) {
      $cur = @{ title = $newTitle; sort = $sort; lines = (New-Object Collections.ArrayList) }
      [void]$sections.Add($cur); $stopped = $false; continue
    }
    # "HƯỚNG DẪN"/"ĐÁP ÁN" chỉ là dấu hiệu phần lời giải khi đề hiện tại đã có câu hỏi
    # (bản đáp án có chữ "ĐÁP ÁN" ở đầu tài liệu, trước mọi câu hỏi -> bỏ qua)
    if ($p -cmatch $STOP_RE) {
      if ($cur -and ($cur.lines | Where-Object { $_ -match '^(?i)\s*câu\s*(hỏi\s*)?\d+' })) { $stopped = $true }
      continue
    }
    if ($stopped) { continue }
    if (-not $cur) {
      if ($hasOnTap -or $hasChuyenDe -or $hasChuDiem) { continue }
      $t = if ($vongTitle) { $vongTitle } elseif ($vong) { "Vòng $vong" } else { $fileTitle }
      $cur = @{ title = $t; sort = ([int]$vong) * 100; lines = (New-Object Collections.ArrayList) }
      [void]$sections.Add($cur)
    }
    [void]$cur.lines.Add($raw)
  }
  $exams = New-Object Collections.ArrayList
  foreach ($s in $sections) {
    $qs = Parse-Questions @($s.lines) $hasImageSource
    if ($qs.Count -ge 3) { [void]$exams.Add(@{ title = $s.title; sort = $s.sort; questions = $qs }) }
    elseif ($qs.Count -gt 0) { $m = "  BỎ QUA (chỉ đọc được $($qs.Count) câu): $($s.title)"; [void]$log.Add($m); Write-Host $m }
  }
  return , @($exams)
}

# ---------- đọc 1 file thành danh sách đề ----------
# (trong hàm không dùng Log vì Write-Output sẽ lẫn vào giá trị trả về)
function LogH($m) { [void]$log.Add($m); Write-Host $m }
# khóa so sánh nội dung câu hỏi: 40 chữ cái/số đầu tiên, bỏ dấu câu và khoảng trắng
function Text-Key($s) {
  $t = ((NFC "$s").ToLower() -replace '[^\p{L}\p{N}]', '')
  if ($t.Length -gt 40) { $t = $t.Substring(0, 40) }
  return $t
}

function Read-DocxExams($path, $key, $fname, $fileTitle) {
  $paras = Read-Docx $path $key
  if ($paras -contains 'Chọn một đáp án đúng') {
    $qs = Parse-OldFormat $paras
    $num = [regex]::Match($fname, '\d+').Value
    $title = if ($num) { "Đề số $num" } else { $fileTitle }
    return , @(@{ title = $title; sort = [int]("0$num"); questions = $qs })
  }
  # docx không có ảnh nào (bản chuyển từ ảnh scan) -> bỏ các câu phải xem tranh
  $docHasImg = [bool](@($paras) -match $IMG_RE)
  $r = Split-Exams $paras $fileTitle $docHasImg
  return , @($r)
}

function Read-PdfExams($path, $key, $fname, $fileTitle) {
  if (-not (Test-PdfHasText $path)) { LogH "  PDF ảnh scan, không có chữ: $fname"; return , @() }
  $lines = Read-Pdf $path $key
  if (-not $lines) { LogH "  LỖI đọc PDF: $fname"; return , @() }
  $r = Split-Exams $lines $fileTitle $false
  return , @($r)
}

# Gộp đề đọc từ PDF và từ bản docx của cùng file:
#  - đề có ở cả 2: giữ các câu của PDF (có ảnh), bổ sung các câu (theo số câu gốc) mà PDF không đọc được
#  - đề chỉ có ở 1 bên: lấy nguyên
function Merge-Exams($pdfEx, $docEx) {
  $norm = { param($s) ((NFC $s).ToLower() -replace '\s+', ' ').Trim() }
  $out = New-Object Collections.ArrayList
  $used = @{}
  foreach ($p in @($pdfEx)) {
    $k = & $norm $p.title
    $d = @($docEx) | Where-Object { (& $norm $_.title) -eq $k } | Select-Object -First 1
    if ($d) {
      $used[$k] = $true
      $have = @{}; $haveText = @{}
      foreach ($q in $p.questions) { $have[[int]$q.n] = $true; $haveText[(Text-Key $q.text)] = $true }
      # thiếu theo số câu, và nội dung chưa có trong PDF (phòng khi 1 bên bị đánh số lại)
      $extra = @($d.questions | Where-Object { -not $have.ContainsKey([int]$_.n) -and -not $haveText.ContainsKey((Text-Key $_.text)) })
      if ($extra.Count -gt 0) {
        $all = @(@($p.questions) + $extra | Sort-Object { [int]$_.n } | Select-Object -First $MAX_Q)
        LogH "  $($p.title): PDF $($p.questions.Count) câu + bổ sung $($extra.Count) câu từ docx (câu $((@($extra | % { $_.n }) -join ', ')))"
        $p.questions = $all
      }
    }
    [void]$out.Add($p)
  }
  foreach ($d in @($docEx)) {
    if (-not $used.ContainsKey((& $norm $d.title))) { LogH "  $($d.title): chỉ có trong docx, lấy từ docx"; [void]$out.Add($d) }
  }
  return , @($out)
}

# ---------- quét documents ----------
$groups = New-Object Collections.ArrayList
# thư mục bản cũ (giải nén từ .rar, các PDF gốc đã được chép sang "K2. TÀI LIỆU TNTV THEO CHUYÊN ĐỀ\...\chuan hoa") -> không đọc
# "Chuyên đề 2": bản sao y hệt thư mục "K2. TÀI LIỆU TNTV THEO CHUYÊN ĐỀ\...\chuan hoa" -> không đọc
$EXCLUDE_DIR_RE = '^K2\..*\+.*\.rar$|^Chuyên đề 2$'
$items = @(Get-ChildItem $docs -Directory | Where-Object { (NFC $_.Name) -notmatch $EXCLUDE_DIR_RE } | Sort-Object Name) + @(Get-ChildItem $docs -File | Where-Object { $_.Extension -in '.docx', '.pdf' } | Sort-Object Name)
$gIndex = 0
foreach ($item in $items) {
  $gIndex++
  $gName = Clean-GroupName $item.Name
  $files = if ($item.PSIsContainer) { @(Get-ChildItem $item.FullName -Recurse -File | Where-Object { $_.Extension -in '.docx', '.pdf' } | Sort-Object FullName) } else { @($item) }
  $exams = New-Object Collections.ArrayList
  $fIndex = 0
  foreach ($f in $files) {
    $fIndex++
    $fname = NFC $f.Name
    $fileTitle = Clean-GroupName $f.BaseName
    $date = $f.LastWriteTime.ToString('dd/MM/yyyy')
    try {
      $found = @()
      $twinPdf = Join-Path $f.DirectoryName ($f.BaseName + '.pdf')
      $twinDocx = Join-Path $f.DirectoryName ($f.BaseName + '.docx')
      if ($f.Extension -eq '.docx') {
        # docx là bản chuyển đổi của PDF cùng tên -> đọc cùng lúc với PDF (bên dưới)
        if (Test-Path -LiteralPath $twinPdf) { continue }
        $found = Read-DocxExams $f.FullName "g$gIndex-f$fIndex" $fname $fileTitle
      } elseif (Test-Path -LiteralPath $twinDocx) {
        # cặp PDF + docx cùng nội dung: lấy chuẩn theo PDF, câu nào PDF không đọc được thì lấy từ docx
        # (không bọc @() ở đây: hàm đã trả về nguyên mảng, bọc thêm sẽ thành mảng lồng)
        $pdfFound = Read-PdfExams $f.FullName "g$gIndex-f$fIndex" $fname $fileTitle
        $docFound = Read-DocxExams $twinDocx "g$gIndex-f$fIndex-w" (NFC (Split-Path $twinDocx -Leaf)) $fileTitle
        $found = Merge-Exams $pdfFound $docFound
        $fname = "$fname + docx"
      } else {
        $found = Read-PdfExams $f.FullName "g$gIndex-f$fIndex" $fname $fileTitle
      }
      if (-not $found -or @($found).Count -eq 0) { Log "  BỎ QUA (không tìm thấy câu hỏi): $fname"; continue }
      foreach ($e in $found) {
        $e.date = $date
        $e.file = $fname
        [void]$exams.Add($e)
        Log "  $($e.title): $($e.questions.Count) câu  <- $fname"
      }
    } catch { Log "  LỖI $fname : $($_.Exception.Message)" }
  }
  if ($exams.Count -eq 0) { Log "NHÓM RỖNG (bỏ): $gName"; continue }
  # cùng 1 đề có ở nhiều file (bản đề bài + bản đáp án) -> giữ 1 bản, ưu tiên file đề bài (không có đáp án điền sẵn)
  $uniq = New-Object Collections.ArrayList
  foreach ($grp in ($exams | Group-Object { $_.title })) {
    $best = @($grp.Group | Sort-Object @{ Expression = { [int]($_.file -match '(?i)đáp án') } }, @{ Expression = { $_.questions.Count }; Descending = $true })[0]
    foreach ($e in $grp.Group) { if (-not [object]::ReferenceEquals($e, $best)) { Log "  TRÙNG (bỏ): $($e.title) <- $($e.file), giữ bản $($best.file)" } }
    [void]$uniq.Add($best)
  }
  $exams = $uniq
  $sorted = @($exams | Sort-Object @{ Expression = { $_.sort } }, @{ Expression = { $_.title } })
  $outExams = New-Object Collections.ArrayList
  $k = 0
  foreach ($e in $sorted) {
    $k++
    # nhóm đầu tiên giữ id cũ (de1..de11) để không mất trạng thái đã làm
    $id = if ($gIndex -eq 1 -and $e.title -match '^Đề số (\d+)$') { "de$($Matches[1])" } else { "g$gIndex-$k" }
    [void]$outExams.Add([ordered]@{ id = $id; title = $e.title; date = $e.date; questions = @($e.questions) })
  }
  [void]$groups.Add([ordered]@{ id = "g$gIndex"; name = $gName; exams = @($outExams) })
  Log "NHÓM: $gName - $($outExams.Count) đề"
}

# file xem trước để kiểm tra nhanh nội dung đã đọc
$pv = New-Object Text.StringBuilder
foreach ($g in $groups) {
  [void]$pv.AppendLine("################ $($g.name)")
  foreach ($e in $g.exams) {
    [void]$pv.AppendLine("==== [$($e.id)] $($e.title) ($($e.questions.Count) câu)")
    $n = 0
    foreach ($q in $e.questions) {
      $n++
      [void]$pv.AppendLine("Câu $($q.n) [$($q.type)] $($q.text -replace "`n", ' / ')" + $(if ($q.images.Count) { "  {ảnh x$($q.images.Count)}" } else { '' }))
      foreach ($o in $q.options) { [void]$pv.AppendLine("     $($o.key). $($o.text)" + $(if ($o.images.Count) { ' {ảnh}' } else { '' })) }
      if ($q.type -eq 'match') {
        for ($j = 0; $j -lt $q.left.Count; $j++) {
          $lt = if ($q.left[$j].images.Count) { '{ảnh}' } else { $q.left[$j].text }
          [void]$pv.AppendLine("     $lt   <->   $($q.right[$j].text)")
        }
      }
    }
  }
}
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'preview.txt'), $pv.ToString(), (New-Object Text.UTF8Encoding($false)))

$json = ConvertTo-Json -InputObject @($groups) -Depth 10 -Compress
[IO.File]::WriteAllText((Join-Path $root 'data.js'), "window.EXAM_GROUPS = $json;`n", (New-Object Text.UTF8Encoding($false)))
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'build.log'), ($log -join "`n"), (New-Object Text.UTF8Encoding($false)))
Write-Output 'BUILD_DONE'
