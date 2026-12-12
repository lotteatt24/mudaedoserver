@echo off
chcp 65001 >nul
set "SELF=%~f0"
set "ARQ=%~1"
for %%P in (1 2 3) do (
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$c = Get-Content -LiteralPath $env:SELF -Raw -Encoding UTF8; $t = '#PS' + '%%P'; $a = $c.IndexOf($t + 'START#'); $b = $c.IndexOf($t + 'END#'); Invoke-Expression $c.Substring($a + 10, $b - $a - 10)"
  if errorlevel 1 goto fim
)
:fim
echo.
pause
exit /b
#PS1START#
$PART = 1
$TITLE = 'Fotos do Mudae (parte 1)'
$SUB = 'busca no AniList, pelo nome e pelo elenco da serie'
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Drawing
$Host.UI.RawUI.WindowTitle = $TITLE

function Say($t, $c = 'Gray') { Write-Host $t -ForegroundColor $c }
Say ''
Say ('  ' + $TITLE + ': ' + $SUB) 'Magenta'
Say ''

# acha o backup do app
$dl = Join-Path $env:USERPROFILE 'Downloads'
$here = Split-Path -Parent $env:SELF
$src = $null
if ($env:ARQ -and (Test-Path -LiteralPath $env:ARQ)) { $src = Get-Item -LiteralPath $env:ARQ }
if (-not $src) {
  $src = @(Get-ChildItem -LiteralPath $dl, $here -Filter 'mudae-colecao*.json' -ErrorAction SilentlyContinue) | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
if (-not $src) {
  Say 'Nao achei o arquivo do backup (mudae-colecao.json).' 'Red'
  Say 'No app, aperte "Baixar backup" e deixe o arquivo na pasta Downloads. Depois abra este programa de novo.'
  exit 1
}
Say ("Lendo o backup: " + $src.FullName)
$data = Get-Content -LiteralPath $src.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
$all = @(if ($data.items) { $data.items } else { $data })
$todo = @($all | Where-Object { $_.n -and -not $_.pic })
Say ("{0} personagens no total, {1} sem foto." -f $all.Count, $todo.Count) 'White'
if ($todo.Count -eq 0) { Say 'Todos ja tem foto.' 'Green'; exit 0 }

$outDir = Split-Path -Parent $src.FullName
$outFile = Join-Path $outDir 'mudae-fotos.json'
$cf1 = Join-Path $outDir 'mudae-fotos-andamento.json'
$cf2 = Join-Path $outDir 'mudae-fotos-andamento-2.json'
$cf3 = Join-Path $outDir 'mudae-fotos-andamento-3.json'
$thumbDir = Join-Path $outDir 'mudae-fotos-andamento'
if (-not (Test-Path -LiteralPath $thumbDir)) { [void](New-Item -ItemType Directory -Path $thumbDir) }
$md5 = [Security.Cryptography.MD5]::Create()
function FileOf($key) { return (($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString('x2') }) -join '') + '.jpg' }
$UAS = 'mudae-colecao-fotos/2.0 (script pessoal de colecao)'

function Norm($s) {
  if (-not $s) { return '' }
  $t = ([string]$s).Normalize([Text.NormalizationForm]::FormD)
  $sb = New-Object Text.StringBuilder
  foreach ($ch in $t.ToCharArray()) { if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne 'NonSpacingMark') { [void]$sb.Append($ch) } }
  $t = $sb.ToString().ToLowerInvariant() -replace '\([^)]*\)', ' ' -replace '[^a-z0-9]+', ' '
  return $t.Trim()
}
function Squash($s) { return (Norm $s) -replace ' ', '' }
function KeyOf($it) { return (Norm $it.n) + '|' + (Norm $it.s) }
function Rev($s) { $p = @((Norm $s) -split ' '); [array]::Reverse($p); return ($p -join '') }
function NameHit($it, $names) {
  $n = Squash $it.n; $rv = Rev $it.n
  foreach ($x in @($names)) { $k = Squash $x; if ($k -and ($k -eq $n -or $k -eq $rv)) { return $true } }
  return $false
}
function SeriesHit($it, $titles) {
  $s = Squash $it.s; if (-not $s) { return $false }
  foreach ($t in @($titles)) { $k = Squash $t; if ($k -and ($k.Contains($s) -or $s.Contains($k) -or ($k.Length -gt 5 -and $s.Length -gt 5 -and $k.Substring(0, 6) -eq $s.Substring(0, 6)))) { return $true } }
  return $false
}

# andamento: cada parte tem o seu arquivo, assim elas podem rodar juntas sem brigar
function LoadCache($file) {
  $h = @{}
  if (Test-Path -LiteralPath $file) {
    for ($t = 0; $t -lt 3; $t++) {
      try { (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value }; break }
      catch { Start-Sleep -Milliseconds 700 }
    }
  }
  return $h
}
function WriteSafe($file, $text) {
  $tmp = $file + '.tmp' + $PID
  [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding($false)))
  for ($t = 0; $t -lt 10; $t++) {
    try { Move-Item -LiteralPath $tmp -Destination $file -Force; return } catch { Start-Sleep -Milliseconds 500 }
  }
  Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
}
function SaveMine { WriteSafe $MYFILE ($mine | ConvertTo-Json -Depth 3 -Compress) }
function Has($c, $key) { return $c.ContainsKey($key) }
function GotPic($d) { return ($d -and $d.f -and (Test-Path -LiteralPath (Join-Path $thumbDir $d.f))) }

# junta o que as 3 partes acharam num arquivo so (mudae-fotos.json)
function SaveAll {
  SaveMine
  $c = @((LoadCache $cf1), (LoadCache $cf2), (LoadCache $cf3))
  $c[$PART - 1] = $mine
  $sb = New-Object Text.StringBuilder
  [void]$sb.Append('{"app":"mudae-colecao","v":1,"fotos":true,"items":[')
  $count = 0
  foreach ($it in $all) {
    $key = KeyOf $it; $d = $null
    foreach ($h in $c) { if ($h.ContainsKey($key) -and (GotPic $h[$key])) { $d = $h[$key]; break } }
    if (-not $d) { continue }
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $thumbDir $d.f)))
    if ($count) { [void]$sb.Append(',') }
    [void]$sb.Append('{"n":').Append((ConvertTo-Json ([string]$it.n) -Compress)).Append(',"s":').Append((ConvertTo-Json ([string]$it.s) -Compress))
    [void]$sb.Append(',"pic":"d:data:image/jpeg;base64,').Append($b64).Append('","pu":').Append([int]$d.pu).Append('}')
    $count++
  }
  [void]$sb.Append(']}')
  WriteSafe $outFile $sb.ToString()
  return $count
}

function Thumb($url) {
  $wc = New-Object Net.WebClient
  $wc.Headers.Add('User-Agent', $UAS)
  $bytes = $wc.DownloadData($url)
  if ($bytes.Length -gt 5MB) { throw 'grande demais' }
  $ms = New-Object IO.MemoryStream(, $bytes)
  $img = [Drawing.Image]::FromStream($ms)
  $sc = [Math]::Min(1.0, [Math]::Min(200.0 / $img.Width, 300.0 / $img.Height))
  $w = [Math]::Max(1, [int]($img.Width * $sc)); $h = [Math]::Max(1, [int]($img.Height * $sc))
  $bmp = New-Object Drawing.Bitmap($w, $h)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = 'HighQualityBicubic'; $g.Clear([Drawing.Color]::White); $g.DrawImage($img, 0, 0, $w, $h)
  $enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
  $ep = New-Object Drawing.Imaging.EncoderParameters(1)
  $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter([Drawing.Imaging.Encoder]::Quality, [long]80)
  $out = New-Object IO.MemoryStream
  $bmp.Save($out, $enc, $ep)
  $g.Dispose(); $bmp.Dispose(); $img.Dispose(); $ms.Dispose()
  return $out.ToArray()
}
# guarda a foto achada; devolve $true se deu certo
function Keep($key, $p, $extra) {
  try {
    $f = FileOf $key
    [IO.File]::WriteAllBytes((Join-Path $thumbDir $f), (Thumb $p.url))
    $rec = @{ f = $f; pu = [int]$p.pu }; foreach ($k in $extra.Keys) { $rec[$k] = $extra[$k] }
    $mine[$key] = $rec; return $true
  } catch { return $false }
}
# a parte anterior acabou? (marcou fim, ou o arquivo dela parou de mudar faz 10 minutos)
function UpDone($file, $c, $checkAll) {
  if ($checkAll) { foreach ($it in $todo) { if (-not $c.ContainsKey((KeyOf $it))) { return $false } } }
  if ($c.ContainsKey('__fim')) { return $true }
  try { return ((Get-Date) - (Get-Item -LiteralPath $file).LastWriteTime).TotalMinutes -gt 10 } catch { return $false }
}

# ---------- parte 1: AniList ----------
$IMG = '^https://s4\.anilist\.co/file/anilistcdn/character/(large|medium)/[A-Za-z0-9._-]+$'
$MYFILE = $cf1
$mine = LoadCache $cf1
$mine.Remove('__fim')
if ($mine.Count) { Say ("Continuando: {0} ja vistos antes." -f $mine.Count) }

# ritmo: o AniList hoje aceita uns 30 pedidos por minuto. Comeca devagar, e se ele pedir pausa, vai mais devagar ainda.
$RATE = @{ gap = 2.8; ok = 0 }
function Ani($vars, $defs, $body) {
  $query = 'query(' + ($defs -join ',') + '){' + ($body -join ' ') + '}'
  $payload = @{ query = $query; variables = $vars } | ConvertTo-Json -Depth 4 -Compress
  while ($true) {
    $t0 = Get-Date
    try {
      $resp = Invoke-WebRequest -UseBasicParsing -Uri 'https://graphql.anilist.co' -Method Post -ContentType 'application/json' -Headers @{ Accept = 'application/json' } -UserAgent $UAS -Body ([Text.Encoding]::UTF8.GetBytes($payload)) -TimeoutSec 60
      $rem = -1; try { $rem = [int](@($resp.Headers['X-RateLimit-Remaining'])[0]) } catch {}
      $RATE.ok = $RATE.ok + 1
      if ($RATE.ok -ge 40 -and $RATE.gap -gt 2.4) { $RATE.gap = [Math]::Round($RATE.gap - 0.2, 1); $RATE.ok = 0 }
      $wait = $RATE.gap; if ($rem -ge 0 -and $rem -le 3) { $wait = [Math]::Max($wait, 20) }
      $left = $wait - ((Get-Date) - $t0).TotalSeconds; if ($left -gt 0) { Start-Sleep -Milliseconds ([int]($left * 1000)) }
      return @{ ok = $true; r = ($resp.Content | ConvertFrom-Json) }
    } catch {
      $code = 0; $ra = 0; $msg = ''
      try { $code = [int]$_.Exception.Response.StatusCode } catch {}
      try { $ra = [int](@($_.Exception.Response.Headers['Retry-After'])[0]) } catch {}
      if (-not $ra) { try { $ra = [int]$_.Exception.Response.Headers.RetryAfter.Delta.TotalSeconds } catch {} }
      try { $msg = [string]$_.ErrorDetails.Message } catch {}
      if (-not $msg) { try { $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream()); $msg = $sr.ReadToEnd() } catch {} }
      if ($code -eq 429) {
        $RATE.ok = 0; $RATE.gap = [Math]::Min(6, $RATE.gap + 0.8)
        if ($ra -lt 5 -or $ra -gt 300) { $ra = 62 }
        Say ("  O AniList pediu uma pausa de {0} segundos. Depois disso vou mais devagar." -f $ra) 'Yellow'
        Start-Sleep -Seconds ($ra + 2); continue
      }
      if ($code -ge 500 -or $code -eq 0) { Say '  Sem resposta do AniList, tentando de novo em 20 segundos...' 'Yellow'; Start-Sleep -Seconds 20; continue }
      $r = $null; try { $r = $msg | ConvertFrom-Json } catch {}
      Start-Sleep -Milliseconds ([int]($RATE.gap * 1000))
      return @{ ok = $false; code = $code; msg = $msg; r = $r }
    }
  }
}

function Pick($it, $chars) {
  $good = @()
  foreach ($c in @($chars)) {
    if (-not $c -or -not $c.image -or -not $c.image.large) { continue }
    $url = [string]$c.image.large
    if ($url -notmatch $IMG -or $url -match 'default\.(jpg|png)$') { continue }
    if (NameHit $it (@($c.name.full) + @($c.name.alternative))) { $good += $c }
  }
  if ($good.Count -eq 0) { return $null }
  if ($it.s) {
    foreach ($c in $good) { if (SeriesHit $it (@($c.media.nodes | ForEach-Object { $_.title.romaji; $_.title.english }))) { return @{ url = [string]$c.image.large; pu = 0 } } }
    if ($good.Count -eq 1) { return @{ url = [string]$good[0].image.large; pu = 1 } }
    return $null
  }
  return @{ url = [string]$good[0].image.large; pu = [int]($good.Count -gt 1) }
}

# etapa A: busca pelo nome, varios personagens por pedido
$Q = 'Page(perPage:5){characters(search:$S){name{full alternative} image{large} media(perPage:3,sort:POPULARITY_DESC){nodes{title{romaji english}}}}}'
$queue = @($todo | Where-Object { -not $mine.ContainsKey((KeyOf $_)) })
Say ("Etapa 1 de 2: faltam {0} pra buscar pelo nome. Pode fechar e abrir de novo que ele continua." -f $queue.Count)
$found = 0; $seen = 0; $bs = 15; $n = 0
for ($at = 0; $at -lt $queue.Count; ) {
  $group = @($queue[$at..([Math]::Min($at + $bs - 1, $queue.Count - 1))])
  $vars = [ordered]@{}; $defs = @(); $body = @()
  for ($j = 0; $j -lt $group.Count; $j++) {
    $nm = Norm $group[$j].n; if ($nm.Length -gt 80) { $nm = $nm.Substring(0, 80) }
    if (-not $nm) { $nm = [string]$group[$j].n }
    $vars["s$j"] = $nm; $defs += ('$s' + $j + ':String'); $body += ('c' + $j + ':' + $Q.Replace('$S', '$s' + $j))
  }
  $a = Ani $vars $defs $body
  if (-not $a.ok -and -not ($a.r -and $a.r.data)) {
    if ($group.Count -gt 1) { $bs = [Math]::Max(1, [int][Math]::Floor($group.Count / 2)); Say ("  Pedido grande demais pro AniList, diminuindo pra {0} por vez." -f $bs) 'DarkGray'; continue }
    $mine[(KeyOf $group[0])] = @{ f = ''; pu = 0 }; $at++; $seen++; continue
  }
  $r = $a.r
  for ($j = 0; $j -lt $group.Count; $j++) {
    $it = $group[$j]; $key = KeyOf $it
    $chars = $null; if ($r -and $r.data) { $chars = $r.data.("c$j").characters }
    $p = Pick $it $chars
    if ($p -and (Keep $key $p @{})) { $found++ } else { $mine[$key] = @{ f = ''; pu = 0 } }
  }
  $at += $group.Count; $seen += $group.Count; $n++
  Write-Progress -Activity 'AniList, etapa 1: pelo nome' -Status ("{0} de {1} vistos, {2} fotos achadas" -f $at, $queue.Count, $found) -PercentComplete ([int](100 * $at / $queue.Count))
  if ($n % 4 -eq 0) { Say ("  {0} de {1} vistos, {2} fotos achadas" -f $at, $queue.Count, $found); SaveMine }
}
Write-Progress -Activity 'AniList, etapa 1: pelo nome' -Completed
SaveMine
Say ("Etapa 1 pronta: {0} fotos novas." -f $found) 'Green'

# etapa B: pros que faltaram, busca a SERIE no AniList e procura o personagem no elenco dela
function PickCast($it, $m) {
  if (-not $m) { return $null }
  if (-not (SeriesHit $it (@($m.title.romaji, $m.title.english) + @($m.synonyms)))) { return $null }
  $toks = @((Norm $it.n) -split ' ' | Where-Object { $_ })
  $exact = $null; $loose = @()
  foreach ($e in @($m.characters.nodes)) {
    if (-not $e -or -not $e.image -or -not $e.image.large) { continue }
    $url = [string]$e.image.large
    if ($url -notmatch $IMG -or $url -match 'default\.(jpg|png)$') { continue }
    if (NameHit $it (@($e.name.full) + @($e.name.alternative))) { $exact = $url; break }
    $ft = @((Norm $e.name.full) -split ' ' | Where-Object { $_ })
    if ($toks.Count -ge 1 -and $ft.Count -ge 1) {
      $allIn = $true; foreach ($t in $toks) { if ($ft -notcontains $t) { $allIn = $false; break } }
      if ($allIn -and ($toks[0].Length -ge 3)) { $loose += $url }
    }
  }
  if ($exact) { return @{ url = $exact; pu = 0 } }
  if (@($loose | Select-Object -Unique).Count -eq 1) { return @{ url = $loose[0]; pu = 1 } }
  return $null
}
$QM = 'Media(search:$S,sort:SEARCH_MATCH){title{romaji english} synonyms characters(perPage:50,sort:[ROLE,RELEVANCE,ID]){nodes{name{full alternative} image{large}}}}'
$miss = @($todo | Where-Object { $it = $_; $d = $mine[(KeyOf $it)]; $it.s -and $d -and -not (GotPic $d) -and -not $d.b })
$bySeries = [ordered]@{}
foreach ($it in $miss) { $s = Norm $it.s; if (-not $bySeries.Contains($s)) { $bySeries[$s] = @() }; $bySeries[$s] += $it }
$sl = @($bySeries.Keys)
Say ("Etapa 2 de 2: {0} sem foto, em {1} series. Agora procuro pelo elenco de cada serie." -f $miss.Count, $sl.Count)
$found2 = 0; $bs = 4; $n = 0
for ($at = 0; $at -lt $sl.Count; ) {
  $grp = @($sl[$at..([Math]::Min($at + $bs - 1, $sl.Count - 1))])
  $vars = [ordered]@{}; $defs = @(); $body = @()
  for ($j = 0; $j -lt $grp.Count; $j++) {
    $q = [string]$bySeries[$grp[$j]][0].s; if ($q.Length -gt 90) { $q = $q.Substring(0, 90) }
    $vars["m$j"] = $q; $defs += ('$m' + $j + ':String'); $body += ('k' + $j + ':' + $QM.Replace('$S', '$m' + $j))
  }
  $a = Ani $vars $defs $body
  if (-not $a.ok -and -not ($a.r -and $a.r.data) -and $grp.Count -gt 1) { $bs = [Math]::Max(1, [int][Math]::Floor($grp.Count / 2)); continue }
  for ($j = 0; $j -lt $grp.Count; $j++) {
    $m = $null; if ($a.r -and $a.r.data) { $m = $a.r.data.("k$j") }
    foreach ($it in $bySeries[$grp[$j]]) {
      $key = KeyOf $it; $p = PickCast $it $m
      if ($p -and (Keep $key $p @{ b = 1 })) { $found2++ } else { $mine[$key] = @{ f = ''; pu = 0; b = 1 } }
    }
  }
  $at += $grp.Count; $n++
  Write-Progress -Activity 'AniList, etapa 2: pelo elenco da serie' -Status ("{0} de {1} series, {2} fotos novas" -f $at, $sl.Count, $found2) -PercentComplete ([int](100 * $at / [Math]::Max(1, $sl.Count)))
  if ($n % 8 -eq 0) { Say ("  {0} de {1} series, {2} fotos novas" -f $at, $sl.Count, $found2); SaveMine }
}
Write-Progress -Activity 'AniList, etapa 2: pelo elenco da serie' -Completed
$mine['__fim'] = 1
$total = SaveAll
Say ''
Say ("Pronto! {0} personagens com foto no arquivo ({1} pelo nome e {2} pelo elenco nesta rodada)." -f $total, $found, $found2) 'Green'
Say ("Arquivo: " + $outFile) 'White'
Say 'Agora a parte 2 (MyAnimeList e VNDB)...' 'White'
#PS1END#
#PS2START#
$PART = 2
$TITLE = 'Fotos do Mudae (parte 2)'
$SUB = 'tenta MyAnimeList e VNDB pros que a parte 1 nao achou'
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Drawing
$Host.UI.RawUI.WindowTitle = $TITLE

function Say($t, $c = 'Gray') { Write-Host $t -ForegroundColor $c }
Say ''
Say ('  ' + $TITLE + ': ' + $SUB) 'Magenta'
Say ''

# acha o backup do app
$dl = Join-Path $env:USERPROFILE 'Downloads'
$here = Split-Path -Parent $env:SELF
$src = $null
if ($env:ARQ -and (Test-Path -LiteralPath $env:ARQ)) { $src = Get-Item -LiteralPath $env:ARQ }
if (-not $src) {
  $src = @(Get-ChildItem -LiteralPath $dl, $here -Filter 'mudae-colecao*.json' -ErrorAction SilentlyContinue) | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
if (-not $src) {
  Say 'Nao achei o arquivo do backup (mudae-colecao.json).' 'Red'
  Say 'No app, aperte "Baixar backup" e deixe o arquivo na pasta Downloads. Depois abra este programa de novo.'
  exit 1
}
Say ("Lendo o backup: " + $src.FullName)
$data = Get-Content -LiteralPath $src.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
$all = @(if ($data.items) { $data.items } else { $data })
$todo = @($all | Where-Object { $_.n -and -not $_.pic })
Say ("{0} personagens no total, {1} sem foto." -f $all.Count, $todo.Count) 'White'
if ($todo.Count -eq 0) { Say 'Todos ja tem foto.' 'Green'; exit 0 }

$outDir = Split-Path -Parent $src.FullName
$outFile = Join-Path $outDir 'mudae-fotos.json'
$cf1 = Join-Path $outDir 'mudae-fotos-andamento.json'
$cf2 = Join-Path $outDir 'mudae-fotos-andamento-2.json'
$cf3 = Join-Path $outDir 'mudae-fotos-andamento-3.json'
$thumbDir = Join-Path $outDir 'mudae-fotos-andamento'
if (-not (Test-Path -LiteralPath $thumbDir)) { [void](New-Item -ItemType Directory -Path $thumbDir) }
$md5 = [Security.Cryptography.MD5]::Create()
function FileOf($key) { return (($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString('x2') }) -join '') + '.jpg' }
$UAS = 'mudae-colecao-fotos/2.0 (script pessoal de colecao)'

function Norm($s) {
  if (-not $s) { return '' }
  $t = ([string]$s).Normalize([Text.NormalizationForm]::FormD)
  $sb = New-Object Text.StringBuilder
  foreach ($ch in $t.ToCharArray()) { if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne 'NonSpacingMark') { [void]$sb.Append($ch) } }
  $t = $sb.ToString().ToLowerInvariant() -replace '\([^)]*\)', ' ' -replace '[^a-z0-9]+', ' '
  return $t.Trim()
}
function Squash($s) { return (Norm $s) -replace ' ', '' }
function KeyOf($it) { return (Norm $it.n) + '|' + (Norm $it.s) }
function Rev($s) { $p = @((Norm $s) -split ' '); [array]::Reverse($p); return ($p -join '') }
function NameHit($it, $names) {
  $n = Squash $it.n; $rv = Rev $it.n
  foreach ($x in @($names)) { $k = Squash $x; if ($k -and ($k -eq $n -or $k -eq $rv)) { return $true } }
  return $false
}
function SeriesHit($it, $titles) {
  $s = Squash $it.s; if (-not $s) { return $false }
  foreach ($t in @($titles)) { $k = Squash $t; if ($k -and ($k.Contains($s) -or $s.Contains($k) -or ($k.Length -gt 5 -and $s.Length -gt 5 -and $k.Substring(0, 6) -eq $s.Substring(0, 6)))) { return $true } }
  return $false
}

# andamento: cada parte tem o seu arquivo, assim elas podem rodar juntas sem brigar
function LoadCache($file) {
  $h = @{}
  if (Test-Path -LiteralPath $file) {
    for ($t = 0; $t -lt 3; $t++) {
      try { (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value }; break }
      catch { Start-Sleep -Milliseconds 700 }
    }
  }
  return $h
}
function WriteSafe($file, $text) {
  $tmp = $file + '.tmp' + $PID
  [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding($false)))
  for ($t = 0; $t -lt 10; $t++) {
    try { Move-Item -LiteralPath $tmp -Destination $file -Force; return } catch { Start-Sleep -Milliseconds 500 }
  }
  Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
}
function SaveMine { WriteSafe $MYFILE ($mine | ConvertTo-Json -Depth 3 -Compress) }
function Has($c, $key) { return $c.ContainsKey($key) }
function GotPic($d) { return ($d -and $d.f -and (Test-Path -LiteralPath (Join-Path $thumbDir $d.f))) }

# junta o que as 3 partes acharam num arquivo so (mudae-fotos.json)
function SaveAll {
  SaveMine
  $c = @((LoadCache $cf1), (LoadCache $cf2), (LoadCache $cf3))
  $c[$PART - 1] = $mine
  $sb = New-Object Text.StringBuilder
  [void]$sb.Append('{"app":"mudae-colecao","v":1,"fotos":true,"items":[')
  $count = 0
  foreach ($it in $all) {
    $key = KeyOf $it; $d = $null
    foreach ($h in $c) { if ($h.ContainsKey($key) -and (GotPic $h[$key])) { $d = $h[$key]; break } }
    if (-not $d) { continue }
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $thumbDir $d.f)))
    if ($count) { [void]$sb.Append(',') }
    [void]$sb.Append('{"n":').Append((ConvertTo-Json ([string]$it.n) -Compress)).Append(',"s":').Append((ConvertTo-Json ([string]$it.s) -Compress))
    [void]$sb.Append(',"pic":"d:data:image/jpeg;base64,').Append($b64).Append('","pu":').Append([int]$d.pu).Append('}')
    $count++
  }
  [void]$sb.Append(']}')
  WriteSafe $outFile $sb.ToString()
  return $count
}

function Thumb($url) {
  $wc = New-Object Net.WebClient
  $wc.Headers.Add('User-Agent', $UAS)
  $bytes = $wc.DownloadData($url)
  if ($bytes.Length -gt 5MB) { throw 'grande demais' }
  $ms = New-Object IO.MemoryStream(, $bytes)
  $img = [Drawing.Image]::FromStream($ms)
  $sc = [Math]::Min(1.0, [Math]::Min(200.0 / $img.Width, 300.0 / $img.Height))
  $w = [Math]::Max(1, [int]($img.Width * $sc)); $h = [Math]::Max(1, [int]($img.Height * $sc))
  $bmp = New-Object Drawing.Bitmap($w, $h)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = 'HighQualityBicubic'; $g.Clear([Drawing.Color]::White); $g.DrawImage($img, 0, 0, $w, $h)
  $enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
  $ep = New-Object Drawing.Imaging.EncoderParameters(1)
  $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter([Drawing.Imaging.Encoder]::Quality, [long]80)
  $out = New-Object IO.MemoryStream
  $bmp.Save($out, $enc, $ep)
  $g.Dispose(); $bmp.Dispose(); $img.Dispose(); $ms.Dispose()
  return $out.ToArray()
}
# guarda a foto achada; devolve $true se deu certo
function Keep($key, $p, $extra) {
  try {
    $f = FileOf $key
    [IO.File]::WriteAllBytes((Join-Path $thumbDir $f), (Thumb $p.url))
    $rec = @{ f = $f; pu = [int]$p.pu }; foreach ($k in $extra.Keys) { $rec[$k] = $extra[$k] }
    $mine[$key] = $rec; return $true
  } catch { return $false }
}
# a parte anterior acabou? (marcou fim, ou o arquivo dela parou de mudar faz 10 minutos)
function UpDone($file, $c, $checkAll) {
  if ($checkAll) { foreach ($it in $todo) { if (-not $c.ContainsKey((KeyOf $it))) { return $false } } }
  if ($c.ContainsKey('__fim')) { return $true }
  try { return ((Get-Date) - (Get-Item -LiteralPath $file).LastWriteTime).TotalMinutes -gt 10 } catch { return $false }
}

# ---------- parte 2: MyAnimeList e VNDB ----------
$MYFILE = $cf2
$mine = LoadCache $cf2
$mine.Remove('__fim')
# quem a versao antiga da parte 2 ja tinha visto (marcado dentro do arquivo da parte 1) conta como visto
foreach ($kv in @((LoadCache $cf1).GetEnumerator())) { if ($kv.Value.x -and -not $mine.ContainsKey($kv.Key)) { $mine[$kv.Key] = @{ f = ''; pu = 0; old = 1 } } }
if ($mine.Count) { Say ("Continuando: {0} ja vistos antes." -f $mine.Count) }
$MAL = '^https://cdn\.myanimelist\.net/(r/\d+x\d+/)?images/characters/\d+/\d+\.(jpg|jpeg|webp|png)(\?[A-Za-z0-9=&._-]*)?$'
$VN = '^https://t\.vndb\.org/ch/\d+/\d+\.(jpg|jpeg|png|webp)$'
$UA = @{ Accept = 'application/json' }

function GetJson($uri, $method = 'Get', $body = $null) {
  for ($try = 0; $try -lt 4; $try++) {
    try {
      if ($body) { return Invoke-RestMethod -Uri $uri -Method $method -Headers $UA -UserAgent $UAS -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 60 }
      return Invoke-RestMethod -Uri $uri -Method $method -Headers $UA -UserAgent $UAS -TimeoutSec 60
    } catch {
      $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch {}
      if ($code -eq 404 -or $code -eq 400) { return $null }
      if ($code -eq 429) { Say '  O site pediu uma pausa. Esperando 1 minuto...' 'Yellow'; Start-Sleep -Seconds 65 }
      else { Start-Sleep -Seconds 15 }
    }
  }
  return $null
}

# MyAnimeList, pela API publica Jikan (60 por minuto)
function TryMal($it) {
  $q = (Norm $it.n); if ($q.Length -lt 3) { return $null }
  $r = GetJson ('https://api.jikan.moe/v4/characters?limit=10&q=' + [Uri]::EscapeDataString($q)); Start-Sleep -Milliseconds 1300
  if (-not $r -or -not $r.data) { return $null }
  $c = @($r.data | Where-Object { (NameHit $it (@($_.name) + @($_.nicknames))) -and $_.images.jpg.image_url -and ([string]$_.images.jpg.image_url -match $MAL) } | Sort-Object { -[int]$_.favorites })
  if ($c.Count -eq 0) { return $null }
  if ($it.s) {
    foreach ($x in ($c | Select-Object -First 3)) {
      $f = GetJson ('https://api.jikan.moe/v4/characters/' + [int]$x.mal_id + '/full'); Start-Sleep -Milliseconds 1300
      if (-not $f -or -not $f.data) { continue }
      $titles = @($f.data.anime | ForEach-Object { $_.anime.title }) + @($f.data.manga | ForEach-Object { $_.manga.title })
      if (SeriesHit $it $titles) { return @{ url = [string]$x.images.jpg.image_url; pu = 0 } }
    }
    if ($c.Count -eq 1) { return @{ url = [string]$c[0].images.jpg.image_url; pu = 1 } }
    return $null
  }
  return @{ url = [string]$c[0].images.jpg.image_url; pu = [int]($c.Count -gt 1) }
}

# VNDB, banco publico de visual novels (200 por 5 minutos)
function TryVndb($it) {
  $q = (Norm $it.n); if ($q.Length -lt 3) { return $null }
  $body = @{ filters = @('search', '=', $q); fields = 'name,original,aliases,image.url,image.sexual,vns.title,vns.alttitle'; results = 10 } | ConvertTo-Json -Compress
  $r = GetJson 'https://api.vndb.org/kana/character' 'Post' $body; Start-Sleep -Milliseconds 1700
  if (-not $r -or -not $r.results) { return $null }
  $c = @($r.results | Where-Object { $_.image -and $_.image.url -and ([string]$_.image.url -match $VN) -and ([double]$_.image.sexual -lt 1.5) -and (NameHit $it (@($_.name) + @($_.original) + @($_.aliases))) })
  if ($c.Count -eq 0) { return $null }
  if ($it.s) {
    foreach ($x in $c) { if (SeriesHit $it (@($x.vns | ForEach-Object { $_.title; $_.alttitle }))) { return @{ url = [string]$x.image.url; pu = 0 } } }
    if ($c.Count -eq 1) { return @{ url = [string]$c[0].image.url; pu = 1 } }
    return $null
  }
  return @{ url = [string]$c[0].image.url; pu = [int]($c.Count -gt 1) }
}


Say 'Agora quem a parte 1 nao achou.'
$found = 0; $i = 0
while ($true) {
  $c1 = LoadCache $cf1
  $queue = @($todo | Where-Object { $k = KeyOf $_; $c1.ContainsKey($k) -and -not (GotPic $c1[$k]) -and -not $mine.ContainsKey($k) })
  if ($queue.Count -eq 0) {
    if (UpDone $cf1 $c1 $true) { break }
    SaveMine
    Write-Progress -Activity 'MyAnimeList e VNDB' -Status ("{0} vistos, {1} fotos novas. Esperando a parte 1 avancar..." -f $i, $found)
    Start-Sleep -Seconds 60; continue
  }
  foreach ($it in ($queue | Select-Object -First 20)) {
    $i++; $key = KeyOf $it
    $p = $null
    try { $p = TryMal $it } catch {}
    if (-not $p) { try { $p = TryVndb $it } catch {} }
    if ($p -and (Keep $key $p @{})) { $found++ } else { $mine[$key] = @{ f = ''; pu = 0 } }
    Write-Progress -Activity 'MyAnimeList e VNDB' -Status ("{0} vistos, {1} fotos novas (faltam uns {2} na fila agora)" -f $i, $found, ($queue.Count - 1))
  }
  Say ("  {0} vistos, {1} fotos novas" -f $i, $found); SaveMine
}
Write-Progress -Activity 'MyAnimeList e VNDB' -Completed
$mine['__fim'] = 1
$total = SaveAll
Say ''
Say ("Pronto! Agora {0} personagens tem foto no arquivo ({1} novas nesta parte)." -f $total, $found) 'Green'
Say ("Arquivo: " + $outFile) 'White'
Say 'Agora a parte 3 (Wikipedia)...' 'White'
#PS2END#
#PS3START#
$PART = 3
$TITLE = 'Fotos do Mudae (parte 3)'
$SUB = 'tenta a Wikipedia pros que ainda ficaram sem foto'
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Drawing
$Host.UI.RawUI.WindowTitle = $TITLE

function Say($t, $c = 'Gray') { Write-Host $t -ForegroundColor $c }
Say ''
Say ('  ' + $TITLE + ': ' + $SUB) 'Magenta'
Say ''

# acha o backup do app
$dl = Join-Path $env:USERPROFILE 'Downloads'
$here = Split-Path -Parent $env:SELF
$src = $null
if ($env:ARQ -and (Test-Path -LiteralPath $env:ARQ)) { $src = Get-Item -LiteralPath $env:ARQ }
if (-not $src) {
  $src = @(Get-ChildItem -LiteralPath $dl, $here -Filter 'mudae-colecao*.json' -ErrorAction SilentlyContinue) | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
if (-not $src) {
  Say 'Nao achei o arquivo do backup (mudae-colecao.json).' 'Red'
  Say 'No app, aperte "Baixar backup" e deixe o arquivo na pasta Downloads. Depois abra este programa de novo.'
  exit 1
}
Say ("Lendo o backup: " + $src.FullName)
$data = Get-Content -LiteralPath $src.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
$all = @(if ($data.items) { $data.items } else { $data })
$todo = @($all | Where-Object { $_.n -and -not $_.pic })
Say ("{0} personagens no total, {1} sem foto." -f $all.Count, $todo.Count) 'White'
if ($todo.Count -eq 0) { Say 'Todos ja tem foto.' 'Green'; exit 0 }

$outDir = Split-Path -Parent $src.FullName
$outFile = Join-Path $outDir 'mudae-fotos.json'
$cf1 = Join-Path $outDir 'mudae-fotos-andamento.json'
$cf2 = Join-Path $outDir 'mudae-fotos-andamento-2.json'
$cf3 = Join-Path $outDir 'mudae-fotos-andamento-3.json'
$thumbDir = Join-Path $outDir 'mudae-fotos-andamento'
if (-not (Test-Path -LiteralPath $thumbDir)) { [void](New-Item -ItemType Directory -Path $thumbDir) }
$md5 = [Security.Cryptography.MD5]::Create()
function FileOf($key) { return (($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString('x2') }) -join '') + '.jpg' }
$UAS = 'mudae-colecao-fotos/2.0 (script pessoal de colecao)'

function Norm($s) {
  if (-not $s) { return '' }
  $t = ([string]$s).Normalize([Text.NormalizationForm]::FormD)
  $sb = New-Object Text.StringBuilder
  foreach ($ch in $t.ToCharArray()) { if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne 'NonSpacingMark') { [void]$sb.Append($ch) } }
  $t = $sb.ToString().ToLowerInvariant() -replace '\([^)]*\)', ' ' -replace '[^a-z0-9]+', ' '
  return $t.Trim()
}
function Squash($s) { return (Norm $s) -replace ' ', '' }
function KeyOf($it) { return (Norm $it.n) + '|' + (Norm $it.s) }
function Rev($s) { $p = @((Norm $s) -split ' '); [array]::Reverse($p); return ($p -join '') }
function NameHit($it, $names) {
  $n = Squash $it.n; $rv = Rev $it.n
  foreach ($x in @($names)) { $k = Squash $x; if ($k -and ($k -eq $n -or $k -eq $rv)) { return $true } }
  return $false
}
function SeriesHit($it, $titles) {
  $s = Squash $it.s; if (-not $s) { return $false }
  foreach ($t in @($titles)) { $k = Squash $t; if ($k -and ($k.Contains($s) -or $s.Contains($k) -or ($k.Length -gt 5 -and $s.Length -gt 5 -and $k.Substring(0, 6) -eq $s.Substring(0, 6)))) { return $true } }
  return $false
}

# andamento: cada parte tem o seu arquivo, assim elas podem rodar juntas sem brigar
function LoadCache($file) {
  $h = @{}
  if (Test-Path -LiteralPath $file) {
    for ($t = 0; $t -lt 3; $t++) {
      try { (Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value }; break }
      catch { Start-Sleep -Milliseconds 700 }
    }
  }
  return $h
}
function WriteSafe($file, $text) {
  $tmp = $file + '.tmp' + $PID
  [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding($false)))
  for ($t = 0; $t -lt 10; $t++) {
    try { Move-Item -LiteralPath $tmp -Destination $file -Force; return } catch { Start-Sleep -Milliseconds 500 }
  }
  Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
}
function SaveMine { WriteSafe $MYFILE ($mine | ConvertTo-Json -Depth 3 -Compress) }
function Has($c, $key) { return $c.ContainsKey($key) }
function GotPic($d) { return ($d -and $d.f -and (Test-Path -LiteralPath (Join-Path $thumbDir $d.f))) }

# junta o que as 3 partes acharam num arquivo so (mudae-fotos.json)
function SaveAll {
  SaveMine
  $c = @((LoadCache $cf1), (LoadCache $cf2), (LoadCache $cf3))
  $c[$PART - 1] = $mine
  $sb = New-Object Text.StringBuilder
  [void]$sb.Append('{"app":"mudae-colecao","v":1,"fotos":true,"items":[')
  $count = 0
  foreach ($it in $all) {
    $key = KeyOf $it; $d = $null
    foreach ($h in $c) { if ($h.ContainsKey($key) -and (GotPic $h[$key])) { $d = $h[$key]; break } }
    if (-not $d) { continue }
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $thumbDir $d.f)))
    if ($count) { [void]$sb.Append(',') }
    [void]$sb.Append('{"n":').Append((ConvertTo-Json ([string]$it.n) -Compress)).Append(',"s":').Append((ConvertTo-Json ([string]$it.s) -Compress))
    [void]$sb.Append(',"pic":"d:data:image/jpeg;base64,').Append($b64).Append('","pu":').Append([int]$d.pu).Append('}')
    $count++
  }
  [void]$sb.Append(']}')
  WriteSafe $outFile $sb.ToString()
  return $count
}

function Thumb($url) {
  $wc = New-Object Net.WebClient
  $wc.Headers.Add('User-Agent', $UAS)
  $bytes = $wc.DownloadData($url)
  if ($bytes.Length -gt 5MB) { throw 'grande demais' }
  $ms = New-Object IO.MemoryStream(, $bytes)
  $img = [Drawing.Image]::FromStream($ms)
  $sc = [Math]::Min(1.0, [Math]::Min(200.0 / $img.Width, 300.0 / $img.Height))
  $w = [Math]::Max(1, [int]($img.Width * $sc)); $h = [Math]::Max(1, [int]($img.Height * $sc))
  $bmp = New-Object Drawing.Bitmap($w, $h)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = 'HighQualityBicubic'; $g.Clear([Drawing.Color]::White); $g.DrawImage($img, 0, 0, $w, $h)
  $enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
  $ep = New-Object Drawing.Imaging.EncoderParameters(1)
  $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter([Drawing.Imaging.Encoder]::Quality, [long]80)
  $out = New-Object IO.MemoryStream
  $bmp.Save($out, $enc, $ep)
  $g.Dispose(); $bmp.Dispose(); $img.Dispose(); $ms.Dispose()
  return $out.ToArray()
}
# guarda a foto achada; devolve $true se deu certo
function Keep($key, $p, $extra) {
  try {
    $f = FileOf $key
    [IO.File]::WriteAllBytes((Join-Path $thumbDir $f), (Thumb $p.url))
    $rec = @{ f = $f; pu = [int]$p.pu }; foreach ($k in $extra.Keys) { $rec[$k] = $extra[$k] }
    $mine[$key] = $rec; return $true
  } catch { return $false }
}
# a parte anterior acabou? (marcou fim, ou o arquivo dela parou de mudar faz 10 minutos)
function UpDone($file, $c, $checkAll) {
  if ($checkAll) { foreach ($it in $todo) { if (-not $c.ContainsKey((KeyOf $it))) { return $false } } }
  if ($c.ContainsKey('__fim')) { return $true }
  try { return ((Get-Date) - (Get-Item -LiteralPath $file).LastWriteTime).TotalMinutes -gt 10 } catch { return $false }
}

# ---------- parte 3: Wikipedia ----------
$MYFILE = $cf3
$mine = LoadCache $cf3
foreach ($kv in @((LoadCache $cf1).GetEnumerator())) { if ($kv.Value.y -and -not $mine.ContainsKey($kv.Key)) { $mine[$kv.Key] = @{ f = ''; pu = 0; old = 1 } } }
if ($mine.Count) { Say ("Continuando: {0} ja vistos antes." -f $mine.Count) }
$WP = '^https://upload\.wikimedia\.org/wikipedia/(en|commons)/(thumb/)?[0-9a-f]/[0-9a-f]{2}/[^/?#\s]+(/\d+px-[^/?#\s]+)?$'
$PEOPLE = '(?i)musician|singer|actor|actress|youtuber|vtuber|streamer'

function GetWp($q) {
  $u = 'https://en.wikipedia.org/w/api.php?action=query&format=json&formatversion=2&maxlag=5&generator=search&gsrlimit=5&gsrnamespace=0' +
       '&prop=pageimages%7Cpageprops%7Cdescription&piprop=thumbnail&pithumbsize=300&pilicense=any&ppprop=disambiguation&gsrsearch=' + [Uri]::EscapeDataString($q)
  for ($try = 0; $try -lt 4; $try++) {
    try {
      $r = Invoke-RestMethod -Uri $u -Headers @{ Accept = 'application/json' } -UserAgent $UAS -TimeoutSec 60
      if ($r.error -and $r.error.code -eq 'maxlag') { Start-Sleep -Seconds 10; continue }
      return $r
    } catch {
      $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch {}
      if ($code -eq 404 -or $code -eq 400) { return $null }
      if ($code -eq 429) { Say '  A Wikipedia pediu uma pausa. Esperando 1 minuto...' 'Yellow'; Start-Sleep -Seconds 65 }
      else { Start-Sleep -Seconds 15 }
    }
  }
  return $null
}

# Wikipedia: aceita so pagina com o mesmo nome do personagem, que a propria Wikipedia descreve
# como personagem (ou como pessoa, nas series de gente de verdade, tipo musicos)
function TryWiki($it) {
  $n = Squash $it.n; if ($n.Length -lt 4) { return $null }
  $parts = (Norm $it.n) -split ' '; [array]::Reverse($parts); $rev = ($parts -join '')
  $people = ([string]$it.s) -match $PEOPLE
  $q = if ($people) { [string]$it.n } else { ([string]$it.n + ' ' + [string]$it.s) }
  $r = GetWp $q; Start-Sleep -Milliseconds 1200
  if (-not $r -or -not $r.query -or -not $r.query.pages) { return $null }
  foreach ($pg in @($r.query.pages | Sort-Object { [int]$_.index })) {
    if (-not $pg.thumbnail -or -not $pg.thumbnail.source) { continue }
    if ($pg.pageprops -and $pg.pageprops.PSObject.Properties['disambiguation']) { continue }
    $t = Squash (([string]$pg.title) -replace '\s*\([^)]*\)\s*$', '')
    if (-not ($t -eq $n -or $t -eq $rev)) { continue }
    $desc = [string]$pg.description
    if ($people) { if (-not $desc) { continue } }
    elseif ($desc -notmatch '(?i)character|fictional|protagonist|antagonist|mascot') { continue }
    $url = [string]$pg.thumbnail.source
    if ($url -notmatch $WP) { continue }
    if ($url -match '(?i)logo|\.svg\.png$|wordmark|title_card|cover') { continue }
    return @{ url = $url; pu = 1 }
  }
  return $null
}


Say 'Agora quem as partes 1 e 2 nao acharam.'
Say '(So acha personagem famoso que tem pagina propria na Wikipedia.)' 'DarkGray'
$found = 0; $i = 0
while ($true) {
  $c1 = LoadCache $cf1; $c2 = LoadCache $cf2
  $queue = @($todo | Where-Object {
    $k = KeyOf $_
    $c1.ContainsKey($k) -and -not (GotPic $c1[$k]) -and (($c2.ContainsKey($k) -and -not (GotPic $c2[$k])) -or $c1[$k].x) -and -not $mine.ContainsKey($k)
  })
  if ($queue.Count -eq 0) {
    if ((UpDone $cf1 $c1 $true) -and (UpDone $cf2 $c2 $false)) { break }
    SaveMine
    Write-Progress -Activity 'Wikipedia' -Status ("{0} vistos, {1} fotos novas. Esperando as partes 1 e 2 avancarem..." -f $i, $found)
    Start-Sleep -Seconds 60; continue
  }
  foreach ($it in ($queue | Select-Object -First 20)) {
    $i++; $key = KeyOf $it
    $p = $null
    try { $p = TryWiki $it } catch {}
    if ($p -and (Keep $key $p @{})) { $found++ } else { $mine[$key] = @{ f = ''; pu = 0 } }
    Write-Progress -Activity 'Wikipedia' -Status ("{0} vistos, {1} fotos novas" -f $i, $found)
  }
  Say ("  {0} vistos, {1} fotos novas" -f $i, $found); SaveMine
}
Write-Progress -Activity 'Wikipedia' -Completed
$mine['__fim'] = 1
$total = SaveAll
Say ''
Say ("Pronto! Agora {0} personagens tem foto no arquivo ({1} novas nesta parte, todas marcadas Confere? no app)." -f $total, $found) 'Green'
Say ("Arquivo: " + $outFile) 'White'
Say 'Volte no app, aperte "Restaurar de um arquivo" e escolha o mudae-fotos.json.' 'White'
Say 'Quem continuar sem foto: no Discord mande $im nome (nao gasta roll), tire print e cole no app com Ctrl+V.' 'White'
#PS3END#
