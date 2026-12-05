# Doc 11 de .docx -> data.js + img/. Chay: powershell -NoProfile -ExecutionPolicy Bypass -File build-data.ps1
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = Split-Path $PSScriptRoot -Parent
$src = (Get-ChildItem 'D:\tools\hoandv\trangnguyen\documents' -Directory -Filter '11*' | Select-Object -First 1).FullName
$imgRoot = Join-Path $root 'img'
New-Item -ItemType Directory -Force $imgRoot | Out-Null

$ns = New-Object Xml.XmlNamespaceManager (New-Object Xml.NameTable)
$ns.AddNamespace('w', 'http://schemas.openxmlformats.org/wordprocessingml/2006/main')
$ns.AddNamespace('a', 'http://schemas.openxmlformats.org/drawingml/2006/main')
$ns.AddNamespace('r', 'http://schemas.openxmlformats.org/officeDocument/2006/relationships')
$ns.AddNamespace('rel', 'http://schemas.openxmlformats.org/package/2006/relationships')
$rNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'

function Read-Entry($zip, $name) {
  $e = $zip.GetEntry($name); if (-not $e) { return $null }
  $s = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); $t = $s.ReadToEnd(); $s.Close(); $t
}

$files = Get-ChildItem $src -Recurse -Filter *.docx | Where-Object { $_.Name -match '(\d+)' } |
  Sort-Object { [int]([regex]::Match($_.Name, '\d+').Value) }

$exams = @()
foreach ($f in $files) {
  $num = [int]([regex]::Match($f.Name, '\d+').Value)
  $zip = [IO.Compression.ZipFile]::OpenRead($f.FullName)
  $doc = New-Object Xml.XmlDocument; $doc.LoadXml((Read-Entry $zip 'word/document.xml'))
  $rels = New-Object Xml.XmlDocument; $rels.LoadXml((Read-Entry $zip 'word/_rels/document.xml.rels'))
  $map = @{}
  foreach ($r in $rels.SelectNodes('//rel:Relationship', $ns)) { $map[$r.GetAttribute('Id')] = $r.GetAttribute('Target') }
  $outDir = Join-Path $imgRoot "de$num"
  New-Item -ItemType Directory -Force $outDir | Out-Null
  $saved = @{}
  function Save-Img($rid) {
    if ($saved.ContainsKey($rid)) { return $saved[$rid] }
    $t = $map[$rid]; if (-not $t) { return $null }
    $e = $zip.GetEntry('word/' + $t.TrimStart('/').Replace('word/', ''))
    if (-not $e) { return $null }
    $name = [IO.Path]::GetFileName($t)
    $dst = Join-Path $outDir $name
    $in = $e.Open(); $fs = [IO.File]::Create($dst); $in.CopyTo($fs); $fs.Close(); $in.Close()
    $saved[$rid] = "img/de$num/$name"; $saved[$rid]
  }

  $questions = New-Object Collections.ArrayList
  $q = $null; $opt = $null
  foreach ($p in $doc.SelectNodes('//w:body//w:p', $ns)) {
    $sb = New-Object Text.StringBuilder; $imgs = @()
    foreach ($n in $p.SelectNodes('.//w:t | .//w:br | .//w:tab | .//a:blip', $ns)) {
      switch ($n.LocalName) {
        't' { [void]$sb.Append($n.InnerText) }
        'br' { [void]$sb.Append("`n") }
        'tab' { [void]$sb.Append(' ') }
        'blip' { $im = Save-Img $n.GetAttribute('embed', $rNs); if ($im) { $imgs += $im } }
      }
    }
    $text = $sb.ToString().Trim()
    if ($text -match '^(ĐÁP ÁN|Đáp án)\s*:?$') { break }
    if ($text -match '^Câu (\d+)$') {
      # Gặp lại "Câu 1" nghĩa là đã sang phần đáp án: dừng.
      if ([int]$Matches[1] -eq 1 -and $questions.Count -gt 0) { break }
      $q = [ordered]@{ n = [int]$Matches[1]; text = ''; images = @(); type = 'input'; options = (New-Object Collections.ArrayList) }
      [void]$questions.Add($q); $opt = $null; continue
    }
    if (-not $q) { continue }
    if ($text -eq 'Chọn một đáp án đúng') { $q.type = 'mc'; continue }
    if ($text -eq 'Nhập đáp án') { $q.type = 'input'; continue }
    if ($q.type -eq 'mc' -and $text -cmatch '^[A-D]$') {
      $opt = [ordered]@{ key = $text; text = ''; images = @($imgs) }
      [void]$q.options.Add($opt); continue
    }
    if ($opt) {
      if ($text) { $opt.text = (($opt.text + "`n" + $text).Trim()) }
      if ($imgs) { $opt.images = @($opt.images) + $imgs }
    } else {
      if ($text) { $q.text = (($q.text + "`n" + $text).Trim()) }
      if ($imgs) { $q.images = @($q.images) + $imgs }
    }
  }
  $zip.Dispose()
  foreach ($x in $questions) { if ($x.type -eq 'mc' -and $x.options.Count -eq 0) { $x.type = 'input' } }
  # Mỗi đề chỉ có 30 câu; phần từ câu 31 trở đi trong file Word là đáp án, không hiển thị.
  $questions = @($questions | Select-Object -First 30)
  $exams += [ordered]@{ id = "de$num"; title = "Đề số $num"; questions = @($questions) }
  "$($f.Name): $($questions.Count) cau, $($saved.Count) anh"
}
$json = ConvertTo-Json -InputObject @($exams) -Depth 8
[IO.File]::WriteAllText((Join-Path $root 'data.js'), "window.EXAMS = $json;`n", (New-Object Text.UTF8Encoding($false)))
