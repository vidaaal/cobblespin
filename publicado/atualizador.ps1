# Atualizador do CobbleSpin: confere a versao publicada, baixa so o que mudou e abre o jogo ou o servidor.
param([switch]$SoNucleo, [string]$Casa = '', [string]$Retrato = '', [string]$Fonte = '')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $Fonte) { $Fonte = 'https://raw.githubusercontent.com/vidaaal/cobblespin/main/publicado' }
if (-not $Casa) { $Casa = Join-Path $env:LOCALAPPDATA 'CobbleSpin' }
$Eu = $PSCommandPath
$ServidorDllSqlite = 'winsqlite3'
$ExtraInstalar = @()
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
New-Item -ItemType Directory -Force -Path $Casa | Out-Null
$Baixando = Join-Path $Casa 'baixando'
if (-not $S) { $S = [hashtable]::Synchronized(@{ texto = ''; pct = 0; jogo = @{ estado = 'conferindo' }; srv = @{ estado = 'conferindo' }; publicada = ''; notas = @(); fim = $false; reinicia = $false }) }

# ---------------------------------------------------------------- nucleo
function Anota($t) { try { [IO.File]::AppendAllText((Join-Path $Casa 'registro.txt'), ('{0}  {1}{2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $t, [Environment]::NewLine)) } catch { } }
function Diz($t, $pct = -1) { $S.texto = $t; if ($pct -ge 0) { $S.pct = $pct }; Anota $t }
function LeJson($f) { if (Test-Path -LiteralPath $f) { try { return ([IO.File]::ReadAllText($f) | ConvertFrom-Json) } catch { Anota "json ruim: $f" } }; return $null }
function GravaJson($f, $o) { $t = "$f.novo"; [IO.File]::WriteAllText($t, ($o | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false)); Move-Item -Force -LiteralPath $t -Destination $f }
function LeConfig { $c = @{}; $j = LeJson (Join-Path $Casa 'config.json'); if ($j) { foreach ($p in $j.PSObject.Properties) { $c[$p.Name] = $p.Value } }; return $c }
function GravaConfig($c) { GravaJson (Join-Path $Casa 'config.json') $c }
function Hash512($f) { return (Get-FileHash -LiteralPath $f -Algorithm SHA512).Hash.ToLower() }

function Baixa($url, $dest, $hash, $tam, $feito, $total) {
  $nome = [Uri]::UnescapeDataString(($url -split '/')[-1])
  if ($hash -and (Test-Path -LiteralPath $dest) -and (Hash512 $dest) -eq $hash) { return }
  $tmp = "$dest.parcial"; $erro = ''
  foreach ($t in 1..3) {
    $resp = $null; $sai = $null
    try {
      $req = [Net.HttpWebRequest]::Create($url); $req.UserAgent = 'atualizador/1.0'; $req.Timeout = 20000; $req.ReadWriteTimeout = 30000
      $req.CachePolicy = New-Object Net.Cache.RequestCachePolicy ([Net.Cache.RequestCacheLevel]::NoCacheNoStore)
      $resp = $req.GetResponse(); $ent = $resp.GetResponseStream(); $sai = [IO.File]::Create($tmp)
      $buf = New-Object byte[] 262144; $lido = 0L
      while (($n = $ent.Read($buf, 0, $buf.Length)) -gt 0) {
        $sai.Write($buf, 0, $n); $lido += $n
        if ($total -gt 0) { $S.pct = [math]::Min(100, 100 * ($feito + $lido) / $total) }
      }
      $sai.Close(); $sai = $null
      if (-not $hash -or (Hash512 $tmp) -eq $hash) { Move-Item -Force -LiteralPath $tmp -Destination $dest; return }
      $erro = 'o arquivo veio corrompido'
    } catch { $erro = $_.Exception.Message } finally { if ($sai) { $sai.Close() }; if ($resp) { $resp.Close() } }
    Anota "falhou ($t) $url : $erro"; if ($t -lt 3) { Start-Sleep -Seconds (2 * $t) }
  }
  Remove-Item -Force -LiteralPath $tmp -ErrorAction SilentlyContinue
  throw "Não consegui baixar ${nome}: $erro"
}

function BaixaLista($lista) {
  New-Item -ItemType Directory -Force -Path $Baixando | Out-Null
  $total = 0L; foreach ($a in $lista) { $total += [long]$a.tamanho }
  $feito = 0L; $i = 0
  foreach ($a in $lista) {
    $i++; Diz ('Baixando {0} ({1} de {2})' -f [IO.Path]::GetFileName($a.caminho), $i, @($lista).Count) (100 * $feito / [math]::Max(1, $total))
    Baixa $a.url (Join-Path $Baixando $a.sha512) $a.sha512 $a.tamanho $feito $total
    $feito += [long]$a.tamanho
  }
}

# Verdadeiro se outro programa (o jogo ou o servidor) esta com o arquivo aberto
function EmUso($f) {
  if (-not (Test-Path -LiteralPath $f)) { return $false }
  try { $h = [IO.File]::Open($f, 'Open', 'ReadWrite', 'None'); $h.Close(); return $false } catch [UnauthorizedAccessException] { return $false } catch { return $true }
}
function JarJojo($mods) {
  $m = @(Get-ChildItem -LiteralPath $mods -Filter 'jojo-cobblemon-*.jar' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '-(\d+\.\d+\.\d+)[^\\/]*\.jar$' } |
    ForEach-Object { [pscustomobject]@{ arquivo = $_.FullName; versao = [version]([regex]::Match($_.Name, '\d+\.\d+\.\d+').Value) } } | Sort-Object versao -Descending)
  if ($m.Count) { return $m[0] }; return $null
}

# --- Modrinth App
function ConsultaSqlite($db, $sql) {
  if (-not ('CobbleSpin.Banco' -as [type])) {
    $cs = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
namespace CobbleSpin { public static class Banco {
 [DllImport("DLL")] static extern int sqlite3_open_v2(byte[] f, out IntPtr db, int flags, IntPtr vfs);
 [DllImport("DLL")] static extern int sqlite3_busy_timeout(IntPtr db, int ms);
 [DllImport("DLL")] static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int n, out IntPtr st, IntPtr tail);
 [DllImport("DLL")] static extern int sqlite3_step(IntPtr st);
 [DllImport("DLL")] static extern int sqlite3_column_count(IntPtr st);
 [DllImport("DLL")] static extern IntPtr sqlite3_column_text(IntPtr st, int i);
 [DllImport("DLL")] static extern int sqlite3_column_bytes(IntPtr st, int i);
 [DllImport("DLL")] static extern int sqlite3_finalize(IntPtr st);
 [DllImport("DLL")] static extern int sqlite3_close(IntPtr db);
 static byte[] U(string s) { return Encoding.UTF8.GetBytes(s + "\0"); }
 public static List<string[]> Le(string f, string sql) {
  var r = new List<string[]>(); IntPtr db, st;
  if (sqlite3_open_v2(U(f), out db, 1, IntPtr.Zero) != 0) { sqlite3_close(db); throw new Exception("nao abriu o banco"); }
  try { sqlite3_busy_timeout(db, 2000);
   if (sqlite3_prepare_v2(db, U(sql), -1, out st, IntPtr.Zero) != 0) throw new Exception("consulta recusada");
   try { while (sqlite3_step(st) == 100) { int n = sqlite3_column_count(st); var l = new string[n];
     for (int i = 0; i < n; i++) { IntPtr p = sqlite3_column_text(st, i); if (p == IntPtr.Zero) continue; var b = new byte[sqlite3_column_bytes(st, i)]; Marshal.Copy(p, b, 0, b.Length); l[i] = Encoding.UTF8.GetString(b); }
     r.Add(l); } } finally { sqlite3_finalize(st); }
  } finally { sqlite3_close(db); }
  return r; } } }
'@
    Add-Type -TypeDefinition ($cs -replace '"DLL"', ('"' + $ServidorDllSqlite + '"'))
  }
  return , ([CobbleSpin.Banco]::Le($db, $sql))
}
function AchaModrinth {
  foreach ($n in 'ModrinthApp', 'com.modrinth.theseus') {
    $d = Join-Path $env:APPDATA $n; $db = Join-Path $d 'app.db'
    if (Test-Path -LiteralPath $db) {
      $raiz = $d
      try { $l = ConsultaSqlite $db 'select custom_dir from settings limit 1'; if ($l.Count -and $l[0][0]) { $raiz = $l[0][0] } } catch { Anota "modrinth, pasta: $($_.Exception.Message)" }
      return @{ db = $db; perfis = (Join-Path $raiz 'profiles') }
    }
  }
  return $null
}
function AchaInstancia($mr) {
  if (-not $mr -or -not (Test-Path -LiteralPath $mr.perfis)) { return $null }
  $ids = @{}
  try { foreach ($l in (ConsultaSqlite $mr.db 'select id, path, last_played from instances')) { $ids[[string]$l[1]] = @{ id = $l[0]; jogado = [long]("0" + $l[2]) } } }
  catch { Anota "modrinth, lista: $($_.Exception.Message)"; try { foreach ($l in (ConsultaSqlite $mr.db 'select path from profiles')) { $ids[[string]$l[0]] = @{ id = $l[0]; jogado = 0L } } } catch { Anota "modrinth, lista antiga: $($_.Exception.Message)" } }
  $achadas = foreach ($d in Get-ChildItem -Directory -LiteralPath $mr.perfis) {
    if ($ids.Count -and -not $ids.ContainsKey($d.Name)) { continue }
    $j = JarJojo (Join-Path $d.FullName 'mods')
    if ($j) { $x = $ids[$d.Name]; [pscustomobject]@{ pasta = $d.FullName; nome = $d.Name; versao = $j.versao; id = $(if ($x) { $x.id }); jogado = $(if ($x) { $x.jogado } else { 0L }); data = $d.LastWriteTime } }
  }
  return ($achadas | Sort-Object versao, jogado, data -Descending | Select-Object -First 1)
}
function AchaProgramaModrinth {
  try {
    $c = [string](Get-ItemProperty -LiteralPath 'Registry::HKEY_CLASSES_ROOT\modrinth\shell\open\command' -ErrorAction Stop).'(default)'
    if ($c -match '^"([^"]+)"' -and (Test-Path -LiteralPath $Matches[1])) { return $Matches[1] }
  } catch { }
  foreach ($p in (Join-Path $env:LOCALAPPDATA 'Modrinth App\Modrinth App.exe'), 'C:\Program Files\Modrinth App\Modrinth App.exe') { if (Test-Path -LiteralPath $p) { return $p } }
  return $null
}

# --- jogo: deixa a instancia igual a versao publicada, sem tocar em mundo, opcoes ou mod que a pessoa colocou
function AtualizaJogo($pasta, $m) {
  $nova = [version]$m.versao; $jar = JarJojo (Join-Path $pasta 'mods')
  if ($jar -and $jar.versao -gt $nova) { return @{ estado = 'maisnova'; versao = "$($jar.versao)" } }
  $fe = Join-Path $pasta 'cobblespin.json'; $est = LeJson $fe
  $loader = $(if ($est) { $est.loader } else { $m.jogo.loader_antigo })
  if ($loader -ne $m.jogo.loader) { return @{ estado = 'reimportar'; versao = "$($jar.versao)" } }
  $tinha = @{}; if ($est) { foreach ($p in $est.arquivos.PSObject.Properties) { $tinha[$p.Name] = $p.Value } }
  $atual = @{}; $falta = @()
  foreach ($a in $m.jogo.arquivos) {
    $d = Join-Path $pasta $a.caminho; $des = "$d.disabled"
    if ($a.modo -eq 'se_faltar') { if (-not (Test-Path -LiteralPath $d)) { $falta += $a }; continue }
    $atual[$a.caminho] = $a.sha512
    if ((Test-Path -LiteralPath $d) -and (Hash512 $d) -eq $a.sha512) { continue }
    # visual que a pessoa desligou ou apagou de proposito continua assim
    if ($a.opcional -and -not (Test-Path -LiteralPath $d) -and ((Test-Path -LiteralPath $des) -or $tinha[$a.caminho] -eq $a.sha512)) { continue }
    $falta += $a
  }
  $sobra = @(@($m.antigos) + @($tinha.Keys) | Sort-Object -Unique | Where-Object { $_ -and -not $atual.ContainsKey($_) } | ForEach-Object { $x = Join-Path $pasta $_; $x; "$x.disabled" })
  $sobra += @(Get-ChildItem -LiteralPath (Join-Path $pasta 'mods') -Filter 'jojo-cobblemon-*.jar' | Where-Object { -not $atual.ContainsKey("mods/$($_.Name)") } | ForEach-Object { $_.FullName })
  $sobra = @($sobra | Where-Object { Test-Path -LiteralPath $_ } | Sort-Object -Unique)
  $novoEst = @{ versao = $m.versao; loader = $m.jogo.loader; arquivos = $atual }
  if (-not $falta.Count -and -not $sobra.Count) { if (-not $est -or $est.versao -ne $m.versao) { GravaJson $fe $novoEst }; return @{ estado = 'pronto'; versao = $m.versao } }
  if ($jar -and (EmUso $jar.arquivo)) { return @{ estado = 'aberto'; versao = "$($jar.versao)" } }
  Diz "Atualizando o jogo para a $($m.versao)" 0
  if ($falta.Count) { BaixaLista $falta }
  if ($jar -and (EmUso $jar.arquivo)) { return @{ estado = 'aberto'; versao = "$($jar.versao)" } }
  Diz 'Colocando os arquivos no jogo' 100
  foreach ($a in $falta) {
    $d = Join-Path $pasta $a.caminho; New-Item -ItemType Directory -Force -Path (Split-Path $d -Parent) | Out-Null
    Copy-Item -Force -LiteralPath (Join-Path $Baixando $a.sha512) -Destination "$d.cobblespin"
    Move-Item -Force -LiteralPath "$d.cobblespin" -Destination $d
    if (-not $a.opcional) { Remove-Item -Force -LiteralPath "$d.disabled" -ErrorAction SilentlyContinue }
  }
  foreach ($x in $sobra) { Remove-Item -Force -LiteralPath $x; Anota "tirado: $x" }
  GravaJson $fe $novoEst
  return @{ estado = 'pronto'; versao = $m.versao; mudou = $true }
}

# --- servidor
function PastaServidor($p) { return ($p -and (Test-Path -LiteralPath (Join-Path $p 'arquivos/instalar.ps1')) -and (Test-Path -LiteralPath (Join-Path $p 'servidor/mods'))) }
function AchaServidor($c) {
  # a pasta escolhida uma vez fica valendo; a janela mostra qual e, e deixa trocar
  if (PastaServidor $c.servidor) { return $c.servidor }
  $onde = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName })
  $onde += @((Join-Path $HOME 'Downloads'), [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'))
  $l = foreach ($r in ($onde | Where-Object { $_ })) { foreach ($d in @(Get-ChildItem -Directory -Path (Join-Path $r '*') -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Servidor-JoJo|CobbleSpin' })) { foreach ($p in $d.FullName, (Join-Path $d.FullName 'Servidor-JoJo')) {
    if ((PastaServidor $p) -and ($j = JarJojo (Join-Path $p 'servidor/mods'))) {
      $k = Get-Item -LiteralPath (Join-Path $p 'servidor/world/session.lock') -ErrorAction SilentlyContinue
      Anota "servidor achado: $p ($($j.versao))"
      # o que ele usou por ultimo, que e onde esta o mundo de verdade
      [pscustomobject]@{ p = $p; v = $j.versao; ligado = (ServidorLigado $p); t = $(if ($k) { $k.LastWriteTime } else { [datetime]::MinValue }) } } } } }
  $x = $l | Sort-Object ligado, t, v -Descending | Select-Object -First 1
  if ($x) { $c.servidor = $x.p; GravaConfig $c; return $x.p }; return $null
}
function ServidorLigado($p) {
  if (EmUso (Join-Path $p 'servidor/world/session.lock')) { return $true }
  $j = JarJojo (Join-Path $p 'servidor/mods'); return [bool]($j -and (EmUso $j.arquivo))
}
function AtualizaServidor($p, $m) {
  $nova = [version]$m.versao; $jar = JarJojo (Join-Path $p 'servidor/mods'); $v = "$($jar.versao)"
  if ($jar -and $jar.versao -gt $nova) { return @{ estado = 'maisnova'; versao = $v } }
  $fe = Join-Path $p 'cobblespin.json'; $est = LeJson $fe
  if ($est -and $est.versao -eq $m.versao -and $est.kit -eq $m.servidor.kit.sha512 -and $jar -and (Hash512 $jar.arquivo) -eq $m.servidor.mod.sha512) { return @{ estado = 'pronto'; versao = $m.versao } }
  $eula = Join-Path $p 'servidor/eula.txt'
  if (-not (Test-Path -LiteralPath $eula) -or [IO.File]::ReadAllText($eula) -notmatch '(?m)^\s*eula\s*=\s*true') { return @{ estado = 'semeula'; versao = $v } }
  if (ServidorLigado $p) { return @{ estado = 'aberto'; versao = $v } }
  Diz "Atualizando o servidor para a $($m.versao)" 0
  BaixaLista @($m.servidor.mod, $m.servidor.kit)
  $tmp = Join-Path $Baixando 'kit'; Remove-Item -Recurse -Force -LiteralPath $tmp -ErrorAction SilentlyContinue
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $Baixando $m.servidor.kit.sha512), $tmp)
  if (ServidorLigado $p) { return @{ estado = 'aberto'; versao = $v } }
  Copy-Item -Recurse -Force -Path (Join-Path $tmp '*') -Destination $p
  $am = Join-Path $p 'arquivos/mods'; New-Item -ItemType Directory -Force -Path $am | Out-Null
  $nj = [IO.Path]::GetFileName($m.servidor.mod.caminho)
  Copy-Item -Force -LiteralPath (Join-Path $Baixando $m.servidor.mod.sha512) -Destination (Join-Path $am $nj)
  Get-ChildItem -LiteralPath $am -Filter 'jojo-cobblemon-*.jar' | Where-Object { $_.Name -ne $nj } | Remove-Item -Force
  Diz 'Instalando no servidor (pode baixar mods novos)' 100
  $exe = (Get-Process -Id $PID).Path
  if ([IO.Path]::GetFileName($exe) -notmatch '^(powershell|pwsh)') { $exe = 'powershell.exe' }
  $arg = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $p 'arquivos/instalar.ps1'), '-AceitoEula') + $ExtraInstalar
  $ErrorActionPreference = 'Continue'
  $saida = & $exe @arg 2>&1 | ForEach-Object { $t = "$_"; if ($t -match 'Baixando') { $S.texto = $t }; $t }
  $cod = $LASTEXITCODE; $ErrorActionPreference = 'Stop'
  Anota ($saida -join ' | ')
  if ($cod -ne 0) { throw 'O instalador do servidor parou no meio. O seu mundo não foi tocado. Tente de novo.' }
  $lista = LeJson (Join-Path $p 'arquivos/lista.json'); $usa = @($lista | ForEach-Object { $_.caminho }) + "mods/$nj"
  foreach ($a in $m.antigos) { if ($a -like 'mods/*' -and $usa -notcontains $a) { $x = Join-Path (Join-Path $p 'servidor') $a; if (Test-Path -LiteralPath $x) { Remove-Item -Force -LiteralPath $x; Anota "tirado: $x" } } }
  GravaJson $fe @{ versao = $m.versao; kit = $m.servidor.kit.sha512 }
  return @{ estado = 'pronto'; versao = $m.versao; mudou = $true }
}

function BuscaManifesto {
  $f = Join-Path $Casa 'manifesto.json'
  Baixa "$Fonte/manifesto.json" $f '' 0 0 0
  $m = LeJson $f
  if (-not $m -or $m.formato -ne 1) { throw 'A lista de versões veio em um formato que eu não conheço.' }
  return $m
}

function Trabalha {
  try {
    Diz 'Procurando versão nova' 0
    $c = LeConfig; $m = $null; $semRede = ''
    try { $m = BuscaManifesto } catch { $semRede = $_.Exception.Message; Anota $semRede }
    if ($m) {
      $S.publicada = $m.versao; $S.notas = @($m.notas)
      if ($Eu -and (Hash512 $Eu) -ne $m.programa.sha512) {
        $n = Join-Path $Casa 'novo.ps1'; Baixa $m.programa.url $n $m.programa.sha512 0 0 0
        Move-Item -Force -LiteralPath $n -Destination $Eu; Anota 'atualizador trocado'; $S.reinicia = $true; return
      }
    }
    # jogo
    try {
      $mr = AchaModrinth; $i = AchaInstancia $mr
      if (-not $mr) { $S.jogo = @{ estado = 'semmodrinth' } }
      elseif (-not $i) { $S.jogo = @{ estado = 'reimportar' } }
      else {
        $r = $(if ($m) { AtualizaJogo $i.pasta $m } else { @{ estado = 'semrede'; versao = "$($i.versao)" } })
        $r.id = $i.id; $r.pasta = $i.pasta; $S.jogo = $r
      }
    } catch { Anota "ERRO jogo: $($_ | Out-String)"; $S.jogo = @{ estado = 'erro'; msg = $_.Exception.Message; id = $(if ($i) { $i.id }) } }
    # servidor
    try {
      $p = AchaServidor $c
      if (-not $p) { $S.srv = @{ estado = 'nenhum' } }
      else {
        $r = $(if ($m) { AtualizaServidor $p $m } else { @{ estado = 'semrede'; versao = "$((JarJojo (Join-Path $p 'servidor/mods')).versao)" } })
        $r.pasta = $p; $S.srv = $r
      }
    } catch { Anota "ERRO servidor: $($_ | Out-String)"; $S.srv = @{ estado = 'erro'; msg = $_.Exception.Message; pasta = $p } }
    if ($S.jogo.estado -ne 'erro' -and $S.srv.estado -ne 'erro') { Remove-Item -Recurse -Force -LiteralPath $Baixando -ErrorAction SilentlyContinue }
    if (-not $m) { Diz 'Sem conexão com as versões. Dá para jogar com a que você já tem.' 0 }
    elseif ($S.jogo.estado -eq 'erro' -or $S.srv.estado -eq 'erro') { Diz 'Algo falhou. Clique em Conferir de novo.' 0 }
    elseif ($S.jogo.mudou -or $S.srv.mudou) { Diz "Atualizado para a $($m.versao)" 100 }
    elseif ($S.jogo.estado -eq 'pronto' -and $S.srv.estado -in 'pronto', 'nenhum') { Diz 'Tudo na versão mais nova' 100 }
    else { Diz 'Falta um passo seu' 100 }
  } catch { Anota "ERRO: $($_ | Out-String)"; Diz "Algo falhou: $($_.Exception.Message)" 0 } finally { $S.fim = $true }
}

# Baixa o pacote inteiro e abre no Modrinth App: primeira instalacao, ou quando muda a base do jogo
function Importa {
  try {
    $m = BuscaManifesto; $f = Join-Path $Casa "CobbleSpin-$($m.versao).mrpack"
    Diz 'Baixando o pacote do jogo' 0
    Baixa $m.jogo.mrpack.url $f $m.jogo.mrpack.sha512 $m.jogo.mrpack.tamanho 0 ([long]$m.jogo.mrpack.tamanho)
    $exe = AchaProgramaModrinth; if (-not $exe) { throw 'Não achei o Modrinth App neste PC.' }
    Start-Process -FilePath $exe -ArgumentList ('"' + $f + '"')
    Diz 'Confirme a instalação no Modrinth. Quando ele terminar, clique em Conferir de novo.' 100
  } catch { Anota "ERRO: $($_ | Out-String)"; Diz "Algo falhou: $($_.Exception.Message)" 0 } finally { $S.fim = $true }
}
if ($SoNucleo) { return }

# ---------------------------------------------------------------- janela
$trava = New-Object Threading.Mutex $false, 'CobbleSpinAtualizador'
$minha = $false; try { $minha = $trava.WaitOne(4000) } catch [Threading.AbandonedMutexException] { $minha = $true }
if (-not $minha) { exit }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
function DeBase64($t) { return , [Convert]::FromBase64String(($t -replace '\s', '')) }
function Imagem($t) { $b = New-Object Windows.Media.Imaging.BitmapImage; $b.BeginInit(); $b.CacheOption = 'OnLoad'; $b.StreamSource = New-Object IO.MemoryStream (, (DeBase64 $t)); $b.EndInit(); $b.Freeze(); return $b }
$FOTO = '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAQDAwMDAgQDAwMEBAQFBgoGBgUFBgwICQcKDgwPDg4MDQ0PERYTDxAVEQ0NExoTFRcYGRkZDxIbHRsYHRYYGRj/2wBDAQQEBAYFBgsGBgsYEA0QGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBj/wAARCADIApQDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD33FGPapdtG32r6A+UsRYoxUu32o2igLEWKMVLto2igLEWOKMVLsFJtFArEeKNo9Kk20baLhYj2ijaKk20bKdwsR7RRtqTbRtouFiPbRsqTbRtNFxWItlGypdpowfSi4WI9lG2pNtGKLhYi20balxRigLEW2jbipdtGKB2I23vIS5BHY96TbWndJpgs0Nr5vmdy55P1H+FUdtZUZJx91WNa8JKXvNN+RFto21LikxWpjYj280bal28Vz96jy+IpYmVTGI1OSTxXHjsZHCUvayVzpwuFeInyJ2NvbRtrl9NvI5PHIs7ZgYkhYkD+9XW49qrBYtYqkqqVrhisK8PPkbuRbaNtS4NGPauq5zWIttG2pcUYouFiLbRsqXFGKAsRbPal2e1SbaNtAWI9tPiYwzCQKCR0Bpdpo2mk1dWY43i7ofczm5WMMgHlghcADAPsOO3/wCrmoNtSbaNtTCEYLljsXUnKpLmk9SPbS7afto21dyLEe2jbUmw0uyi4WI8UmKl2UbaLhYjwKMCpNtG2gLEWKTHtU20Yo2+1Fx2PA/j9ch9Y0a0jA8yKGV2JHQMVA/9BNeX6N9mxILiZwd38I+leg/HdRL8RIAZCBHYxgr65dz/AIVxGjNGLTCWfmHP3s8185mbu5H1+TxtCBp+dpdvCZfPlGOckcD615/qdzBcaxPOo8wM3yntjtXZ67dJFoUyyafsDKV3ZGQTxn9a4AuHO2KPB6YNcGEi+Vs9HHTTkkuhozxzi1hIhKjjlQc4GKlF4EXkzqAOcritKFr1rVB5fGOOlZ+syXEelSb1xkEZ49P/AK9JPnkotENOEXJMy9UvIp7QxrKzN/dNdt8MtHSXRftbRkq7FgCPcqf5CvKIy8ko+dj75r6F+H+nGy8FacGUESRiQEejEtg/nXr4emoe6jxsXUc1zM6aKMRIVQkg9DVdxukZto3Dgk1eOAcBeOpI/pWddSxxI8m4KwzgZ59q3mzlpq70PEvHFw8viy5baCY1WM9vf/2atSfwPfWlgkn2+ExlckmPGD6dfasDWJ4rrxfczXPyQm52SMvOFU7SR+Aro9b8b2Vzp0unWgaaN1wGKlR0wc55/SvMmk02z2qd00lscSLieVt0cahQcZxUtrFIJxLMWAHNIbwsD5aAE98UiieRByQOvHaud7djeL1udFYwQXas8kkq84G0ZrTTR7fbkXEoPbisLTJYIYUgldss2Mhsd66pNN04oD/aEoJHHNeZWk4S3PVopTic3qmkW1vA09zfSHnAwv8A9asaKx0+4uQiXM7rgknHT9PrXaX/AIetL6IRLqrKh9ccmoF8K2mmAFb+VvNQZYAGvVwOKVWPLJ3Z5eNwzpPmSsiDTprae7EC3LE45Cr0HrV66tF+0Jb29zIzucEFQOKqW2i2unTm4tr2Z3wR8wH+e1Qvc3AvVmgk8zyzlgRj8K79zgdi5N4UhhDodVuATywABrlJbOOaeSCO4nZlYgZHbPBrfuNUvnXzRJGoc/dI6VifaJPtDCEkz9mzxTVyHboVfsGoWsTIVOCcliRmsu53yXfkyOQQM81sXUl7JAftGoQxkdVxyKwJYVa5OLncx5LZqybBLbWUMRd7gtIw+6ORVb7SA2+Rfl6AU53tooigBkkzyfaqyT/6Ru8v5R0BpiLbNeXSbY4kRDzuIxWdJayeYFLruz0qy8kzINsu3PYHkVGtncSNlc8cknjFBN7EbJJnBlAxxiimmEBiGbn/AHqKB3P0zC0u2n7aXbXrnzliPbRtqTbRtoCxHtHpSbal20badwsRbf8AOKNtS7aNtFxWIttG2pdtG2i4WIttG2pdvtRt9qLhYi20bfapdvtRtouFiLb7UbfapdtG2i4WIttJtqbFG32ouFiLbRg1LtowKLhYh20bamxRii4WIdv0pdtS4o20XCxFtpNtTbaMUXCxFto21Lto20XCxFtrivFcWuSav5ej3ECFo/mEg5/z0/Wu621yXiC7e08QrNDZzXLJFtIjH3T1H868fPJP6ror6o9PKV/tHyZz3hHTtUsPG6rqzwtM8TsPLBzjj9K9J215/wCGX1K58cC81K3eHdGyJuGM9Pyr0XbTyR/7Mr92XnK/2j5Ii20bal20ba9e55NiLbRtqXbRtouFiLbRtqXbRii4WIttGKlxRtouFiPbRj2qTbRtouFiPbRipNtG2i4WI9tG2pNtG2i4WI8UY9hUu2k20XCxHtoxUu33o20XHYi2+1G2pdtG32pXCxFtpMVLg0bTTCx5J8UPh5o15p+r+MLvU75LqO3LRxb18rcq4VACuQCffqT618/Wc9xb3ALSbcjhQcV9cePdAvfE3gC/0TT5Io7i42bWlYqo2urHJAJ6D0r5R1vRLjw74ruNH1EpJc2zBZDCxKnKg8EgeoryMwp9baHv5VWdrN6r8iprl1KbMRyyGXPYHI61nyJcPp0DLCoHGCvU9Kjv5pJp22R7UBxk1qw2N4tuqLMMY9a8lr2cUezf2s2VftskMRYy3CgDkj/9dZmp6hFc2DqJnkz/AHq1ru3nit2aWVCACdpPXiuXvftG07YuGPQAmtsNSjL3zDE1ZR/dlKAF7okDO3jFe42/jbw/4f8AD9np4vBeSQxqm22G7IAx16Dp0JrxKzRtrtjDGtEFFVS3X2rodZwbsc6w6qJcx6FrXxPuNqppdgEBOd0xzkY9B0P41xOo+Itbv3aSfUJVxkhYj5YGe3HJ/Gqc07kbhEQPWqckr4AxgVi6kp7m0aUIK0UJJhIlj4wacwjwOTnHUUy4XZCqjnPAz1pQixhJH+Yg9D3qHZo0V7jSg4dS5K++Kf8A6TMwAZuemKle4bG8RADsQKQXE7ZATge2MVm2zSKSJ7W1aO4jklGVB5BNdjpMNpfyukjSIABtKDOa46NLl8FmIHqK39EuYtPgk89nyxyCDiuHFJtXW56WElZ2ex16eHLHG4XEh/CifSY3kAa8ZI1HRUqK2ayntleS8eMkZ27ulOljtlibyNTw5GMs1cNCvVpz+L8DtxFKnVhqr9jDv0S3YbbiQqxC9OTzVSTSoAG26lcJv5ICjn9Kdra3FrJbyRSLd4JZsDAFY0upai6eaVRVY9+tfU0qiqRUo7Hylam6cuWW5TurOF9Rkt4LmaVx3YYNVhpmpQXAli8zyccsSM1LFmW+Ad2WVjlnB7VbubOLySf7VlI9AcVsYXOfuW8y4MUkjl2J4J61Xext1Bke5AI/gz1p95bQqC8c8jPnA3d6gC26E/amaQ+xxTC5W3BZCVYBM9cVP5tsB+6VXb2Gagmlt2YCMFY896kjmeMH7PCxHrihEshKu90G27CSAMirv2dtxEl1t9dtVYRdz3Qdoyyg4JParM3nIHkcJgcnmmJjRZ2QHzO+fqaKp/aNxyX/AFooA/TnbRtqXbRt4r1Lng2IttLtqTb7UbaLhYj20YqTbRtoCxHijFSbaNtMLEe2jbUm2jbQFiPFGKl20bfSgLEWPajHtUm2jbQFiPHtSYqbb7Um2gLEe2jb9ak20bKLisR49qMVJtpdtAWIsCjFSbaNtAWI8UYqTb7UbfrRcLEe2jb9ak2GjZRcLEe0UhXPrUu2jbz0ouFjnNVuRZaVPd3V1OMMwRVkYYwfSuT8LX015DPf3l07KzNgs2ThTiofEfh6/wBQFzMvieZYld8xtGOOTnp75rnvD2ipq2mG0OoXYMUjAvGxUNz6A/5xX5pNJqSlPS/mfe8sVTVtzX1PW7u48WWzWRaNVYx7gex/zmu3uLtLO1trc3k7XDugb94cYyM15Vq2kW+g6lBaw6nOWkckyMd2049Px610ml+H7tZbbULvxNLcKJUwvlj5jnHrVU9HBRnp8xyjTcbtaWPU1QBQPQYp2Kk20ba/SbnwNiPaKNtSbaNtFwsR4ox7VJto20XCxHijHFS7aNtFwsRbaMexqXbRtouFiLHtRj2qXbRtouFiLFRTz29tA81zMkUaDczuQAo9T7Va2814j4x8GeLdf8ayCzuZNUs3/eJKzhIrXLFSgBPJXaMkDJ7jPUFLRaI9Z0/VrfU7iVLSOYxxqrCdkKxyZz9wnhhxnIyORzWhisbwnpWs6X4ftbLWZ7SSS3hWBBbK2Aq8DJJ+bjHYVvbaLjSutSLFGDUu2jbSHYiwaMVLto2igLEW00bal2ijAouFiErXyn8Yo3i+MOrmJMFvKb6/ukH9DX1htr56/aGubC51fR7e1u4TcQJN56I4ym7YVDAcjPJ561y4xJ09Tvy6TVXTqjwya2uXTeGXGexp/wBshgXaYZOODhq0ILWwaAedMS5HJxmquoWOmR27uJGJA44rwnKMpcrPpFCUY8yZnXGq6XMpWUSD35NZUuovNIyQyZQdOO1VZoUbc4LFRxn3p9lb7ssoyOma7rKlGyOFt1p3Zet1iSMhmJLcmn9WBigJI745qzbqioFjgLkc5A5FSk3BlwI9hPTPWuCc9T0YU9CjKLgoVkXCHgdsVWnIM6Rt0Hf0rRnhmZMu68EdKoTKGvFUjp3FODIlEin+eVE9Dip/uSr8gcY6envTHG67A9BVgSmObEab8gDpRJ7IqERlxcbIAZIcA1WW9cE+XGqj1xVi/d0KrcwsmeQCuKzDLG90NuQB2AqYRuthTdpF4T3b4IYgewqZYLlzyWBPfoKiW7lOAqY9c083FznrgH8ahp9EbRkjegeNlii84xkcEk5rTSwwTuuVbnrk1yunmT7aDLKUGPSt2D7RcMRBdsQBgnOK4asGnoztp17rUbf6TeSkm31BI0I5U81zM9vItx5C6gLhz2UkfpXWtbX5Uj7UDxxyKwJ9Gv45nvAsYIO7rXdgcQ17s5Kx5uOopvmindmZFY6hDMZEV5OMZ9KrXd9PGohkIUn1q4l3rcylII2H6VmXdlfLLuulYDqCcV6x5RBLHcSxqc4UHI7VDMPLblVLN1IPIq3BDdzJnzERPXHNTJp9uARPKGPbHWodWC0uUqcnrYzxaxbd7tjPUVIswjQ+Wxx9amFnbJKfMmYqeQuelHl2KNubJz2zml7ePQr2Muo5Z5E0wngbjzgdRVN288GJASScNx0q2JbaP7se4eh5pFuRGN0UOPwqfbvohqh5lA2siHGP0oq/9rnPJQn6mil7d9h+w8z9LowTEhPBwKdimWjGSxikJ5ZQanxXtRldXPnXG2gzbRtp+KXFO4rEe2jbUmKMUXFYj20bakxRigLEe2jbUmKMe1FwsR7aNtSYoxTuFiPbRtqTFLii4WIttG2pcUYouFiLbRt9qkxS4ouFiLbRt9qlxRgUXCxFto2+1S4oxRcLEW2jb7VLijFFwsRbTRtqXFJtouFivNNDbxeZNIqJnG5ulUpdc0iBd0uoQqPrmqfjPI8NBQQN08Y5+teMeK9Wggv4NOtFGWkVWlHUZNePjsxqYesqcIp3Vz0cJgo1oc0mbHie41yf7ZZacsHktK5EjTAbgSeo/Kszw/ca3o2grbQWyS3O5t7lgVOcHg9//r1talr1hpuk7ftEMtyV2nkfKRwfpWd4YubS3s3u7+4ABLMise/H4dDXyLneL9w+hTfLq9DFvLPVbudWlgBn8wFMyZGACcZz7V0Gm/2/Lq1iLxreC2jmQuBKCAAQc1nS6qur+JhOkipFGrD5Tx0J/pWnrniK0jsxplg8UjMu1mDDJ45FCnZxtEtubdrnr8Gr6XcRK8WoQPkA5DYzVyOSOZN8Tq65xkHNeReGr+0h8ORzXnlyTbAFU889s133gWX7R4VMpXaTcSZXPTnpX1eXZpPFVZU5RtY+fxmXxoU/aRd9bHRBaXb7U/FLivbueVYj20bfapMUYouFiPb7UbfapMUYouFiPafSjB9KkxRii4WI9tJt9qlxRii4WIttII1UYVQB6AVNijFFx2IttG2pce1GKVwsR7aNtPxRii4WGbf84pNtSYoxRcViPbSEVLimkUXHYzdZ1fT9A0SfVtUm8m1hALybS2MnA4GT1I6V8YeKNStdW8UanqaCQrdXUkyq/BUMxIB/A17x8dPGYsrGTwV9gMhu4Irk3AkxsAkyBtxz9z1FfPcUji53xwhVIwS44NeZjat3ZdD2suo8seZ7v8h8LhbZF8snj0qlrFwg0uRNpUsCBgVpG4OzaFj4+tUIbrbfyCURsCMgdu9eTFe9zWPbk/d5UziSku0nedvcGtbTottmcAk8Y4611Q0nU9Yj/wCJfo5mXH3gNoP0JIzWPFazRzfZvL8udXKsvoQcEV01KrlG7VjmoUUp2TuaFjaallJPs4RHGVY45pmo21wEDuMf7S9q2Y7v7BYRi5kZTgdRx9P0qCNLjW5za2itIpGc9P8APUV5XtJOXNbQ9nkhCFpPU5iS2EcoHmhznkVTGGvmzkEdK2L60FrdABiSMgj3FZEXz3ErY5HeuyErq5wTjZ2GQgtflmxkVds32XgDICjOOv4VVtf9fJK2DzXTeHtPiu0d7hAYwcjPSor1FBNs2w1J1HZEOsaOdTkikN1FGFXAG4E9q5670tNMQzNMk3QYWtLVlSG8aJdhyc8Htik1VdJPhS0mimU3LSkPGG5AGecdu351FHnsknoGI9mrtrUw1vORsgGPcZpTd3BxtUDHrUBmhR024xnnPerAuYtgCoPwGa6ZRXY44yGNNdOMhsEdxWhYyyR2jMZiGJ5GOaofanIISMgd8Cg3E0jrGEOGODmolC6tYuM+V3OiEOpMuVaU9+BUVyuqJASqSuTxjFSwPcpGvyjI9XqZp7sDiNf++64lPlleyOuUeaNjFuYr6JTM2I1IHINYN814xyS7gnjmt/VhcXDKjI+7HADcGs/zLW1j8u9jbcQDyN1e7QqOpBSZ4Vamqc3FGVAWVPnkKgdR6UPLCWB81j29adeXFs4PkRfIehx1qgu48YOPrUTgkzSFRtbF1mhBACliOeajMyhuIxmoeVHTrTSTnnaPxqEiuZkzXLAjhc+tNaeTGcgfhVdjznco/CpYIZ7o7LdJJTxkKucU+UTkxDcyE53Y/Cirg0DWdoxYzfjiiq5H2J513P0s0iQyaRET2G38qvgcVleHZN+lFSPuOR9e9a+K9SlK8EeFUj7zEwKMUuKMVpcjlExRj3pcUuKLhyjcUYp1GKLhyjcUbadRj2ouHKNx70u2loouHKJijFLijFFw5RMUYp2KKLhyjcUYp1GKdw5RuKMU7FFK4co3FGKdRTuLlG4oxTqKLhyjdopMU+sq+16ysLpreWOd3XGfLTd1GazqVo01zTdkXClKbtFXMX4h26XPg8W7SSRh7iP5o22nv3rwTxNoFppF7bXAuZZJTMo2O2SefevY/F/iuwvdKa0tSYriFlm23KlQRn2rwzxJdXV7rVtdXV1bs3nqAinn72eK8DHTdXEKVOXu2PcwdCpCj7y6noC+G/DsmmfbrvTEDbScuckn0H5VkaZ/ZdxbmX7MBPBMFt4lc7MHjJHTnJ9+tSXsXiDUlkhF1AtuCfkXc+PxAq/o+m6QujgTNE10JDnaGO4DnqBnPNYZNWjRrOVeelu/mjomk4+ZG2jFpJ7+4jtmXdta3QkY6cj8qm1bQvDemaQ14dNhWcLlVPOeO/pVaW2ltNXLRzws0iMixkMpAPOckc9KpahZ61dgXF/dW8kK8dGC49M4pZzVjVxClQmuWy2HS8yDw1oVvqtqLqa7uI1HONxwMele0fDhETwYY45DIi3EgVic5Gf/AK1eCaLf3s0RskubaCJM53kjoa9d+H/ibStN8Otp8krTTLIXdYEJC56VplsnSruVSVlbv6GWOozlQ0XU9NwKMVk2HiTTdR1FLK3EwmZSwDpt4HWtjFfSQqxmrwd0fPSpyg7SVhuKMU7FGKu5NhuKMU7FGKLhYbijFPxSYFK4WG4oxTsUYouFhuKMU7FGBRcLDcUYp2KMUXHyjcUmKfikxRcOUbijFPxSYouHKNx9aindIraSR3CgKTn8KnxxXKeP/CFx418MLo9vq76aPOEkkgQuJAAfkIyMjOD9VFJydtBxim9T5Q8Q+INf8V6wb/WLpZrkRhFcoqYQEkD5QB3PvWfZ2148BUyIOe9XNT02HTfEuo6Xc3DvJaTyW+8DAYoxXOOcZxnr3qp/oscBXzHJHTg14deTbsfT4eKSTWxDqEN3Z2ckrSIQBzj0xWF4ZisJdbkGpW8kyFcIEYrhvXr0wDUt5qZkD26wnJyAf61peFLk2U17DIFKXEahmK5wRnAHp1NbYaLiveOfFS5neJ634ZsXg0K2MfEflggntx0rymULJ40uVjGVN1Kf/HzXt2nq0WlCNlxGsZOenbNeHaMGfVlYjJIz+tRj3aBtlMb1fuLPiiOQsmwjYwzg/TrXo3wjsdkf2iWOP/j1kySPm5Yfn0xXmfiB5lvwHbKr9wHr1/8ArV22g+Gdal8A6jrEV2BbQwF2QNz93dxx6H/PFeVRcowi0rnp41Rk2m7XPPtejji1eUxvuG35s/wtk5H4Vz8JBhcg/N3+laWpbY5Jtv3W4B/Cs0DbZFhjkda6afwmE9xbTIgdhzXY6BEYNHJJ2gg/MenSuRtxttNuQd/FdraRxxeGSJHxkYBP1FcuMlpbuzvwCteXZHKX0SLftIZVOHyec55rVOj2etG1W4maIKhxswDk465HtWQqrLqChGJ5xg85969z8PeHNFNtNcSRb47O337UXJY4JxnHTitXGWijujirziviPC73QdOsUuXnuJg0IOzj5Sewzj6CsT7Vb5OFY/qK9C8R3WjSfDwnyZY7q4dWDvE2CcgkKxGDwD3rztliVQVdj+FdENV7xzSavoPkuYfJACpk1U+0KMfu8H154pXZSmN55PpUT4K4Lkv2yK0ikiG7hPqEyxjbK+4n+8ajj1K6P/LWTj3prKnmfvCePStW3sLKS2R9j5IyTmnJxitUJKUnozb0rUHi05GdDIx53Fc4ou76GTMktoCfXZVcyJbWoRFPHI5FVzcNdKQ+QO/1ritd36HYuV2jbUbDqlrbXjyy6dDcqVx5cgwM56/pUreItNU7l8L2Cn/Oe1UHgUPu38Hrmq74yT8pz2rqhUsrIylQX2jVn8Xv9nEVrotlDjoQM4rE1XWr3VESC5gtkCNuHlR7T0x60xgAc9DjoaqvzN17dRWym2YOnFbDNo28joKLS7vbNnazmaItjJXvj/8AXSzZAPHFRxkY9z2oi2tUTJdC22ua0xy19Nn6j/Ciq2w9zz9aKvnZnyLsfpV4XmR4biFSCVYNwfX/APVXQ185/s5a9cXHibVtP1C8muJpbdHhEjFiApO7n8Vr6N59K9CnpFI8aoveEopfwoq+YiwmKKWjmjmCwlLS80c0cwWEopeaTHtRzBYKKXBoxRzBYTAopcH0owfQ0cwcolLRg0UcwcoYo4oxRzRzBYMUYoxS0cwcomKKXB9KPwo5hcomKMUuD6UUcwconauD8Z6pp2ha2t1f3Kx+dFlFY9x3/n+Rrva4fxtY2l9rNkt7bxyxrE7fOOmCP8a8vN+WWGfN5HbgNKyPJb3W7fVr2+vfOV1EYVQvJ6nFeZanJNc+Ildwwj81QDtIHXt+tesalNZ2t5eR6Ki28aRctGB1BrynV9Umm10W6Sh189SAR1OQK8jB8rXuo+mm37Hsj1C48VaVpuiG0tryJrhs7jnk1F4c1LT9Pt2u7q5R3LMwGc5PH/16vppujLoBvtTsYPNYHA25yR2xWTpY015We7t91uS+Nq9O4PH41w0KNOrJw1R4eY476nQ9py31S7DP7Vg1TxOLu5lURIDjPAOO3P5VY8R+K9Nvrb+zNOu4fLIx8p/ziqNkIp/EIitYEaElhyOq+9bPiOw0LTNMPlWVv9tIyMKDis5xpRmoq+hrgMY8VTjVcbeW555pheX7RApA8s/K+Dyc13fhi+0rQ4JLu8vFBbIwTwSOnH4n8q4/SNVntEufLYl26jso/Ku08KWyapEW1S1ikQEtukHPGP6fzruxLjyvm2PYrX9jr5HZfDfUW8QeN7rUUmRo7eErtA/vEf4V61ivNvhwNOTxJqkOmQJHCkSD5VwCcn/CvSh9K9/K2lh48p8vjtarExRilwfQ0YPpXocxycoUYpefQ0c+lFxcomOKMUvNGDRcfKJijFLz6Uc+lFxcomKMUvPpRzRcfKNxRil5o59KLhyiYpMCnYPoaT8KOYLCYFFL+FFHMKwlBFL26V5p8ZYNbt/CcfiDSddu9OFgdssNuxX7QJHRRkgjG3t16npUynZXLhT5pKJ5j8Z7DT9P+KZNpYQr51nHLKI0C7nLvljjqx4yTzXET6Vqa2KXT+Hb5YJVzHM0LbZARkbTjB454ov73U9Qn+03t9Pcy42iSZy7Y64yTnua9B8RXHiWw8BeFIW19Luzu7ZHjtRCq+QAox8w5OAwXn+teUqaxFRu9j2ateWCpR0v0PDLzTruC7aWXTpoo92dzRkAZPTOK9c+H3hj4fXnhG0udX8U6faalKH8y1kdQ6tvIUc+oxj2xVLxhblPh+8kuC+9GyPXcP8AE1wPhe1W98YWMZ6edv49VBYfyroUvYzstTCdNYqnrp6HsOtSyr4Q1K4hkMZjtpGAB2lflOOleReHVK37MFHy9OK9K8aO9v4IvVR/vhUP0ZgpFee+HEyJX6kZArhzKd4s9XJYWkXPHmj6LYazbf2frVtqLOoJNuQQDu5DYJ7c10i+KtKi+E19osHnRXUhRR1AYfIGPHqARXBBTceKYYpFUhpQpXoOor0Xxdpelaf8KrK5t7V455boruBJBX5j64/hrncpS1jpp+BdSEYNRm29Txm/b9yxHILEj25qtKoWyTirF18sUcRHcVFcjbtj6rnitY7IqS1ZLDGpSGMgjJHPvXY3MaDQfs7tjK8e/H/165W3j8y9hgHTIIrqNekht9MhVmYMoyMDqeP8K4cS25Rielhfdpykc3p5jh1tWWMOqyDOR2z0r12y8diDw5qaxWLR3BUhJgM7BtHBBH1/OvNfBUFveeK4/tEbyW/UgLu5yOvtgn8cV6trsGk6f4QjighnWW5uUG14tqbN/ODjB7Z571rUU0rxfkeZVlBySkrnkfizUjqXhjTtLS18nyG3g5zuwCPy5/l6Vz2i+GbnWtT+wiZYMI0jOw3YAx2H1Fd18REtP7R0y3to/JkjhZmTGOCQB/6Caz/BCiOXWtWduLOzIK465yf/AGSurDt8yizGrGKpuaPPnsAsrKZgcEjPrirNnooumIW7RNvduajj025lUkH6/NV+x09oo2Em8MT03VVSdloyacE3qMfwqzvuF/DjPWr66OscQ3XEOFHPPWg2yhWOZAFHPNV5JbXySVkYkf7Vc7nOXX8DpVOEdUVWCXF7HZxIC7uI1bPBJOK6i2+GPiWUfL9kTJzzITgflWN4SgW98cWUbxeYisWYYzgAHn88V9B22FgC4AUk5x19q6YpJWMbu90ePy/CzVAimTVbcEnGAhNVX+Ft8ilm1iEAcf6o8/rXscsOEZOGK8Ak9KzLmNT8rEHuADXTThHsY1Kku55DP8Nr1ZcNqkBPbMZ/xriry0Fnqs1msyzeU2N6jANe+Xg26dLMFQtGpJZvavBJ3FxeT3WNpkkZ8emTnFVViorQypylJu5XEbTSxwL96Rgoz6k10qfD7UDGHe+iQEZ+7k/zrM0G3F54ntYWGVDZOO3ofzxXrckaj5XYMR0CmtsNSU07nPiarg0onnn/AAr2ccPqaA/7n/16K75NhQbk3EcZors+rQ7HF9aqdz688MfCzwt4P1f+0tC0aW2uDG0W9p2k+U9Qck+grsPs0p6og+gao5LnUoVAeM5Poc00XmqHpbSH8K4/eNHy9Sx5BQZkK9euCP6U0iHHDR59yf8ACo1uNUYHNtJ+VNabVSflt5KNQ0HSbAmQyHHZT1/SmxncfmJUeuVoEurHrBJTfIuLiZTcxuMd8E5qkyWiwqxA5MoPscVFJLbYIEoUg4OFz/WplWFSQ7Rr9YhSqbZTkSxD6Rio5iuQreba4/1hP/AacJ7TrtJx6Airiz24I/fAj02DmiS7ijiaRHVtozjbRzj5PMqG4t8fKjfkaj88b8mPK+xIqVtZO0lEz+FR/wBtTZ/1X/jtWr9iHy9yYSWzgZYD8xQTBg7XU/UmojqkjHCp7/dpjvc3ShTbsV6g4pJPqNtdCYfOcoqsM8kFj/SlYyIdv2Vn9CMiqv2S9xiJHQdwFqQWOptyNw+v/wCunt1JV30LUMZc823l/WpWhiUEsFH4n/CqBsdTA5Y/mP8AGoZDMcpMxPtQk29GO6itUaPlW7jOYz/wM0xoI9+A8IHuxNZuxff86QqpPOfzqlB9yOddjUNvbgfNKg+hNRtJawnDOD6HGc/rVBlVgM5OPegAAYH6nNPkfVhzroi99rtApO/2+7/9eovMLviDDg/7HT2quGAOSAalXUrpV2JGFX/ZwMUcrWwcye+hxcni/WJS5t7WyUISCWLdjXAeJvE994hmBkguYmgLQ77c4jcZ59zzVjVtU1ERyWtnZMgLElzIoJz7Zrk0l1YWxsrNCuybzGw68A+/c18w8TXqOUaj0+R7+EpUYy5miO5Syt5buBYdVfcB9zkn9MivPL2Czt9QjZYbhZBMuXbJGM969D1CfXInaWMy+c5wpd0x0z/Q1wM9vqv9qR/a5VaMyqSoYHPNbYd+n4HTialNRtF/mehv4X1TV7Zp08QzLB94RlRgev45zVay0STVBJaQatIkkTldwXrjj/P/ANerF9rurLYHTbDQL7YDgsq8EHoPy/LFGj6jd6ZYNLb6PdXMzOwYKBuBOOv6/nXmXqq+34HFUowqw5aiuiJNDl0fW0tZdXZppAfnC8DI/Tv/AJFLqfhXUraFtTvNflmRf4SnLdqj0271GTxAb/UNKu/MAJRJEwT78+/9aNc1nWdUnWOTRr62gHQFcD/CkvaXW34FUqUKVow0RiaFZ2ha9nkS6z1yp68n8q3be5kWwZIoNQQBjlsYDA9R79BWHoa60HmaJiInwFAdc4z3zW9OfEMtt9ns1xGpzl2X739e1d8pa2dvwO+M6Tjq/wAzo/CHiRPC/iOeG0spma6AXddMcDAzj8a9Dk8f6nAYfN0uyxJIqAiRs8nHSvG7Y6qutWc98pmkjJZlLr8xxjtwOtbnmajqGu2s9xBsRZkKgSj+96CqhiK0JxjB+78jz8VTpSnddj6B+04J/d59hjipxFI4BKRr7FwKz8ntVuLTJ51D/aAM+p5r6OdkeHC76FlLZMHeq/8AAZM00S2TdGUY65FTw6MqL+8lMjdc88VI2lQFeI1J98/41j7Rdzf2b7FTNpj/AFsf5GkkD7wIod49cYH61MdIBBxDEOOCCarvpOofwzLj0BqlJdyXF9iTyZGAzaZ+jgUjo0eCbKQ/Q5pkVhqUbhm+cemev61MY74f8ubfg/8A9ehy8wUfIRVZxkWT/jxTjA5Xi1IPuB/jVWVtQjl3CJ1jBBIwT9aVdYI+/GB9Rih83QPd6loWxxloMd+MD+tMaMA/LBn33j/GojrcYP8Aq1ofW1GMKORS98fudxGhcKSFbP8AvioWWZjgRycfjV1LkzYkFyI8j7uM4qUM5H/H8o/4DTVRoTpp7FGO1kfJbC+xBp/2QBuTuHsDV0O4/wCX1T/wGmthxh7uM+ny9KXtWNUkissdvt+/j/gVUdZ0DSdd0aTTNSP2i2kxviLkBsEEdMdwKmm0+NVLrchs9uRUQssj/XRj/gRq9GtyNU9jkX+Dfw6lUhtFdT6rdSD/ANnryb4j+HdM8L/EC0sLEOLV7VWijL7iuCRjP4Z/P2r6I+w+k0Z+jGvnzxVcXur/ABHnh1FIkktpWgjVc/6sElSevJGD/Qc5cIRV2iK1ScuVPv1OQ+IF27eFbeMrtEkqg47jBP8ASuX+H1i03jCGXIBiR5frxj/2auk+JUUkFjYW7FCshdxj/ZAH/s1U/hfYzya9cXEMJfZbFTjnBLDH8q4qjbqJHsUoqOHcjV8YSQ6jpzaXHdrC5ZWkBXcQByPxyBWLo2iWEOmOya5CJOu14iv16nt7VreNJLSK5NncwmK82b1IHPU4GfTP+eeOfj023kszPBPtRCBICTn3x+H9PWuiphadVe+fPwzXF4epy0Zfh9/3Igg0CVr0XttcK75Mih0xyD6g9a2fHkHiSz8N6fpWrSCKNImuFhGM5xjOR35NZduLR9UEBv5rePgKUPzdO3XH/wBet74wazBqur2K2lz50cVqingjnccjn2rgxdCnTaUXr2PXyvF4nEJSraq7s7dDyScbpIVcA981ej8P6hfSJKkaxxZAVpSV3fT/ABqIxGfWYoEj3M52qo9Sfeuw8m/RrS1uFCNBGAYwwIyB/PFGGp+0evY6s0xUsNC8LXb6mPF4ZvbG/WeZoJEjwT5TEkA9+g9Kt6lbXWoypa2llLPInJK9ACD1PQfjUq3cv22YhwVY7SPXJ4H4AZrVvLu7t9O+y2sFza3UjAs5jYBscfe7cAH8KmvhI/WYwT6CwWa13l0qs43lfTzMvQtE1/Qrw6itiFhZSPmcHnGeADntXS694h1e88PaPp11ZMktrIGQheZAB35OecVhPc3xntLC2ik82RliWNThndjgDJ47j25ruvEN3JY+MrG0TQ7sLb2Zk8oMpb5m+9kt/siljMG6fK4vRnNl+ZzxLkqkEnE8g8U6lLq3imSaWJoJIoxEUbtyT/7NVnRre6Hwy1yfT7eSW4uJRb7EBO5cDPA9AzVQ1++GoeJNRvTbfZiZdvlEj5dvy84+n/669O8AWQh+HlpJ5PlvOzyOT1OWOD+W2qwkbza7HpYp2przPF7fSNaiiJksblcnPzRMMfpSK8hX/Wp6V77rkttpvhq81G5GI44yGbPrwB+ZAr51jiMcOWz9adekovcmg3JbFuZ5/s7nzU4HI3c1SiX90FIz3qvHG7XODnA4+taATy4xu7DtWbXLobJXOq+GNg9x4ruLmJQwhiwVx/eP/wBjXtlkjpbvuz04JHSvO/hBp6Np1/fFW8zzBHweowD/ADJr1gQMbfcWI2nAUCtFuQzDnRGSQRgRgDByMc1kTlDbqJCME/XNdBqNskUTkM/zD04zXL3EOCTj8a6abOeojA8Vzi28I3s6SCE+WdmDjJxxXiGPk6da9S+Is7x+HI7YEkSyhfpjn+leYldi9OlKtK7JpRsrm34KhZvEj3CfdjjwR6Z//VXpjAsinIx3GOTXHfD21RbW6vXGGLbR7j/9ea7RvMEpBUAt0A6AV6OFVoHnYt3mVxyPkUAfWigo6ErhT3znrRXXc4rH3c2qqWAVMn0AqWO+mk5+zyY9dpqt/wAJBppvpLNLq2a4jYI8KyKXRipYAr1BKgkewJp8GuW1y7LC4facFgDjO4gjPTIKkEdR36ivGt5HpfMvrNORkW5x7kVIDKRnao/GoBexActz7Uv26HHJqLPsWWBuxzijB9RVf7dCehqN9RjQdqLMLostGW/iFU5tJiuJRJLNJu/2TgUn9qJ7Uf2ontVLmWxL5XuKNFsQvIkP1an/ANk2Q4COP+BGmHU0IyCKhfU/Rvyp++xe4iU6Paf3pB+Ipp0qyXrLJ+YqlJqhz97FU7jUm25DE1olN9TN+zXQ3VstNHUZ+rGrCQ2uPkHA/wBo1yJ1J/7xqxHqjC3GG5zRKnLqwjUh0R1W2LHX/wAeo2xev/j1ct/aknqakj1NySMt0qfZSK9rE6Jnt0HJP51DI1jKm2Qbh6E1z11fSOnyBifpVT7Xcf3W/KqjRe5Mqy2Om+zaYW4X8AahntrFY22bgccHdWAl5MJASGqdriVzycVapzvuQ5wa2FJpN3vTCaTdXTY5iTd70hbimbqTJpAeVeIdUstF1G+tSVe4VzsyvAB+b+uK5Pwk7Pq+pajPbTPE7/8ALOJiCeuP64ru9aWxOu6lPdwW5jSX7zLyTgVZ+GzxXFvqk6RIqfaAqADHGK+Uo4aFevOlte57Lr+zpXt2PPNbj1bVdTSRdNu0hTcFxCw/hPt7fpXNa7puqzJFBYaReldw+ZYWyCD16f54r6kGB0A/AUhVG+8in6ivWp5TGFrS2OOeMcmtNjxS01mDSvDMSyzbrzbjy5OCp9GB6HNVdBuY7eae9u7kQo7swUtgZ4PX8a9rbTNMf7+n2rfWJa8j+LukxNqelw20CQw7JHYIuB/DzxXDXyeNKEpuX4G0Mape7Yy4dWGr+M47mORUhhyM5zjjPNWPE+sJc2h0mwYzSSEAlDlic9qd8G7Ozl8S6tC0aTRRxRja4yMktzz9K9nGnacCMWFqD2PlL/hToZNGpGNTm/Ac8Yoyty7HhOkWt9p2jeXBpN3JcsMP+4b+eK29Asryw0x2vLG6kdnJEQiLZP5e9eygAdFA/Cno+yQN6GuieSwd7yMljntY+dr6W8bxxaX2oWk1pArGPfJEUA68cjr/APXrqtMvIde8babo9gVWNpgd/bj5ufyrsviHci7XTkKI+JjwRnjAH9a5/TLuxsfG2l29vHEs3nfMVHT5TxXm1MOqWIhT9DsVZVI3sez22m3EFwJS8Rx2zV/N32aL865sas/941v20sLwruGTjOa9+opbyOGm47REnuryBdzIGHcrziplu5doJgkP/ATU6xxfwqKkHtWd12NUn3KwupSQBbvz6ipVknJ+aHH41Jn3pam47EZZyP8AVH86ryOykjMqH16gVcpOKLhYwzrJT5SwJzimPq0cgw6Iw9CBWzJaWshJeCNiTknHWov7M0/P/Hqn61qpR7GbhPuYVzLFLseKNUyOQoqvkegrp/sFkB/x7pUb6VYuOIih9VbFaxrxSsZSoNu5zLKxOVkINNb7QPuyAj3rel0JDzDOy+zjNU5dHvU+6Ek/3W/xq1Ug+pm6U0Zmbn++v50Zuv74+uaupZyicLcRui9ziriafZN1lk/CnKcUKNOTMpGm2AO3SoyspOfN/St9dJsW/wCWsv5ipU0ezVgwLkj1NR7aBfsZnOL5sfz7yQB6V4hqz2uu/Ea51rT5t1vIVRWZCocAAbsHn9PXtzX08IURcE/KOoOMV8zwy+T8S9esl2tEL6Tywf4gWY/pkURq3TsiZ0bTipO5xHxWy+q2NqV5hgZx2+8f/sa3Pg3YuDqku1grLGqtjjI3Ej9VrF+J0scvjgLG4by7eND7HLH+orZ8DePvDnhTRLvR9ZaWKZ7gSrKkJZMbFGODnPHpXmR56lZuKvY9+tKnh8IlN7/53KHxQlii1aGNYV3LG25hjndx/wCy/wAq5GOaKztTYPaqgmUyeYwy/fqfT2rq9Zbwj4tubjUl8VraTbj5VvcAKNo5A57k+9DeEEudKjvrHUbS9uGIjiZJCQAecEc44B/OvRdaKSUvyZ8hLndRzh3vo+y29WYfhyzsNU1qys70FJ1kjRVJwXTPp69c4/8A1UfiLp9jYePbm00928qMoPLLElQUB79ua6zTtA1TSNdt9SjeB2tnEvzDlyB356Anp/8ArPGeKJ9R1TxndanqEKJNO7bhGMLwMDv1wK8rF14TlJwXzPo8nptcsZSXpf7l8jlLYP8A2yZY+GQh1OM4I5z+lbcF3qGpOypBdTzRH/SJUTIVenOPb+tVrO3V5pjgZGefTrXffDi0u9Ma6vIJLdvtCr5nmrnyxlsdCOuT+VVgKsvbWjsdme4WE8NaVrt6HMeF/COo6zr8rW09uC6lwZmK4UYXnA9xV3WbzWINRv8ATL6GKS5sigD2YZlORnr9Djnvmu5WzsItCS206bzLudz/AKRsKtG+MbcgdAQTntiuVv1k01bq3inIv2fbdG5Il3JjII/8d/DPpXf7JRrc6PIrSk8GqVaysmlp+N+ia6GFa2Gr3K2Wo6fIRIJMs+/GMMMDOc9V6j1rU1PVPEn9pzXkolM8MQt2ldi20DnGSPU1e+GEFzd+Pks7eZDHAjzurNgE8KMD1+Yfh9Kta/PqDaX4ouI4bZoZnm2zeaQyquVyBj2yOR2rjzCm5Vk3IvJJJ4dKMLJfj5njTytPFLcTne8jM7t3Yk5J/WvevDUTW/hHT7Wc7WitkQjHQhRmvDY7Y3M1vZIFEk8ixr6ZJx/WvoO3tNxVSuAoGaMJL4meti43cUcl8VpBD8O12xRlZ7lIhnqvDNkeh+XH4+9eKSxYtcE4I6Zr174v71t9I05W/dsZJHT6bQp/9Cry69j8u2I/z0rKvUvNI6cNR/d3MW2jbfu5PzdqvvGGhJPUdMUlhAxAYN05Aq1OmItvB74FZzn71i409D2f4W2c1v4BhfyjmRy+7HUEkjmvRFhh2htxAK8jI61l+F9Fk07wZYWLuCViUDAxkYrbNkcdDj1rZyszmtdGNrEUhtl+QqueM1yd3FgkV6JNbnyPnXzGPKjNc9f23mRj92p2H5s/yram7mFRHgfxLmzqVnarJ91WZl9CcYP864KcEKcHpwa7L4hzCf4hXcaxhVgCxcdDgZz/AOPVx9yMR9cZNEpXkEY2ieo+C7XyPCUCMAfMHmZx2PP9a15UZpCR90Hqeprz3TviEbSOOI6WqwxjAEb/AP1q0X+INtIQxtJcE5xxXpU68IpK55dWhOTbsdJc6tDZXBh2sO/AFFefar4oa9v/ADrWOKNNoXa4yc5PpRWUsTq7FRw2mqPu++07Uk0i4tfDl6ukXU5jdr+SI3TkqgQ5VzydqINxJ78Z5qbQrC70m3f7Vc/a7yd/MnuVhEQc4xwgyFBOWI/vM54zitC2l86zilIwXQNj0yKmz710qmjhc5bD3vmBAyc03+0G/vGmkKTyoJpNsf8AdX8qPZoOdkq37bvvUkl3I4IXcaYAgPCgfhS5oVNBzsZ58+Put+VHnTejVJn60ZquRC5mJHPNjGGpxaVurAfSkzRmkoIOZi7AfvMTTgFHRRTM0Z96q1hXNSxs7eePzJ2IGei8VqxRabFgrbpkd2GTXPJdGG2wDTPt5/vVzTjKT3OiEoxWx1gnt84WNfwAqcFMcqo9q5CC/JnXnjNXm1IhyM1i6TRtGqmdAVgYcqhH0qsdO09jkxLn2NY39pH+9R/aRx96koSWzBzi9zXOmad18r/x41m6naW0EG+AFSD0zT4r7dETuqleXXmRFc81pT5+ZXZE+Xl0RT3Um6mZozXacY/dSZpuaTdQBz+oeC9G1O4lmuXvN0rbmEcxUZ/yBV7Q9A0/w9bSW+nCUI5BIkbdzWluozURowi+ZRVy3Uk1yt6D80ZpmaM1pYgfmvJfi7b3N5q2mwW141sfKfLAZyMj/P4V6sTXl/xSNyNWsGtYkkcwuDlwMDIrjx91RdjWg/fRR+Dmmvpev6rE9x55aFGLYA7kV7FmvJPhJHdxa1qzXaqGaOPGDkgZNerg08Fd0Vcdd++yTPNGaZmjNddjEo6potlq6xrdCQbCSvlttOeO/wCFZln4H0Ky1aLUoRcm4iOVLzFh0x0NdDmjdWbowb5mlcpVJJWTF8qP+6KtwXjRsFJIx0qqnzOq+pxXTw6ZYNEqtFuOOSTUVpRjuaUotvQhttQ6ZNaUVyjjrUa6bZL0g/U1KttAvRP1rhk4vY7IqS3JgQRwaKQKq9BS1JQUUUZFAxNy5+8KNy/3qR0Rx8w/LrVOa0mwWglB9mppXEy7vXH3hRuU5wRWDPcXNsf36Mvv602HUSW61fs2R7RHQ5o71mxX4IHNWku0brUOLKUkyxSYHpTRIp70Sb2gcRMBIVO0nsccUhj+K80+LHxLu/h8NKWx0+K8kvDJkPIVCBNvp3O4Y+h69vPNRuvGMfj2+0SXXZUl85gFV2VefmAAzxwRxz09q5H4geGfFDW0Oo31/wDahC+1UeQsTuI6Z6dBn/8AVnaNOzXMc1Sspwl7N3aOmuvjrrGpaM1pJAbQt8kkluRvORz83GDz1ABHbFcEut2ej6ot/YwzLFEQXjJBz7DJ96wo9L1iGFRcabMm+RQpcYDEjgAng9KratYeJLy3aCLTXYI2SykZH60VFGKWvrqefQ9vOo30XkTeItXh1bxLc36xsomKMELcjCAY/SsDVZI7jUZN8hCgjoMbhjGR7dahmttXs7xDeWM8YzkZXPbFeqaZ4A07VvDun6tfNFPC8CymIZRiNucFgc9e3+Ry4ZxhUlLufQZjTnXw8Ip6r/I8i8pBOZ1lGznj1rZ0vzJ9OiKqV3Pk47Dmui8W+B/D2k6ZNf21/cR4yRE7AoBgnAGM+3WsXR4DLp8c8QBiTO0gkbsda9KlVhfc+Vx2Cr8nw31NzU7y2tJGhUOSYz5zjsT0/Q5/GuZ84JFHAuWyS47knpWpdafc3sxiDqpfBLSSY9vSuv0f4eaZe27N9uuEeKIyISA285z6c/5+tcOKpPkave56mTxVKoqkoctkcHY+J7XQ7+7U6DaXsRYKBcDPI64PPfPbsK3dK8daEsd1Jf6E6WjNteK3fJA6gAZUYBNcHqbONRuYZ7ZonEjZWRcEYY9jVJntBIrRsy8YKjv9a6VSjFcyic1TFVZT96T7+h6lp/ivwhJp8yzXd1YSqrGOPyiU3c4HGcZ9aVl0PUbddUi8QW8ErRYEUi4Lk9Rkng8D/CvJxIs0LCT5WVfvdPatmJAbSxgYswYbqcKFpNRk1b5nHi8XUlBKqrp7/n/wTvrOy0XRbia6i1W2LPgBlkUsAOn0z3+lch4knMtldW1nqXnxvIZWTf23BuBn1qO4he3cSO+47juHTjn/AOsa5xpFPnspwWOw8+//ANauB0YyTk5N+tv8j18BjKqkoKK1sjc8I2n9oeNNItHJz5vmDb6qC4/lX0TY6fIWH7tjz6V4j8KYFufiVCX629u8iEevA/kTX0jpyvJGVc7SwzwM/gayoq1M+irPmqHgXxbEcnxIit43P+j2kcci+hJZ+fwYV51q0BSB2B7cD6133jq7XU/itrl4ARsnNuVPrGBGf/QK4jWyPNVU5+YCvOlNuvY9unSUaC9CnYxKqYxgYFXrDTzc+IbG2Yb1kmRWA/u55/TNLaJ+7O7qTnNb/hCIzfEGyKrkRMXI/DH/ALMKITvUInBRg2fSUdoUjt4UAMaJhRnPtVj7LuGMdqt+H4C1ikmVkdxvyfTGMVuGJXKsYlIHAz1rsseTfoctcQKLYjBG0dQOTXLalCIYJZJ1AUKWIU56c13t95cTkDjIwfauN1pUazugFyGGAGreDM5nyPq8xu/EGoXDP5m+dyHznIBOOfpisG5G59rZXPGT2r0nxR4JtdCt5LiC/wB0Y6hxz9K8/uLZnmDIwYZ6jtUpuMtTR2cfdKJtFC7fNU47461C1s4baCPzq7JBKBjLdOtQC3nkcosbO2M4Ck8VpFt9Tmkkis1rNu4B/A0Va+yXq8NazA/7pFFaXZnZH6geGruy1Twbpmo/ZUHn26PhwCeg5/Srs0Vm8ZAiQfQVznwumtNR+EWiSRs58q3EDHpynB/wrqntbfPBI7da0hLRM5Jx1aOUnUR3DovQHio81b1OMRXnynIIqlnivUhqkzzZ6NodmjNNyTTlV2+6rHPoKqxNxc0Zq7b6PfXGD5flqe78VrW/h63TBuJGkPoOBWM60I9TWNKcuhzyK8jBUVmJ7AZq9Ho1/Im7yguezHFdPDbwW67YYlQewqWueWKf2UdEcMvtM5j+wr/0T8Wo/sG+/wCmf/fVdPRUfWZlfV4HLP4fvnXGUH/Aqj/4Rq9zyy/99V11IQDR9YkH1eJws1jJaT7ZCQf0quzyFj8p/Ku4udNtbpgZVYkehqv/AGHYf3WI+tbLERa13Mnh5X0ON3Sn+FqN0vo1dl/YVh12v/31R/YVhnhG/On7emL6vM5eCSXbsCtk8AVoJo2oSoHKAZGcM2CK6C3060tW3xRDf/ePWrdZSxFn7qNI0NPeZy/9g357Rj/gVH9g33/TP/vquoopfWZlfVoHL/2Dff8ATP8A76pp0K//ALqf99CuqprsFFH1mYvq8DhZY3hlaKQFWU4Ipmfer2tMv9qsR3AJrN3e9ehD3opnBNcsmiTNGaiyKN1Vyk3JM15j8T722s9Y0+W7dFQRPt3dzkf5/CvS91ecfEa0gu9Z04XQUxCN2O76j/E/nXFmKSoSub4bWoil8JdSTUdd1d0xtEaAY+p/z+NesZry34ZmzHiPVFsoljjSFFIUYydx/wA/jXp24U8Ak6EbDxWlRkmaM1Fu96XNdnKc9yTdRuqPNGaOULkyNiRT7iuitbz5R81cxu96sQXJXIJ5xXPXp3N6NTlOk/tD/ao/tH/armGvDuPNJ9sPXP61h7A39udR/aH+1R/aH+1XL/bDnNKb1vXFHsA9udP/AGj/ALVH9o/7Vcv9sPrR9tJx83Wj2Ae3Oo/tD/ao/tD/AGq5f7Ye55o+2N6mj2Ae3OnkuxNZyKQHBXoa5RZ2SQkggZ4Jq/b3mY2yeoqhuz1rWjS3RlVqXsy1He+9XI70gjDcVjFB/CdppN8iHpx6iqlRJjWOmjv/AFNeRXvxX1rSfGt8xP2yCJ2jSzMm1MjAyDgn14Pr7V3aXYAyTwK8H1mwnj8T3t7LFL5Mk8gWRlwpbcTgN0zXHWjyNHo4a1SMrvY1rnxDf3vj2TxK+nASu+/ykckD5duM4q/rGrXPiq2itpNPNsIpNzbWyW4PbHv+lc3psskVkZUZsu5yMiup0Nt0zSvIVfG75fWnOTsZUaEIN8vVmX428QXEHw7j0d7HyVDxok/IO5SGGOOvymvO9H1PUorzyEvpE8w7mJ+Yk575r03XZLbWpLW2vJo2WOXzBFKAd5wR09s1wPjfSh4Va31u1RDZTuIvKVs4Y/MCPY7T9OK4cRSnOLkj06FSNJ8jDWVmu1zLdb3/AAz/ACrnLfx94h0i1/stBDcWsQ8tAy4IXGNoI/mc/jWTc+NDJujFqRjrjt+tYj3L3MrzRvhm/g9K5aFKpTXvHVWqwqaI39Y8Xx6xpD2l0ksb5AjHBAGQTk9e3pV7wrqthFpAtbi4TKs2Fzzyc98Zrhnlk3YmiUjtTGELkFMr6A12xm4u5wTpqS5Voe02a6bJcRlJ0QZz8/H6mu1s2tRbsJRmPZhSG6jGeDXi2jTw2thBbtFkHOWzyxJrtrG+gtNO8qO3my3JKt1pV8XT5dxUsHVbaSOQsLSx8YeOobOYGGGcviZScxLhiCSevYc+tdBqvwksreUNYa0dxyCZIw2D+GPeuYudXi8K66l9pNkkbMrI6zEnK8dMHg8VvW3xbtrmOKG/sPJYAl5YjlR17flV4bEycE3IjF4Cm56QOX1DwJqtlJ9+G7QHkRnDY9Sp6fmadbaXfFFdrS4RYxgMVJA9+OMV3Mfizw/qHyi9iQyDGJsKR/hTbi6istMlvIEjni6Da4IbJx+P/wBau1V2k3oeNWypVmoxbXY861OdysiGYsRwcZyPWotL8O3OqaZcT25lYxlRGoQtuPccA4OMdfWuav5WudQuJkLlWmdlOegJOK948JaPHpmixCOUkOcgsckngf0rm9op3SVjsw2WTw1pOV7FH4R6Xc2fiDUprq1KlFWJWI7gncvPfpXvmmDawduWwTt7AVw9jmDzHQn5+57Vp6xrU1h8PdXvhcLFKtjKEO7BDFCFwfXcRWMocsbI9em3KXvbnz5LfSalql/qUiqsl1M8zKBwCzFj/OucviW1BUYY2DJrStbjFs28gHGTnjtWLLOJNTfOWYDArxKabqSZ9PUklBJGvED9mG0fNium+HMQbxRNMc+ZGgCr67j0/QVyyyxrDnOMLXp/wbW3W3u7maNC7ybAWGcjA/qDWmHXvNnLiZWp2R7/AKOFOlxmMbSABgdBmtJjHHGd5HB4x2rMsryJYBhcIeQQOpqw9wDaGPPzHruHSu48kzNUfIKBc5+YAdTXB+MtbtdH0n7Re3KxI52DjJ/Cuyv7lTbsUkXK8Zx1rwf44akippmnbjuctOWBznA2/wDs1XdxV0EYqUrM5Dxr4hsNY0d7Ox3SO7A7yMdDnvXmklvOhJUNxV6VnViQ/wBCw6VBLHfxwid4JQjDhyCA30pKUnqypRjHRGe7zrzkkV1fgWFrjU5ppOiKAp7H1H8q5W5lZl2sWA9OK7zwBblNEkn6iSQkZ6jHH9K68PG8locOIlaLOoe0tpH3PChPuKKsBgBjFFelyrseZzPufT2pfGLRNORotNsYwvOWJCDPYgY5/EV59qXxs8QvI5s7pFJ6CKIYH55rhNA8D+K/FLCXTdLuJoSR+/l+VMZxkZ+8B325r1bQP2ep2VX8Rav5Y5BhswOD2IY5yPwBr5+MKktZS/Q9mUqUNEl+Ze+Hup/EnxZfWusXzQyaKjsX3KiNPjcNowOMMBnOOOmea9o+x2v/ADwT8qpeH9A0/wAM6FFpGlxtHbRklVZi2CTk8nnrzzWpXbC8Va5wzak72Ifstt/zwT8qckEKEFIkUjuFFSUVV2TZB2o/GiikAUUdqKB3FopKWgQUlFLQAUUUUAFFFFABRRRQAUUUhOBQAhOBVK5m2qeammlAU4rFvrkKpJNaQjdkTlZGTqcm+9JzniqOaJZTJKXPeo91evCPLFI8ic7tskzRmo80Zq7E3JM15h8V9zXmmAE8o4OCR6V6Xu9K84+KEKzSWBZ3QAMMr1rGuk4O5th376sV/hKAuo6phcfKnIOc8mvU91eZfDCFIL6/EbMymNSd3rmvSc0YdJQSQYhvndyTNGaZnijNbGNx+aM0zNGaAuPzQT2pmaTNFg5hDGc53/pR5Z/v/pS5o3VPKh8wnlt/fo8tv79LuozT5UHMJ5Z/v/pR5bH+Ol3UbqXKg5hPKOPv/pR5bf36XdRmjlQcw+Pcgxu60uTTN1Ju96aikHMSZozUe6jdRYVxXCOCGUHPBrxT4h32tWfiGW0uI5V0pZQ9ttjAXdtx97HX73HpXtW6oZ4Le5jKXEKSqRjDjNZVaKqKxvQxHspXPm6y8QSJIY0cRIo6tznNTHxTJaRsYrhmbHXJ617Zf+CfDt4yv/ZduGBzjaAPyrMn8EaUqn/iR2WMdRjGPy4rjnTcN9juWJjPZanj13q6ToDNOZMjlVWrN5p+na18MdSvtQvblWtNz24eY43heBtJxyTjp3r1A+FNHtYw66NZ8AnKsB/SvL/iJrGnDRLvR7K2jSUypllA4AIOB+VcTUYu52Qm6iaijx8x5dj6HFaNktoLhhPE3A42nFVIgd4yQAW5NbaQRJB5gX950zmuatOysdtCF9R0dlpt1ew2yROryusYLc4ycevvXsHxMk0u8+BJvr6xt0vklhgtJGRd6/Ou7a3XlFOcdcVzegeELzUPC1tq1rLErJljvHIK5zn8q5n4j3Wvw6ZY6ZqszfZzJ58MRIIyAQW4/wB7r7114ZRhScWrt9ThxSlUrxlF6R3Xdso2MsEjwqXUAHqex613B1G2hsETzEOFAyCD2rxa0unhlbdIV6bcGpZL+7M4VbpyhHt1rzMTguZ2bPTw+KSV7G/4wuLaa8j8ts8fNjnPNcrIEKko3tSvNMXYybpB6+lRkB4tw4+tdFKHs4qJFSXO2xieaH+UnrV6DVbq2cHk4456Gs5Cyt3H1qcTshII3D6VpImm2tUWba4tFuomlTIDBmX2B6Yr1fQ/HOjraRW5flDkAnG0Z75615AXtZAAyhCK0NJ2207TREPkYyeay5+TVHRGz0lsfQVprMNzbo8U8bK6BlBIrH8fauv/AArLUraJxl9mJCQOjqx/QEV51ZeIo7dkD2UZfGCy8E1fvdct7+zNnPYFoG/5Z78g/X8aUsZpaUSY4T3uaMjijfn7IBntzVeznLTtI3OScVs3+n6c6P5FnJCSDgh8AfhWFH9ltcBp3OCa54qLi7HZKpJNcxeurry0KgHHqK9S+Huqrp3hu2X5S0hMmfTJ4/nXjFzeW5XCyHnrxWtoetPDbLA95Kqq2EXAIx/n3q4R5I3sY1KnO7XPqSx8SSHagbIAByTxWpJr4ZCn2hiSc4UjNfP9l4nuFQRDUIZAP7y447Vdj8cJFcOHcKi5Bwc5NVGpFsiVKVro9bm1yOe4bysMAOB0H1r5/wDilqP27x55KzM0dtCq7SchWJOcfktdfa+MbOeURpcxpkdWYfX1rx3XdR+3eLb+6z1lI656fL/SuiVnHQ54NqWpVuZHciJclmOAB3NetQrb22kWlqsKOkcQ27xnAPavJdOja68RWUSMCTKpwfbk/wAq9NnuS9wyRDgcZNdGEppnPi6rCax0WW5E0+kWspzzuQHP6VfsbG1gtS1vEttGzFvLTgD6Csd7gidUPRvSt9AiIoZi4C4xjiu+NNJ3SPNnVbVmyQWqMN3mYz64oqEuNxyQPQA9KK1sZ8x93RxRQpsijWNfRRinUUV5R1hS0lFAC0UUlAC0UUUAFFFFABRRRQAUUUUALRSUtABRSUtABRRRQAmcVDI+AakYN25qrMszD5UJppCbKd1P1Ga5vUbne/lg/Wtq7tr1kJSBzWM2j6kzFvs7Hnmu7DqKd2zhxEpNWSM/NJnmr39i6l/z6v7e9J/Y2o5ObVhiu72kO5w8k+zKWaTPFX/7E1Pj/Rj6Uq6FqTHAgo9rDuHs59i7omiJfQm5uSwjzhVH8Vef/GLSki1LTobRFRDGxO49SD/9evZNLtGs9Jhgf7wGT9TzXlPxsP8Ap2lKoLN5b5AGe4ryataUpPXQ9fD0YxitNSh8H9KWTV9RhvFV1MKkbT05P/1q9eGgaYOPJ/WvMPgwT/auphkZT5CYyMdzXsCOrrkZ645rNVZbJmkqUW7tGd/YGmH/AJYH86P7B03P+pP51o7l3lc5I6j0pelP2s+5PsodjM/sDTSMeUfzpkvhzT5IyqBo2xwRWtSg0e1muoexh2PO721ksbx7eUcqeD6j1qsTXYeJrDz7EXUa5eLrj+7/AJ/rXGk161Cr7SFzyMRT9nO3Qduo3UzNGa3MOYduo3U3NGeaLBzDt1G6mZozSHzD91LupmaMinYOYduozzTM0Z5osHMPzRupmaKVg5h+6jdUeaM+tFh8w/PvVTUk83S5oz5p3LjEX3j9KsZpM0nG+gKVnc8Q1/VNSs5mjis9TtpF5/fNlTz1HPNeZ+JrlrhFllRllLksCMHp1r6xvLG0vYWjurdJFYYO4V88/GXw/ZaDrNibMOFuYnY7jnBBHT868vE4Xl989vB47mXsrbnl9rlpo17sc810LqEs954OKwrFCbuMDtzXWWlsl1qNlbOMrLMkZHsWANeNiNZxij3MPpByZ23hjVF/s1dMV50LnIYYCqDjNcb8Xru2n1vT4LeRn+zwujsx6n5en5V7HB8L9Jt1Ev2xs44w5FeJfFnSrbSfHrW0Em9RbIxYnPJLZrohQnCV+bTscUsTTq6KOp50sbrJuIKsTUheTzAWbORwPSn7XEZJbIPb0qFivzL0PrXVUSsYU27k0En7iRuCSeM1PBJvi3eTuzTtLiDRkOAwb2pt3HHGcK20Z7dq4ZSTk4noRUuVSHMyK+42p/PNY9y5e8laNjGM4wO2OKur5y8xtu9iabKsLj9/EIz/AHhWlO0HqZ1bzVkZ8dzIGxOgI9cYrX06YLamRAfm6D0rMubUhV8ufcB0DDpRDPNAUjjGMdzVTjGa0IpynB+8dJZ4kvkDPgjnnoa3vOhibkDNcENWlh/eNHlgeo6Cl/4SSYtnysmuOeGlM7IV4x3O7nlR7Z2JXIHG49Pwrh5hA8js0hyxzwKjl16SYGJosZ/SoC3mRn5QKdOg6e4TrKewyZYOT5h9sCp7TOwAdR6VnS5Mu0AZHerVtMiN8zfNnjNdDjoc/Nrc3bBfOkzI2McjNaD2q7SWx06VlWF7FDuLFSD3zUsmpISSGQZ4rmnGTehvGasUNThjVXcfLjuaxrc4Qc9av6terJbso2/Nxway43JixmuiCfLqYSl7xOt3LbajHcQnDocggVrxeL76MnzFBHoK55H+dsnHalbDjtzW8JuGiMZxUtzsdO8U2st/ELhvLXJ3M/Ciu5t9Z06ezUrdxgOcLz96vEyFJz0poLxtuRypHQg4NdEcVJHNLDxZ7x59oR8mxh6giivFrbWNYtYBFDfyIvXHFFafW12MnhX0Z+sVFFFchoFLRRQAUUUUAHFFFFABRRRQAUUUUAFFFFABRRRQAtJRRQAUZoooEwoz70UUAJRRRTAKKKKAuFYFnrksvjy+0WYoiwwpJGM8ncSP5Ln8aKKiXQmT1Rr3F7a2s0MU8wR522RggncfSvF/jlqP2PxBpK+ZszC3J+o/+tRRQpXbR0ygoxhJdb/mVfhD4lii1S9lunL/ALtUATHcn/CvWtI1e1gtDFdXhYtLJIJJG4VWcsFznsCB+FFFS3ZoxkyvFr1sPiZJp6zRtFNZIQ4YYLK7cfju/wA8V1AORkHiiipoSbUr92TGV212OK8f3njOyS0m8JwSTRqkjXQQISMbdpAbk/xcDJ6e1ang268Q3Ph3/ip7XyL5JCOXRi6HlWO3gcHGPbPeiiqUP3nNd/oCWtzflK+SwYDBGOa8z8QRXWmS3CwxqXAMkQJyHGf1Pb60UV14dvmcU7aHLjYpw5uxUgknaOMzKoYqN4H8J44HrU+frRRXsQVlY8W4ZoooqwuGeKQEkZxj2oopJhcXNGTRRTATNLmiimAv50UUUhiUmaKKAQZpM0UUBcaTxXz78eLppvFNpZsABBb7lOeu4j/4miiuTGu1I7su1rfI800tM3yvjoACK7Xw9HaHxrpiXrKtuZcMW4AOCB+uKKK+Zm/38T7CKth5W7M+iIxZywDyr2BgFxuA5r5U+JWH+JerqvIWUAf98iiivVnG33ngYaTbfocWeeGDDI61EIwEcZzg0UVnWeh1UVqbOmWubdGYlcDNRarGscodcuQcbaKK8qMm6p67iuQzC8SJuG9T3wKVLgvHnAkXPIxRRXW1pc5iJxFvwEI56VTlcgsuzt27UUVdNXZlVdo3KT72UoTn2wajjXjk8/1oorRq2hmndXCIf6TyeBzzWgXATIoorOpujWGxnzORJvB6cmmGc4y0Zx78UUVtGKaMKkmnoRTXG6L92zqffioSz9d7fnRRQ1YSdxYwzvySQPU1YYNGMg8dqKKzluaLYpSTlH55pwugwxuIoorSxDk7j/P7BsjvUnmrt9aKKTSGmHmejGiiipsB/9k='
$ICONE = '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'
[xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="CobbleSpin" Width="760" SizeToContent="Height" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen" Background="#17131F" FontFamily="Segoe UI" Foreground="#F4F0FA" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
 <Window.Resources>
  <Style x:Key="Forte" TargetType="Button">
   <Setter Property="Foreground" Value="#1B1526"/><Setter Property="Background" Value="#F5C451"/><Setter Property="FontSize" Value="15"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Height" Value="42"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="6" BorderThickness="2" BorderBrush="Transparent"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.88"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#FFFFFF"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#3A3348"/><Setter Property="Foreground" Value="#A79DB8"/><Setter Property="Cursor" Value="Arrow"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Leve" TargetType="Button">
   <Setter Property="Foreground" Value="#C9B8F5"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="Transparent" CornerRadius="4" Padding="8,5" BorderThickness="1" BorderBrush="Transparent"><ContentPresenter/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#2A2438"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#C9B8F5"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
 </Window.Resources>
 <StackPanel>
  <Grid Height="230" ClipToBounds="True">
   <Image x:Name="Foto" Stretch="UniformToFill" VerticalAlignment="Center"/>
   <Border><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#0017131F" Offset="0.35"/><GradientStop Color="#FF17131F" Offset="1"/></LinearGradientBrush></Border.Background></Border>
   <StackPanel Orientation="Horizontal" VerticalAlignment="Bottom" Margin="28,0,28,8">
    <Image x:Name="Logo" Width="52" Height="52" RenderOptions.BitmapScalingMode="HighQuality"/>
    <StackPanel Margin="14,0,0,0" VerticalAlignment="Center"><TextBlock Text="CobbleSpin" FontSize="30" FontWeight="Bold"/><TextBlock x:Name="Publicada" FontSize="13" Foreground="#CFC6DE" Text=" "/></StackPanel>
   </StackPanel>
  </Grid>
  <Grid Margin="28,16,28,0"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="28"/><ColumnDefinition/></Grid.ColumnDefinitions>
   <DockPanel LastChildFill="True"><Button x:Name="Jogar" DockPanel.Dock="Bottom" Style="{StaticResource Forte}" Content="Jogar" IsEnabled="False" Margin="0,12,0,0"/>
    <StackPanel><TextBlock Text="Jogo" FontSize="17" FontWeight="SemiBold"/><TextBlock x:Name="TxtJogo" TextWrapping="Wrap" FontSize="13.5" Foreground="#CFC6DE" Margin="0,4,0,0" MinHeight="56"/></StackPanel></DockPanel>
   <DockPanel Grid.Column="2" LastChildFill="True"><Button x:Name="Ligar" DockPanel.Dock="Bottom" Style="{StaticResource Forte}" Background="#A78BFA" Content="Ligar servidor" IsEnabled="False" Margin="0,12,0,0"/>
    <StackPanel><TextBlock Text="Servidor" FontSize="17" FontWeight="SemiBold"/><TextBlock x:Name="TxtSrv" TextWrapping="Wrap" FontSize="13.5" Foreground="#CFC6DE" Margin="0,4,0,0" MinHeight="56"/></StackPanel></DockPanel>
  </Grid>
  <DockPanel x:Name="LinhaPasta" Margin="28,8,20,0" Visibility="Collapsed"><Button x:Name="Trocar" DockPanel.Dock="Right" Style="{StaticResource Leve}" Content="Trocar pasta"/><TextBlock x:Name="TxtPasta" FontSize="12.5" Foreground="#A79DB8" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/></DockPanel>
  <StackPanel x:Name="Novidades" Margin="28,18,28,0" Visibility="Collapsed"><TextBlock x:Name="TitNovas" FontSize="13.5" FontWeight="SemiBold"/><TextBlock x:Name="TxtNovas" TextWrapping="Wrap" FontSize="13" Foreground="#CFC6DE" Margin="0,3,0,0" LineHeight="19"/></StackPanel>
  <ProgressBar x:Name="Barra" Height="6" Margin="28,20,28,0" Minimum="0" Maximum="100" Background="#2A2438" Foreground="#F5C451" BorderThickness="0"/>
  <DockPanel Margin="28,8,20,16"><Button x:Name="DeNovo" DockPanel.Dock="Right" Style="{StaticResource Leve}" Content="Conferir de novo" IsEnabled="False" VerticalAlignment="Top"/><TextBlock x:Name="Status" TextWrapping="Wrap" FontSize="13" Foreground="#CFC6DE" VerticalAlignment="Center" Margin="0,5,12,5"/></DockPanel>
 </StackPanel>
</Window>
'@
$w = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $x))
$ui = @{}; foreach ($n in 'Foto', 'Logo', 'Publicada', 'Jogar', 'TxtJogo', 'Ligar', 'TxtSrv', 'Novidades', 'TitNovas', 'TxtNovas', 'Barra', 'DeNovo', 'Status', 'LinhaPasta', 'TxtPasta', 'Trocar') { $ui[$n] = $w.FindName($n) }
$ui.Foto.Source = Imagem $FOTO; $ui.Logo.Source = Imagem $ICONE; $w.Icon = $ui.Logo.Source

function CriaAtalho {
  $c = LeConfig; if ($c.atalho) { return }
  try {
    $png = DeBase64 $ICONE; $ico = Join-Path $Casa 'cobblespin.ico'
    $b = New-Object IO.MemoryStream; $e = New-Object IO.BinaryWriter $b
    $e.Write([uint16]0); $e.Write([uint16]1); $e.Write([uint16]1); $e.Write([byte]0); $e.Write([byte]0); $e.Write([byte]0); $e.Write([byte]0); $e.Write([uint16]1); $e.Write([uint16]32); $e.Write([uint32]$png.Length); $e.Write([uint32]22); $e.Write($png); $e.Flush()
    [IO.File]::WriteAllBytes($ico, $b.ToArray())
    $a = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'CobbleSpin.lnk'))
    $a.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $a.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $Eu + '"'
    $a.WindowStyle = 7; $a.IconLocation = "$ico,0"; $a.Description = 'Atualiza e abre o CobbleSpin'; $a.Save()
    $c.atalho = $true; GravaConfig $c
  } catch { Anota "atalho: $($_.Exception.Message)" }
}

$rs = $null; $ps = $null; $script:pintado = ''
function Comeca($tarefa) {
  $S.fim = $false; $script:pintado = ''
  $script:rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
  $rs.SessionStateProxy.SetVariable('S', $S)
  $script:ps = [powershell]::Create(); $ps.Runspace = $rs
  [void]$ps.AddScript("param(`$f, `$casa, `$fonte) . `$f -SoNucleo -Casa `$casa -Fonte `$fonte; $tarefa").AddArgument($Eu).AddArgument($Casa).AddArgument($Fonte)
  [void]$ps.BeginInvoke()
  foreach ($b in 'Jogar', 'Ligar', 'DeNovo', 'Trocar') { $ui[$b].IsEnabled = $false }
}
function PintaCartoes {
  $j = $S.jogo; $v = $j.versao; $fim = $S.fim
  switch ($j.estado) {
    'conferindo' { $t = 'Conferindo.'; $b = 'Jogar'; $ok = $false }
    'pronto' { $t = "Versão $v, pronta para jogar."; $b = 'Jogar'; $ok = $true }
    'maisnova' { $t = "Versão $v, mais nova que a publicada. Não mexi nela."; $b = 'Jogar'; $ok = $true }
    'semrede' { $t = "Versão $v. Não consegui ver se saiu outra."; $b = 'Jogar'; $ok = $true }
    'aberto' { $t = "O jogo está aberto na $v. Feche o jogo e clique em Conferir de novo para receber a $($S.publicada)."; $b = 'Jogar'; $ok = $false }
    'semmodrinth' { $t = 'Falta o Modrinth App neste PC. Instale, entre com a sua conta do Minecraft e volte aqui.'; $b = 'Baixar o Modrinth App'; $ok = $true }
    'reimportar' { $t = 'O CobbleSpin precisa ser instalado no Modrinth. É só desta vez.'; $b = 'Instalar o jogo'; $ok = [bool]$S.publicada }
    default { $t = "Não deu para atualizar. $($j.msg)"; $b = 'Jogar'; $ok = [bool]$j.id }
  }
  $ui.TxtJogo.Text = $t; $ui.Jogar.Content = $b; $ui.Jogar.IsEnabled = $ok -and $fim
  $s2 = $S.srv; $v = $s2.versao; $b = 'Ligar servidor'
  switch ($s2.estado) {
    'conferindo' { $t = 'Conferindo.'; $ok = $false }
    'pronto' { $t = "Versão $v, pronto para ligar. O mundo ganha um backup toda vez que liga."; $ok = $true }
    'maisnova' { $t = "Versão $v, mais nova que a publicada. Não mexi nela."; $ok = $true }
    'semrede' { $t = "Versão $v. Não consegui ver se saiu outra."; $ok = $true }
    'aberto' { $t = "Ligado na $v. Para receber a $($S.publicada), digite stop na janela do servidor e clique em Conferir de novo."; $ok = $false }
    'nenhum' { $t = 'Nenhum servidor neste PC. Se você só joga, não precisa.'; $b = 'Tenho um, escolher a pasta'; $ok = $true }
    'semeula' { $t = 'Falta aceitar os termos do Minecraft. O instalador vai perguntar.'; $b = 'Abrir o instalador'; $ok = $true }
    default { $t = "Não deu para atualizar. $($s2.msg)"; $ok = $false }
  }
  $script:ligado = $false
  if ($fim -and $s2.pasta -and $s2.estado -in 'pronto', 'maisnova', 'semrede' -and (ServidorLigado $s2.pasta)) { $script:ligado = $true; $t = "Versão $v, ligado."; $b = 'Servidor ligado'; $ok = $false }
  $ui.TxtSrv.Text = $t; $ui.Ligar.Content = $b; $ui.Ligar.IsEnabled = $ok -and $fim
  $ui.Publicada.Text = $(if ($S.publicada) { "Versão mais nova: $($S.publicada)" } else { ' ' })
  if ($S.notas.Count) { $ui.TitNovas.Text = "O que mudou na $($S.publicada)"; $ui.TxtNovas.Text = (@($S.notas) -join "`n"); $ui.Novidades.Visibility = 'Visible' }
  $ui.DeNovo.IsEnabled = $fim
  if ($s2.pasta) { $ui.LinhaPasta.Visibility = 'Visible'; $ui.TxtPasta.Text = "Pasta do servidor: $($s2.pasta)"; $ui.TxtPasta.ToolTip = $s2.pasta; $ui.Trocar.IsEnabled = $fim }
}
$conta = 0
$rel = New-Object Windows.Threading.DispatcherTimer; $rel.Interval = [TimeSpan]::FromMilliseconds(120)
$rel.Add_Tick({
    $ui.Barra.Value = $S.pct; $ui.Status.Text = $S.texto
    if ($S.reinicia) { $rel.Stop(); $trava.ReleaseMutex(); Start-Process -WindowStyle Hidden -FilePath (Get-Process -Id $PID).Path -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $Eu + '"'); $w.Close(); return }
    $script:conta++
    $k = "$($S.fim)|$($S.jogo.estado)|$($S.srv.estado)|$($S.publicada)"
    if ($k -ne $script:pintado -or ($S.fim -and $script:conta % 20 -eq 0)) { $script:pintado = $k; PintaCartoes }
  })
function EscolhePasta {
  $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Escolha a pasta do servidor, a que tem "1 - Instalar" dentro'
  if ($d.ShowDialog() -ne 'OK') { return }
  if (PastaServidor $d.SelectedPath) { $c = LeConfig; $c.servidor = $d.SelectedPath; GravaConfig $c; $S.srv = @{ estado = 'conferindo' }; Comeca 'Trabalha' }
  else { $S.texto = 'Essa pasta não tem um servidor instalado. Escolha a que tem "1 - Instalar" dentro.' }
}
$ui.Trocar.Add_Click({ EscolhePasta })
$ui.Jogar.Add_Click({
    try {
      if ($S.jogo.estado -eq 'semmodrinth') { Start-Process 'https://modrinth.com/app'; return }
      if ($S.jogo.estado -eq 'reimportar') { Comeca 'Importa'; return }
      if ($S.jogo.id) {
        $u = 'modrinth://launch/instance/' + [Uri]::EscapeDataString($S.jogo.id)
        $aberta = $false; if ($script:ligado) { $c = New-Object Net.Sockets.TcpClient; try { $aberta = $c.ConnectAsync('127.0.0.1', 25565).Wait(300) } catch { } finally { $c.Close() } }
        if ($aberta) { $u += '?server=localhost' }
        Start-Process $u; $S.texto = $(if ($aberta) { 'Abrindo o jogo, direto no seu servidor' } else { 'Abrindo o jogo pelo Modrinth' })
      } else { Start-Process -FilePath (AchaProgramaModrinth); $S.texto = 'No Modrinth, abra o CobbleSpin e clique em Play' }
    } catch { Anota "jogar: $($_.Exception.Message)"; $S.texto = "Não consegui abrir o Modrinth: $($_.Exception.Message)" }
  })
$ui.Ligar.Add_Click({
    try {
      if ($S.srv.estado -eq 'nenhum') {
        EscolhePasta
        return
      }
      $n = $(if ($S.srv.estado -eq 'semeula') { '1 - Instalar.bat' } else { '2 - Abrir servidor.bat' })
      Start-Process -FilePath (Join-Path $S.srv.pasta $n) -WorkingDirectory $S.srv.pasta
      if ($S.srv.estado -ne 'semeula') { $S.texto = 'Servidor ligando. Espere "Tudo pronto! Pode entrar." na janela dele.' }
    } catch { Anota "ligar: $($_.Exception.Message)"; $S.texto = "Não consegui abrir o servidor: $($_.Exception.Message)" }
  })
$ui.DeNovo.Add_Click({ $S.jogo = @{ estado = 'conferindo' }; $S.srv = @{ estado = 'conferindo' }; Comeca 'Trabalha' })
$w.Add_ContentRendered({
    if ($Retrato) {
      $w.UpdateLayout(); $w.Dispatcher.Invoke([Action] { }, 'ApplicationIdle')
      $g = $w.Content; $r = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$g.ActualWidth), ([int]$g.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $r.Render($g)
      $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($r)); $f = [IO.File]::Create($Retrato); $e.Save($f); $f.Close(); $w.Close(); return
    }
    $rel.Start(); CriaAtalho; Comeca 'Trabalha'
  })
if ($Retrato) { $S.jogo = @{ estado = 'pronto'; versao = '1.3.2' }; $S.srv = @{ estado = 'pronto'; versao = '1.3.2'; pasta = 'C:\Exemplo\Servidor-JoJo' }; $S.publicada = '1.3.2'; $S.notas = @('Captura das raids refeita, com a bola balançando na sua frente.', 'Nomes das skins do altar sem código.'); $S.fim = $true; $S.pct = 100; $ui.Barra.Value = 100; $ui.Status.Text = 'Tudo na versão mais nova'; PintaCartoes }
[void]$w.ShowDialog()
if ($ps) { try { $ps.Stop() } catch { } }
