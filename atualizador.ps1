# Launcher do CobbleSpin: confere a versao publicada, baixa so o que mudou e abre o jogo ou o servidor.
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
$FUNDO = '@@FUNDO@@'
$LETRAS = '@@LETRAS@@'
$BOLA = '@@BOLA@@'
$ICONE = '@@ICONE@@'
$LETRA = '@@LETRA@@'
[xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="CobbleSpin" Width="1040" Height="620" WindowStyle="None" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen" Background="#17121F" FontFamily="Segoe UI" FontSize="14" Foreground="#F6F1FC" UseLayoutRounding="True" SnapsToDevicePixels="True">
 <Window.Resources>
  <Style x:Key="Bloco" TargetType="Button">
   <Setter Property="FontFamily" Value="{DynamicResource Pixel}"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
     <Border x:Name="s" Background="{TemplateBinding BorderBrush}" CornerRadius="4"><Grid><Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="4" Margin="0,0,0,5"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border><Border x:Name="f" BorderThickness="2" BorderBrush="Transparent" CornerRadius="4"/></Grid></Border>
     <ControlTemplate.Triggers>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.9"/></Trigger>
      <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Margin" Value="0,3,0,2"/></Trigger>
      <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="f" Property="BorderBrush" Value="#FFFFFF"/></Trigger>
      <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#3A314C"/><Setter TargetName="s" Property="Background" Value="#2A2338"/><Setter Property="Foreground" Value="#B0A5C4"/></Trigger>
     </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Principal" TargetType="Button" BasedOn="{StaticResource Bloco}"><Setter Property="Foreground" Value="#21182E"/></Style>
  <Style x:Key="Segundo" TargetType="Button" BasedOn="{StaticResource Bloco}"><Setter Property="Foreground" Value="#FFFFFF"/></Style>
  <Style x:Key="Leve" TargetType="Button">
   <Setter Property="Foreground" Value="#C9B0FF"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="Transparent" CornerRadius="4" Padding="8,5" BorderThickness="1" BorderBrush="Transparent"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#3A314C"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#C9B0FF"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
 </Window.Resources>
 <Grid ClipToBounds="True">
  <Image x:Name="Fundo" Width="1040" Height="620" Stretch="Fill" HorizontalAlignment="Left" VerticalAlignment="Top"/>
  <Border><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#E617121F" Offset="0"/><GradientStop Color="#B817121F" Offset="0.38"/><GradientStop Color="#0017121F" Offset="0.72"/></LinearGradientBrush></Border.Background></Border>
  <Border Height="190" VerticalAlignment="Top" Margin="0,260,0,0"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#0017121F" Offset="0"/><GradientStop Color="#FF17121F" Offset="1"/></LinearGradientBrush></Border.Background></Border>
  <Border x:Name="Arrasta" Background="Transparent" Height="448" VerticalAlignment="Top"/>
  <Image x:Name="Letras" Width="522" Height="138" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="36,60,0,0" IsHitTestVisible="False" RenderOptions.BitmapScalingMode="HighQuality"/>
  <Image x:Name="Bola" Width="114" Height="114" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="93,72,0,0" IsHitTestVisible="False" RenderOptions.BitmapScalingMode="HighQuality" RenderTransformOrigin="0.5,0.5"><Image.RenderTransform><RotateTransform Angle="0"/></Image.RenderTransform></Image>
  <StackPanel x:Name="Novidades" Width="430" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="44,230,0,0" MaxHeight="210" Visibility="Hidden" IsHitTestVisible="False"><TextBlock x:Name="TitNovas" FontFamily="{DynamicResource Pixel}" FontSize="24"/><StackPanel x:Name="ListaNovas"/></StackPanel>
  <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,10,10,0">
   <Button x:Name="Minimiza" Style="{StaticResource Leve}" Width="40" Height="34" ToolTip="Minimizar" AutomationProperties.Name="Minimizar" Background="#8017121F"><Path Data="M0,6 H12" Stroke="#FFFFFF" StrokeThickness="2"/></Button>
   <Button x:Name="Fecha" Style="{StaticResource Leve}" Width="40" Height="34" ToolTip="Fechar" AutomationProperties.Name="Fechar"><Path Data="M0,0 L11,11 M11,0 L0,11" Stroke="#FFFFFF" StrokeThickness="2"/></Button>
  </StackPanel>
  <Grid Height="172" VerticalAlignment="Bottom" Background="#17121F">
   <Border Height="4" VerticalAlignment="Top" Background="#2C2440"/><Border x:Name="Barra" Height="4" Width="0" HorizontalAlignment="Left" VerticalAlignment="Top" Background="#F5C451"/>
   <StackPanel Width="290" HorizontalAlignment="Left" Margin="44,22,0,0"><TextBlock Text="Jogo" FontFamily="{DynamicResource Pixel}" FontSize="24"/><TextBlock x:Name="TxtJogo" TextWrapping="Wrap" Foreground="#D3C9E3" LineHeight="20" MaxHeight="80" TextTrimming="CharacterEllipsis"/></StackPanel>
   <StackPanel Width="350" HorizontalAlignment="Left" Margin="362,22,0,0"><TextBlock Text="Servidor" FontFamily="{DynamicResource Pixel}" FontSize="24"/><TextBlock x:Name="TxtSrv" TextWrapping="Wrap" Foreground="#D3C9E3" LineHeight="20" MaxHeight="80" TextTrimming="CharacterEllipsis"/></StackPanel>
   <TextBlock x:Name="Status" Width="306" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="44,0,0,19" FontSize="13" Foreground="#B5A9C9" TextWrapping="Wrap" MaxHeight="36" TextTrimming="CharacterEllipsis"/>
   <StackPanel Orientation="Horizontal" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="354,0,0,13"><Button x:Name="DeNovo" Style="{StaticResource Leve}" Content="Conferir de novo" IsEnabled="False"/><Button x:Name="Trocar" Style="{StaticResource Leve}" Content="Trocar pasta do servidor" Visibility="Collapsed"/></StackPanel>
   <Button x:Name="Jogar" Style="{StaticResource Principal}" Width="260" Height="68" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,24,36,0" Background="#F5C451" BorderBrush="#B0701E" FontSize="38" Content="JOGAR" IsEnabled="False"/>
   <Button x:Name="Ligar" Style="{StaticResource Segundo}" Width="260" Height="44" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,104,36,0" Background="#8B4DEB" BorderBrush="#5A2AA8" FontSize="24" Content="Ligar servidor" IsEnabled="False"/>
  </Grid>
 </Grid>
</Window>
'@
# agrupa na barra de tarefas como CobbleSpin, e nao como PowerShell
try { Add-Type -Namespace CobbleSpin -Name Barra -MemberDefinition '[DllImport("shell32.dll", CharSet=CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'; [void][CobbleSpin.Barra]::SetCurrentProcessExplicitAppUserModelID('CobbleSpin.Launcher') } catch { Anota "barra: $($_.Exception.Message)" }
$w = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $x))
$ui = @{}; foreach ($n in 'Fundo', 'Letras', 'Bola', 'Arrasta', 'Minimiza', 'Fecha', 'Novidades', 'TitNovas', 'ListaNovas', 'Barra', 'TxtJogo', 'TxtSrv', 'Status', 'DeNovo', 'Trocar', 'Jogar', 'Ligar') { $ui[$n] = $w.FindName($n) }
$ui.Fundo.Source = Imagem $FUNDO; $ui.Letras.Source = Imagem $LETRAS; $ui.Bola.Source = Imagem $BOLA; $w.Icon = Imagem $ICONE
try { $lf = Join-Path $Casa 'Jersey10.ttf'; if (-not (Test-Path -LiteralPath $lf)) { [IO.File]::WriteAllBytes($lf, (DeBase64 $LETRA)) }
  $w.Resources['Pixel'] = [Windows.Media.FontFamily]::new([Uri]($Casa.TrimEnd('\') + '\'), './#Jersey 10') } catch { Anota "letra: $($_.Exception.Message)" }
$ui.Arrasta.Add_MouseLeftButtonDown({ try { $w.DragMove() } catch { } })
$ui.Minimiza.Add_Click({ $w.WindowState = 'Minimized' }); $ui.Fecha.Add_Click({ $w.Close() })
$giro = $ui.Bola.RenderTransform; $script:girando = $false
function Gira($liga) {
  if ($liga -eq $script:girando -or -not [Windows.SystemParameters]::ClientAreaAnimation) { return }
  $script:girando = $liga; $p = [Windows.Media.RotateTransform]::AngleProperty; $de = $giro.Angle % 360
  $an = New-Object Windows.Media.Animation.DoubleAnimation; $an.From = $de
  if ($liga) { $an.To = $de + 360; $an.Duration = [Windows.Duration][TimeSpan]::FromSeconds(1.6); $an.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever }
  else { $an.To = 360; $an.Duration = [Windows.Duration][TimeSpan]::FromSeconds(1.2); $an.EasingFunction = New-Object Windows.Media.Animation.CubicEase }
  $giro.BeginAnimation($p, $an)
}
function Rotulo($b, $t) { $b.Content = $t; if ($b -eq $ui.Jogar) { $b.FontSize = $(if ($t -eq 'JOGAR') { 38 } else { 26 }) } }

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
    'conferindo' { $t = 'Conferindo.'; $b = 'JOGAR'; $ok = $false }
    'pronto' { $t = "Versão $v, pronta para jogar."; $b = 'JOGAR'; $ok = $true }
    'maisnova' { $t = "Versão $v, mais nova que a publicada. Não mexi nela."; $b = 'JOGAR'; $ok = $true }
    'semrede' { $t = "Versão $v. Não consegui ver se saiu outra."; $b = 'JOGAR'; $ok = $true }
    'aberto' { $t = "O jogo está aberto na $v. Feche o jogo e clique em Conferir de novo para receber a $($S.publicada)."; $b = 'JOGAR'; $ok = $false }
    'semmodrinth' { $t = 'Falta o Modrinth App neste PC. Instale, entre com a sua conta do Minecraft e volte aqui.'; $b = 'Baixar o Modrinth'; $ok = $true }
    'reimportar' { $t = 'O CobbleSpin precisa ser instalado no Modrinth. É só desta vez.'; $b = 'Instalar o jogo'; $ok = [bool]$S.publicada }
    default { $t = "Não deu para atualizar. $($j.msg)"; $b = 'JOGAR'; $ok = [bool]$j.id }
  }
  if ($fim -and $j.pasta -and $j.estado -in 'pronto', 'maisnova', 'semrede' -and ($jj = JarJojo (Join-Path $j.pasta 'mods')) -and (EmUso $jj.arquivo)) { $t = "Versão $v, aberto."; $b = 'Jogo aberto'; $ok = $false }
  $ui.TxtJogo.Text = $t; Rotulo $ui.Jogar $b; $ui.Jogar.IsEnabled = $ok -and $fim
  $s2 = $S.srv; $v = $s2.versao; $b = 'Ligar servidor'
  switch ($s2.estado) {
    'conferindo' { $t = 'Conferindo.'; $ok = $false }
    'pronto' { $t = "Versão $v, pronto para ligar. O mundo ganha um backup toda vez que liga."; $ok = $true }
    'maisnova' { $t = "Versão $v, mais nova que a publicada. Não mexi nela."; $ok = $true }
    'semrede' { $t = "Versão $v. Não consegui ver se saiu outra."; $ok = $true }
    'aberto' { $t = "Ligado na $v. Para receber a $($S.publicada), digite stop na janela do servidor e clique em Conferir de novo."; $ok = $false }
    'nenhum' { $t = 'Nenhum servidor neste PC. Se você só joga, não precisa.'; $b = 'Escolher a pasta'; $ok = $true }
    'semeula' { $t = 'Falta aceitar os termos do Minecraft. O instalador vai perguntar.'; $b = 'Abrir o instalador'; $ok = $true }
    default { $t = "Não deu para atualizar. $($s2.msg)"; $ok = $false }
  }
  $script:ligado = $false
  if ($fim -and $s2.pasta -and $s2.estado -in 'pronto', 'maisnova', 'semrede' -and (ServidorLigado $s2.pasta)) { $script:ligado = $true; $t = "Versão $v, ligado."; $b = 'Servidor ligado'; $ok = $false }
  $ui.TxtSrv.Text = $t; $ui.Ligar.Content = $b; $ui.Ligar.IsEnabled = $ok -and $fim
  if ($S.notas.Count) {
    $ui.TitNovas.Text = "O que mudou na $($S.publicada)"; $ui.ListaNovas.Children.Clear()
    foreach ($n in $S.notas) { $tb = New-Object Windows.Controls.TextBlock; $tb.Text = $n; $tb.TextWrapping = 'Wrap'; $tb.LineHeight = 20; $tb.Margin = '0,8,0,0'; $tb.Foreground = '#E4DCF0'; [void]$ui.ListaNovas.Children.Add($tb) }
    $ui.Novidades.Visibility = 'Visible'
  }
  $ui.DeNovo.IsEnabled = $fim; $ui.Trocar.IsEnabled = $fim
  if ($s2.pasta) { $ui.Trocar.Visibility = 'Visible'; $ui.Trocar.ToolTip = "Agora: $($s2.pasta)" }
}
$conta = 0
$rel = New-Object Windows.Threading.DispatcherTimer; $rel.Interval = [TimeSpan]::FromMilliseconds(120)
$rel.Add_Tick({
    $ui.Barra.Width = 10.4 * $S.pct; Gira (-not $S.fim); $ui.Status.Text = $S.texto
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
if ($Retrato) { $S.jogo = @{ estado = 'pronto'; versao = '1.3.3' }; $S.srv = @{ estado = 'pronto'; versao = '1.3.3'; pasta = 'C:\Exemplo\Servidor-JoJo' }; $S.publicada = '1.3.3'; $S.notas = @('Venceu a raid ou o colosso e apertou Y com uma pokébola na mão: o pokémon é seu, com qualquer bola.', 'A bola aparece balançando na sua frente, e um cartão diz se foi pro time ou pra qual caixa do PC.', 'As skins do altar não mostram mais códigos no nome.'); $S.fim = $true; $S.pct = 100; $ui.Barra.Width = 1040; $ui.Status.Text = 'Tudo na versão mais nova'; PintaCartoes }
[void]$w.ShowDialog()
if ($ps) { try { $ps.Stop() } catch { } }
