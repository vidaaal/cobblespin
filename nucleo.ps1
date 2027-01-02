# Launcher do CobbleSpin: confere a versao publicada, baixa so o que mudou e abre o jogo ou o servidor.
param([switch]$SoNucleo, [string]$Casa = '', [string]$Retrato = '', [string]$Aba = 'Inicio', [string]$Fonte = '', [int]$ParaPid = 0, [string]$Comando = '')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $Fonte) { $Fonte = 'https://raw.githubusercontent.com/vidaaal/cobblespin/main/publicado' }
if (-not $Casa) { $Casa = Join-Path $env:LOCALAPPDATA 'CobbleSpin' }
$Eu = $PSCommandPath
$ServidorDllSqlite = 'winsqlite3'
# numero do nosso app na Microsoft (publico). Vazio: o JOGAR passa pelo launcher oficial. Preenchido: login aqui e jogo direto
$ClienteMs = ''
$UrlMs = 'https://login.microsoftonline.com/consumers/oauth2/v2.0'; $UrlXbl = 'https://user.auth.xboxlive.com'; $UrlXsts = 'https://xsts.auth.xboxlive.com'; $UrlMc = 'https://api.minecraftservices.com'
$ExtraInstalar = @()
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
New-Item -ItemType Directory -Force -Path $Casa | Out-Null
$Baixando = Join-Path $Casa 'baixando'
if (-not $S) { $S = [hashtable]::Synchronized(@{ texto = ''; pct = 0; jogo = @{ estado = 'conferindo' }; srv = @{ estado = 'conferindo' }; publicada = ''; m = $null; vivo = @{}; conta = $null; registro = ''; fim = $false; reinicia = $false; para = $false }) }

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
# --- launcher oficial do Minecraft: e por ele que a pessoa entra com a conta
function PastaPadrao { return (Join-Path $env:APPDATA '.minecraft') }
# a .minecraft que a pessoa escolheu em Configuracoes; vazio e a padrao
function PastaMinecraft { $p = [string](LeConfig).pasta; if ($p -and (Test-Path -LiteralPath $p -PathType Container)) { return $p }; return (PastaPadrao) }
# aceita a .minecraft, a pasta que tem ela dentro, ou a versions de dentro dela
function AcertaMinecraft($p) {
  if (-not $p) { return '' }; $p = $p.TrimEnd('\', '/')
  foreach ($x in $p, (Join-Path $p '.minecraft'), $(if ((Split-Path $p -Leaf) -eq 'versions') { Split-Path $p -Parent })) {
    if ($x -and (Test-Path -LiteralPath $x -PathType Container) -and ((Split-Path $x -Leaf) -eq '.minecraft' -or (Test-Path -LiteralPath (Join-Path $x 'launcher_profiles.json')) -or ((Test-Path -LiteralPath (Join-Path $x 'versions')) -and (Test-Path -LiteralPath (Join-Path $x 'libraries'))))) { return $x }
  }
  return ''
}
# troca a .minecraft; o jogo de antes fica onde estava e serve de origem para as configuracoes
function GuardaMinecraft($p) {
  $c = LeConfig; $antes = $(if ($S.jogo.pasta) { $S.jogo.pasta } else { PastaJogo }); if (JogoInstalado $antes) { $c.deonde = $antes }
  $c.pasta = $p; $c.jeito = ''; $c.Remove('abrecom'); GravaConfig $c
}
# no Minecraft oficial tudo mora junto em versions/CobbleSpin: a versao, os mods e as configuracoes.
# ate a 2.4.0 os mods ficavam em .minecraft/cobblespin; essa vale ate MudaPasta levar tudo
function PastaVersao { return (Join-Path (PastaMinecraft) 'versions/CobbleSpin') }
function PastaVelha { return (Join-Path (PastaMinecraft) 'cobblespin') }
function PastaJogo { $n = PastaVersao; $v = PastaVelha; if (-not (JogoInstalado $n) -and (Test-Path -LiteralPath (Estado $v))) { return $v }; return $n }
# a lista do que pusemos. Em versions/CobbleSpin o nome e outro: para o Windows, cobblespin.json e o CobbleSpin.json da versao sao o mesmo arquivo
function Estado($p) { return (Join-Path $p $(if ((Split-Path (Split-Path $p -Parent) -Leaf) -eq 'versions') { 'cobblespin-launcher.json' } else { 'cobblespin.json' })) }
# verdadeiro se ainda nao ha jogo ali, so o arquivo da versao
function Intocada($p) { return (-not (Test-Path -LiteralPath $p) -or -not @(Get-ChildItem -Force -LiteralPath $p | Where-Object { $_.Name -notin 'CobbleSpin.json', 'CobbleSpin.jar' }).Count) }
# leva quem instalou na pasta antiga para versions/CobbleSpin. Nada e apagado nem trocado: o que ja existir la fica, e o da antiga continua na antiga.
# a lista vai por ultimo: se parar no meio, a proxima vez continua dali
function MudaPasta {
  $de = PastaVelha; $para = PastaVersao; $e = Estado $de
  if (-not (Test-Path -LiteralPath $e) -or (JogoInstalado $para) -or (OficialAberto)) { return }
  $j = JarJojo (Join-Path $de 'mods'); if ($j -and (EmUso $j.arquivo)) { return }
  New-Item -ItemType Directory -Force -Path $para | Out-Null; $foi = @()
  try {
    foreach ($x in @(Get-ChildItem -Force -LiteralPath $de | Where-Object { $_.FullName -ne (Get-Item -LiteralPath $e).FullName })) {
      $d = Join-Path $para $x.Name; if (Test-Path -LiteralPath $d) { Anota "ja existia, ficou na pasta antiga: $($x.Name)"; continue }
      if ($x.PSIsContainer) { [IO.Directory]::Move($x.FullName, $d) } else { [IO.File]::Move($x.FullName, $d) }; $foi += , @($x.FullName, $d, $x.PSIsContainer)
    }
    $d = Estado $para; if (Test-Path -LiteralPath $d) { Remove-Item -Force -LiteralPath $d }; [IO.File]::Move($e, $d)
  } catch {
    Anota "nao consegui mudar a pasta agora: $($_.Exception.Message)"
    foreach ($y in $foi) { try { if ($y[2]) { [IO.Directory]::Move($y[1], $y[0]) } else { [IO.File]::Move($y[1], $y[0]) } } catch { Anota "ficou na pasta nova: $($y[1])" } }
    return
  }
  if (-not @(Get-ChildItem -Force -LiteralPath $de).Count) { Remove-Item -Force -LiteralPath $de }
  Anota "jogo levado para $para"; PerfilCerto
}
function AchaOficial {
  foreach ($r in ${env:ProgramFiles(x86)}, $env:ProgramFiles) { if ($r) { $x = Join-Path $r 'Minecraft Launcher\MinecraftLauncher.exe'; if (Test-Path -LiteralPath $x) { return @{ abre = $x; exe = $x; perfis = 'launcher_profiles.json' } } } }
  try {
    $a = Get-AppxPackage -Name 'Microsoft.4297127D64EC6' -ErrorAction Stop | Select-Object -First 1
    if ($a) {
      $id = 'Minecraft'; try { $l = @((Get-AppxPackageManifest $a).Package.Applications.Application | ForEach-Object { $_.Id }); if ($l.Count -and $l -notcontains $id) { $id = $l[0] } } catch { }
      return @{ abre = "shell:AppsFolder\$($a.PackageFamilyName)!$id"; perfis = 'launcher_profiles_microsoft_store.json' }
    }
  } catch { Anota "launcher da loja: $($_.Exception.Message)" }
  return $null
}
function OficialAberto { return [bool](Get-Process -Name 'MinecraftLauncher', 'Minecraft' -ErrorAction SilentlyContinue) }
# baixa o instalador da Mojang e so roda se a assinatura for deles; o Windows pede a permissao
function InstalaOficial {
  Diz 'Baixando o Minecraft' 0
  New-Item -ItemType Directory -Force -Path $Baixando | Out-Null
  $f = Join-Path $Baixando 'MinecraftInstaller.msi'
  try {
    Baixa 'https://launcher.mojang.com/download/MinecraftInstaller.msi' $f '' 0 0 0
    $a = Get-AuthenticodeSignature -LiteralPath $f
    if ($a.Status -ne 'Valid' -or $a.SignerCertificate.Subject -notmatch 'O="?(Mojang|Microsoft)') { throw "assinatura: $($a.Status) $($a.SignerCertificate.Subject)" }
    Diz 'Aceite a permissão do Windows' 50
    $x = Start-Process -FilePath 'msiexec.exe' -ArgumentList ('/i "' + $f + '" /passive /norestart') -Verb RunAs -PassThru -Wait
    if ($x.ExitCode -notin 0, 1641, 3010) { throw "instalador: codigo $($x.ExitCode)" }
  } catch { Anota "launcher oficial: $($_.Exception.Message)" }
  if (AchaOficial) { return $true }
  Start-Process 'https://www.minecraft.net/pt-br/download'
  return $false
}

# poe a versao (Fabric) que o launcher oficial vai abrir; o Java e o resto do Minecraft ele mesmo baixa
function PoeVersao($m) {
  $v = $m.jogo.fabric; $d = Join-Path (PastaMinecraft) "versions/$($v.id)"; New-Item -ItemType Directory -Force -Path $d | Out-Null
  Baixa $v.url (Join-Path $d "$($v.id).json") $v.sha512 0 0 0
}
function TotalRam { try { return [int][math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB) } catch { return 8 } }
function MemoriaAuto($tot) { if ($tot -le 6) { 3 } elseif ($tot -le 8) { 4 } elseif ($tot -le 12) { 5 } elseif ($tot -le 16) { 6 } else { 8 } }
function MemoriaJogo { $g = [int](LeConfig).memoriajogo; if ($g -gt 0) { return $g }; return (MemoriaAuto (TotalRam)) }

# cria ou acerta so o perfil CobbleSpin na lista do launcher oficial; os outros perfis ficam como estao
function PoePerfil($of, $versaoId) {
  $mc = PastaMinecraft; $pasta = PastaJogo; $gb = MemoriaJogo; $aberto = OficialAberto
  $lista = @($of.perfis) + @('launcher_profiles.json', 'launcher_profiles_microsoft_store.json' | Where-Object { $_ -ne $of.perfis -and (Test-Path -LiteralPath (Join-Path $mc $_)) })
  foreach ($n in $lista) {
    $f = Join-Path $mc $n; $tem = Test-Path -LiteralPath $f
    $o = $(if ($tem) { LeJson $f } else { [pscustomobject]@{ profiles = [pscustomobject]@{}; settings = [pscustomobject]@{}; version = 3 } })
    if (-not $o) { if ($n -ne $of.perfis) { continue }; throw 'A lista de perfis do launcher do Minecraft está estragada. Abra e feche o launcher do Minecraft uma vez e tente de novo.' }
    if (-not $o.PSObject.Properties['profiles'] -or -not $o.profiles) { $o | Add-Member -Force -NotePropertyName profiles -NotePropertyValue ([pscustomobject]@{}) }
    $p = $(if ($o.profiles.PSObject.Properties['cobblespin']) { $o.profiles.cobblespin })
    $args0 = $(if ($p -and $p.javaArgs) { [string]$p.javaArgs } else { '-XX:+UnlockExperimentalVMOptions -XX:+UseG1GC -XX:G1NewSizePercent=20 -XX:G1ReservePercent=20 -XX:MaxGCPauseMillis=50 -XX:G1HeapRegionSize=32M' })
    $java = "-Xmx${gb}G " + ($args0 -replace '-Xmx\S+\s*', '').Trim()
    $certo = $p -and $p.lastVersionId -eq $versaoId -and $p.gameDir -eq $pasta -and $p.javaArgs -eq $java
    if ($aberto) {
      # com ele aberto, o que eu gravasse seria desfeito quando ele fechasse
      if ($certo -or $n -ne $of.perfis) { continue }
      throw 'Feche o launcher do Minecraft e clique em JOGAR.'
    }
    $agora = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    if (-not $p) { $p = [pscustomobject]@{ name = 'CobbleSpin'; type = 'custom'; created = $agora; icon = $(if (Test-Path -LiteralPath (Join-Path $Casa 'icone.png')) { 'data:image/png;base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $Casa 'icone.png'))) } else { 'Grass' }) } }
    foreach ($k in @{ gameDir = $pasta; lastVersionId = $versaoId; javaArgs = $java; lastUsed = $agora }.GetEnumerator()) { $p | Add-Member -Force -NotePropertyName $k.Key -NotePropertyValue $k.Value }
    $o.profiles | Add-Member -Force -NotePropertyName cobblespin -NotePropertyValue $p
    if ($tem -and -not (Test-Path -LiteralPath "$f.antes-do-cobblespin")) { Copy-Item -LiteralPath $f -Destination "$f.antes-do-cobblespin" }
    [IO.File]::WriteAllText("$f.novo", ($o | ConvertTo-Json -Depth 30), (New-Object Text.UTF8Encoding $false)); Move-Item -Force -LiteralPath "$f.novo" -Destination $f
  }
}
# quem abre o launcher por conta propria, sem o JOGAR, tambem recebe a memoria e a versao certas
function AcertaPerfil {
  if ((Direto) -or $S.jogo.modrinth) { return }
  if ($S.via.raiz) {
    $f = Join-Path $S.via.raiz 'instance.cfg'; if (-not (Test-Path -LiteralPath $f)) { return }; $t = [IO.File]::ReadAllText($f); $n = $t -replace '(?m)^MaxMemAlloc=\d+', "MaxMemAlloc=$(1024 * (MemoriaJogo))"
    if ($n -ne $t) { [IO.File]::WriteAllText($f, $n) }; return
  }
  PerfilCerto
  try { TiraAntiga $S.m.jogo.fabric } catch { Anota "versao antiga: $($_.Exception.Message)" }
}
function PerfilCerto {
  $e = LeJson (Estado (PastaJogo)); if (-not $e -or -not $e.perfil) { return }
  $n = @('launcher_profiles.json', 'launcher_profiles_microsoft_store.json' | Where-Object { Test-Path -LiteralPath (Join-Path (PastaMinecraft) $_) })[0]
  try { PoePerfil @{ perfis = $(if ($n) { $n } else { 'launcher_profiles.json' }) } $e.perfil } catch { Anota "perfil: $($_.Exception.Message)" }
}
# tira a versao que nos pusemos com o nome do Fabric. So se o arquivo e o nosso, igualzinho, e nenhum perfil da pessoa usa ela
function TiraAntiga($v) {
  if (-not $v -or -not $v.antiga -or $v.antiga.id -eq $v.id -or (OficialAberto)) { return }
  $mc = PastaMinecraft; $d = Join-Path $mc "versions/$($v.antiga.id)"; $j = Join-Path $d "$($v.antiga.id).json"
  if (-not (Test-Path -LiteralPath $j) -or (Hash512 $j) -ne $v.antiga.sha512 -or -not (Test-Path -LiteralPath (Join-Path $mc "versions/$($v.id)/$($v.id).json"))) { return }
  foreach ($n in 'launcher_profiles.json', 'launcher_profiles_microsoft_store.json') {
    $f = Join-Path $mc $n; if (-not (Test-Path -LiteralPath $f)) { continue }; $o = LeJson $f; if (-not $o) { return }
    if ($o.profiles) { foreach ($p in $o.profiles.PSObject.Properties) { if ($p.Value.lastVersionId -eq $v.antiga.id) { return } } }
  }
  if (@(Get-ChildItem -Force -LiteralPath $d | Where-Object { $_.PSIsContainer -or $_.Name -notin "$($v.antiga.id).json", "$($v.antiga.id).jar" }).Count) { return }
  Remove-Item -Recurse -Force -LiteralPath $d; Anota "versao com o nome antigo tirada: $d"
}
# --- por onde a pessoa ja abre o Minecraft. Achado sozinho; ninguem precisa escolher nada
# programas do PC, lidos dos atalhos da Area de Trabalho e do Menu Iniciar: serve para achar os launchers
function Programas {
  $l = @{}
  try {
    $w = New-Object -ComObject WScript.Shell
    foreach ($n in 'Desktop', 'CommonDesktopDirectory', 'Programs', 'CommonPrograms') {
      $d = [Environment]::GetFolderPath($n); if (-not $d) { continue }
      foreach ($x in Get-ChildItem -LiteralPath $d -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue) {
        try {
          $a = $w.CreateShortcut($x.FullName); $alvo = [string]$a.TargetPath; $arg = [string]$a.Arguments
          if ($alvo -notmatch '\.(exe|jar)$' -or $x.BaseName -match '^(desinstalar|uninstall)' -or $arg -match 'atualizador\.ps1' -or -not (Test-Path -LiteralPath $alvo -PathType Leaf)) { continue }
          # atalho com opcoes, ou que abre um .jar, so funciona inteiro
          $k = $x.BaseName.ToLower(); if (-not $l[$k]) { $l[$k] = [pscustomobject]@{ nome = $x.BaseName; alvo = $alvo; abre = $(if ($arg -or $alvo -like '*.jar') { $x.FullName } else { $alvo }) } }
        } catch { }
      }
    }
  } catch { Anota "atalhos: $($_.Exception.Message)" }
  return , @($l.Values | Sort-Object nome)
}
function AchaExe($nome, $lugares) { foreach ($p in @($lugares) + @($S.programas | ForEach-Object { $_.alvo })) { if ($p -and (($p -split '[\\/]')[-1] -eq $nome) -and (Test-Path -LiteralPath $p -PathType Leaf)) { return $p } }; return $null }
function AchaProgramaModrinth {
  try { $c = [string](Get-ItemProperty -LiteralPath 'Registry::HKEY_CLASSES_ROOT\modrinth\shell\open\command' -ErrorAction Stop).'(default)'; if ($c -match '^"([^"]+)"' -and (Test-Path -LiteralPath $Matches[1])) { return $Matches[1] } } catch { }
  return (AchaExe 'Modrinth App.exe' @((Join-Path $env:LOCALAPPDATA 'Modrinth App\Modrinth App.exe'), 'C:\Program Files\Modrinth App\Modrinth App.exe'))
}
# Prism e MultiMC guardam cada jogo numa pasta de formato aberto e abrem direto com "-l nome"
function ViaMulti($id, $nome, $exe) {
  if (-not $exe) { return }
  $d = Split-Path $exe -Parent
  if ($id -eq 'prism') { if (Test-Path -LiteralPath (Join-Path $d 'UserData')) { $d = Join-Path $d 'UserData' } elseif (-not (Test-Path -LiteralPath (Join-Path $d 'portable.txt'))) { $d = Join-Path $env:APPDATA 'PrismLauncher' } }
  $cfg = Join-Path $d $(if ($id -eq 'prism') { 'prismlauncher.cfg' } else { 'multimc.cfg' }); if (-not (Test-Path -LiteralPath $cfg)) { return }  # nunca foi aberto
  $i = 'instances'; foreach ($l in [IO.File]::ReadAllLines($cfg)) { if ($l -match '^InstanceDir=(.+)$') { $i = $Matches[1].Trim('"', ' ').Replace('\\', '\') } }
  if (-not [IO.Path]::IsPathRooted($i)) { $i = Join-Path $d $i }
  $raiz = Join-Path $i 'CobbleSpin'; $usado = $false; $tem = $false
  foreach ($x in @(Get-ChildItem -Directory -LiteralPath $i -ErrorAction SilentlyContinue)) {
    if (-not (Test-Path -LiteralPath (Join-Path $x.FullName 'instance.cfg'))) { continue }; $usado = $true
    if (-not $tem -and (JarJojo (Join-Path (RaizDoJogo $x.FullName) 'mods'))) { $raiz = $x.FullName; $tem = $true }
  }
  return @{ id = $id; nome = $nome; exe = $exe; raiz = $raiz; pasta = (RaizDoJogo $raiz); tem = $tem; usado = $usado; direto = $true }
}
function RaizDoJogo($raiz) { $a = Join-Path $raiz 'minecraft'; if (Test-Path -LiteralPath $a) { return $a }; return (Join-Path $raiz '.minecraft') }
function Vias {
  $l = @(); $S.programas = Programas
  $l += @(ViaMulti 'prism' 'Prism Launcher' (AchaExe 'prismlauncher.exe' @(Join-Path $env:LOCALAPPDATA 'Programs\PrismLauncher\prismlauncher.exe')))
  $l += @(ViaMulti 'multimc' 'MultiMC' (AchaExe 'MultiMC.exe' @()))
  $mr = AchaModrinth; $exe = $(if ($mr) { AchaProgramaModrinth })
  if ($mr) {
    $i = AchaInstancia $mr; $usado = $false; try { $usado = [bool]@(ConsultaSqlite $mr.db 'select username from minecraft_users limit 1').Count } catch { }
    if ($i -or $exe) { $l += @{ id = 'modrinth'; nome = 'Modrinth'; exe = $exe; instancia = $i; pasta = $i.pasta; tem = [bool]$i; usado = $usado; direto = $true } }
  }
  $of = AchaOficial; $S.oficial = $of
  if ($of -and (PastaMinecraft) -eq (PastaPadrao)) { $l += @{ id = 'oficial'; nome = 'launcher oficial'; exe = $of.exe; pasta = (PastaJogo); tem = (JogoInstalado); usado = [bool](ContaOficial) } }
  return , @($l | Where-Object { $_ })
}
# o que ja tem o CobbleSpin vale mais; depois o que a pessoa usa; depois o que cai direto no jogo
function EscolheVia {
  $c = LeConfig; $l = Vias; $S.vias = $l; $v = $null
  # escolheu a .minecraft: e la que fica. Sem o launcher oficial para abrir, a pessoa abre o dela
  if ($c.pasta) { $v = @($l | Where-Object { $_.id -eq 'oficial' })[0]; if (-not $v) { $v = @{ id = 'pasta'; nome = ''; pasta = (PastaJogo); tem = (JogoInstalado) } } }
  if (-not $v -and $c.jeito) { $v = @($l | Where-Object { $_.id -eq $c.jeito })[0] }
  if (-not $v) { $nota = -1; foreach ($x in $l) { $n = 100 * [int]$x.tem + 10 * [int]$x.usado + [int][bool]$x.direto; if ($n -gt $nota) { $nota = $n; $v = $x } } }
  if (-not $v) { $v = @{ id = 'nenhum'; nome = ''; pasta = (PastaJogo); tem = (JogoInstalado) } }
  Anota "abre por: $($v.id) (achei: $(($l | ForEach-Object { $_.id }) -join ', '))"; $S.via = $v; return $v
}
# cria ou acerta a instancia do Prism e do MultiMC: versao do Minecraft, Fabric e memoria
function PoeInstancia($v, $m) {
  New-Item -ItemType Directory -Force -Path $v.raiz | Out-Null
  $fl, $mc = $m.jogo.loader -split '\+'; $f = Join-Path $v.raiz 'mmc-pack.json'; $o = LeJson $f; $quer = @{ 'net.minecraft' = $mc; 'net.fabricmc.fabric-loader' = $fl }
  if (-not $o) { GravaJson $f @{ formatVersion = 1; components = @(@{ uid = 'net.minecraft'; version = $mc; important = $true }, @{ uid = 'net.fabricmc.fabric-loader'; version = $fl }) } }
  else { $muda = $false; foreach ($x in $o.components) { if ($quer[$x.uid] -and $x.version -ne $quer[$x.uid]) { $x.version = $quer[$x.uid]; $x.PSObject.Properties.Remove('cachedVersion'); $muda = $true } }; if ($muda) { GravaJson $f $o } }
  $f = Join-Path $v.raiz 'instance.cfg'
  if (-not (Test-Path -LiteralPath $f)) { [IO.File]::WriteAllText($f, "InstanceType=OneSix`nname=CobbleSpin`niconKey=default`nOverrideMemory=true`nMinMemAlloc=1024`nMaxMemAlloc=$(1024 * (MemoriaJogo))`n") }
}
function AbreMulti {
  try { $v = $S.via; $a = '-l "' + (Split-Path $v.raiz -Leaf) + '"'; $onde = OndeJogar; if ($onde) { $a += " -s $onde" }; Start-Process -FilePath $v.exe -ArgumentList $a -WorkingDirectory (Split-Path $v.exe -Parent); Diz 'Abrindo o jogo' 100 }
  catch { Anota "multi: $($_.Exception.Message)"; Diz "Não consegui abrir o jogo: $($_.Exception.Message)" 0 } finally { $S.fim = $true }
}
# manda o pacote para o Modrinth e espera a pessoa confirmar la; quando ele termina, o JOGAR ja fica pronto
function Importa($m) {
  $f = Join-Path $Casa "CobbleSpin-$($m.versao).mrpack"; Diz 'Baixando o pacote do jogo' 0
  Baixa $m.jogo.mrpack.url $f $m.jogo.mrpack.sha512 $m.jogo.mrpack.tamanho 0 ([long]$m.jogo.mrpack.tamanho)
  Get-ChildItem -LiteralPath $Casa -Filter 'CobbleSpin-*.mrpack' | Where-Object { $_.FullName -ne $f } | Remove-Item -Force -ErrorAction SilentlyContinue
  if (-not $S.via.exe) { throw 'Não achei o programa que instala o jogo.' }
  Start-Process -FilePath $S.via.exe -ArgumentList ('"' + $f + '"'); Diz 'Confirme na janela que abriu' 100
  $S.cancela = $false; $S.entrando = $true; $nova = [version]$m.versao
  try { foreach ($i in 1..600) { Start-Sleep -Seconds 1; if ($S.cancela -or $S.para) { Diz 'Instalação cancelada' 0; return $false }; if ($i % 3) { continue }; $x = AchaInstancia (AchaModrinth); if ($x -and $x.versao -ge $nova) { Start-Sleep -Seconds 3; return $true } } } finally { $S.entrando = $false }
  Diz 'Já confirmou? Clique em Conferir.' 0; return $false
}
function AbreModrinth {
  try {
    if (-not $S.jogo.id) { throw 'Não achei o jogo. Clique em Conferir.' }
    $u = 'modrinth://launch/instance/' + [Uri]::EscapeDataString($S.jogo.id); $onde = OndeJogar; if ($onde) { $u += '?server=' + [Uri]::EscapeDataString($onde) }
    Start-Process $u; Diz $(if ($onde) { 'Abrindo o jogo' } else { 'Abrindo o jogo' }) 100
  } catch { Anota "modrinth: $($_.Exception.Message)"; Diz "Não consegui abrir o jogo: $($_.Exception.Message)" 0 } finally { $S.fim = $true }
}
function AbreJogo {
  try {
    $so = $S.via.id -eq 'pasta'; $of = $(if ($so) { @{ perfis = 'launcher_profiles.json' } } else { AchaOficial }); if (-not $of) { throw 'Não achei o launcher do Minecraft. Clique em Conferir.' }
    $e = LeJson (Estado (PastaJogo)); if (-not $e -or -not $e.perfil) { throw 'A instalação ficou pela metade. Clique em Conferir.' }
    PoePerfil $of $e.perfil
    if ($so) { Diz 'Abra o seu Minecraft e escolha CobbleSpin' 100 } else { Start-Process $of.abre; Diz 'Escolha CobbleSpin no Minecraft que abriu' 100 }
  } catch { Anota "jogar: $($_ | Out-String)"; Diz $_.Exception.Message 0 } finally { $S.fim = $true }
}

# ---------------------------------------------------------------- jogo direto: login da Microsoft aqui e o nosso launcher abre o Java
function Direto { return [bool]$ClienteMs }

# baixa muitos arquivos pequenos de uma vez, conferindo o SHA-1 que a Mojang publica
function PreparaBaixador {
  if ('CobbleSpin.Baixador' -as [type]) { return }
  Add-Type -IgnoreWarnings -TypeDefinition @'
using System; using System.Collections.Generic; using System.IO; using System.Net; using System.Security.Cryptography; using System.Threading;
namespace CobbleSpin { public class Baixador {
 readonly Queue<string[]> fila = new Queue<string[]>(); readonly List<Thread> ts = new List<Thread>(); int vivos; long lido; volatile string erro;
 public long Lido { get { return Interlocked.Read(ref lido); } } public string Erro { get { return erro; } } public bool Fim { get { return Interlocked.CompareExchange(ref vivos, 0, 0) == 0; } }
 public void Poe(string url, string dest, string sha1) { fila.Enqueue(new[] { url, dest, sha1 }); }
 public void Comeca(int n) { ServicePointManager.DefaultConnectionLimit = Math.Max(ServicePointManager.DefaultConnectionLimit, n + 4); vivos = n; for (int i = 0; i < n; i++) { var t = new Thread(Anda); t.IsBackground = true; ts.Add(t); t.Start(); } }
 void Anda() { try { while (erro == null) { string[] a; lock (fila) { if (fila.Count == 0) return; a = fila.Dequeue(); } Um(a); } } catch (Exception e) { erro = e.Message; } finally { Interlocked.Decrement(ref vivos); } }
 void Um(string[] a) { string ult = ""; Directory.CreateDirectory(Path.GetDirectoryName(a[1])); string tmp = a[1] + "." + Guid.NewGuid().ToString("N").Substring(0, 6) + ".parcial";
  for (int k = 0; k < 4 && erro == null; k++) { long aqui = 0; try {
    var q = (HttpWebRequest)WebRequest.Create(a[0]); q.UserAgent = "atualizador/1.0"; q.Timeout = 20000; q.ReadWriteTimeout = 30000; string h;
    using (var r = q.GetResponse()) using (var s = r.GetResponseStream()) using (var o = File.Create(tmp)) using (var x = SHA1.Create()) { var b = new byte[65536]; int n;
     while ((n = s.Read(b, 0, b.Length)) > 0) { o.Write(b, 0, n); x.TransformBlock(b, 0, n, null, 0); aqui += n; Interlocked.Add(ref lido, n); } x.TransformFinalBlock(b, 0, 0); h = BitConverter.ToString(x.Hash).Replace("-", "").ToLowerInvariant(); }
    if (h != a[2]) throw new IOException("o arquivo veio corrompido"); if (File.Exists(a[1])) File.Delete(a[1]); File.Move(tmp, a[1]); return;
   } catch (Exception e) { ult = e.Message; Interlocked.Add(ref lido, -aqui); try { File.Delete(tmp); } catch { } Thread.Sleep(600 * (k + 1)); } }
  throw new Exception("Não consegui baixar " + Path.GetFileName(a[1]) + ": " + ult); } } }
'@
}
function Hash1($f) { return (Get-FileHash -LiteralPath $f -Algorithm SHA1).Hash.ToLower() }
function BaixaMuitos($lista, $texto) {
  # tamanho igual basta aqui: o conteudo foi conferido quando baixou
  $falta = @($lista | Where-Object { $x = [IO.FileInfo]$_.dest; -not $x.Exists -or $x.Length -ne $_.tamanho }); if (-not $falta.Count) { return }
  $total = 0L; foreach ($a in $falta) { $total += [long]$a.tamanho }; TemEspaco $falta[0].dest $total; PreparaBaixador
  $b = New-Object CobbleSpin.Baixador; foreach ($a in $falta) { $b.Poe($a.url, $a.dest, $a.sha1) }
  Diz ('{0} ({1:0} MB)' -f $texto, ($total / 1MB)) 0
  $b.Comeca(12); while (-not $b.Fim) { Start-Sleep -Milliseconds 150; $S.pct = [math]::Min(100, 100 * $b.Lido / [math]::Max(1, $total)) }
  if ($b.Erro) { throw $b.Erro }
}
function ArquivoMojang($a, $dest) { if (-not (Test-Path -LiteralPath $dest) -or (Hash1 $dest) -ne $a.sha1) { BaixaMuitos @(@{ url = $a.url; dest = $dest; sha1 = $a.sha1; tamanho = -1 }) 'Baixando a lista de arquivos do Minecraft' } }
function PastaJava($l) { return (Join-Path $Casa "java/$($l.java.versao)") }
# Minecraft e Java, direto da Mojang. No lugar de sempre (.minecraft), entao o que a pessoa ja tinha e aproveitado
function PoeMinecraft($m) {
  $fl = Join-Path $Casa 'lanca.json'; Baixa $m.jogo.lanca.url $fl $m.jogo.lanca.sha512 0 0 0; $l = LeJson $fl
  $pronto = Join-Path $Casa 'minecraft-pronto.txt'; $mc = PastaMinecraft
  if ((Test-Path -LiteralPath $pronto) -and [IO.File]::ReadAllText($pronto) -eq $m.jogo.lanca.sha512 -and (Test-Path -LiteralPath (Join-Path (PastaJava $l) 'bin/javaw.exe')) -and (Test-Path -LiteralPath (Join-Path $mc $l.cliente.caminho))) { return }
  $lista = @(@($l.cliente) + @($l.libs) | ForEach-Object { @{ url = $_.url; dest = (Join-Path $mc $_.caminho); sha1 = $_.sha1; tamanho = $_.tamanho } })
  $fi = Join-Path $mc "assets/indexes/$($l.assets.id).json"; ArquivoMojang $l.assets $fi
  $visto = @{}
  foreach ($p in (LeJson $fi).objects.PSObject.Properties) { $h = $p.Value.hash; if ($visto[$h]) { continue }; $visto[$h] = 1; $s2 = $h.Substring(0, 2) + '/' + $h; $lista += @{ url = "https://resources.download.minecraft.net/$s2"; dest = (Join-Path $mc "assets/objects/$s2"); sha1 = $h; tamanho = $p.Value.size } }
  BaixaMuitos $lista 'Baixando o Minecraft'
  $fj = Join-Path $Casa 'java.json'; ArquivoMojang $l.java $fj; $pj = PastaJava $l
  BaixaMuitos @(foreach ($p in (LeJson $fj).files.PSObject.Properties) { if ($p.Value.type -eq 'file') { $r = $p.Value.downloads.raw; @{ url = $r.url; dest = (Join-Path $pj $p.Name); sha1 = $r.sha1; tamanho = $r.size } } }) 'Baixando o Java'
  [IO.File]::WriteAllText($pronto, $m.jogo.lanca.sha512)
}

# --- conta: o nome fica em conta.json; a chave fica cifrada pelo Windows em conta.dat e so abre neste usuario deste PC
function Cifra($t) { Add-Type -AssemblyName System.Security; return , [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($t), $null, 'CurrentUser') }
function Decifra($b) { Add-Type -AssemblyName System.Security; return [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect($b, $null, 'CurrentUser')) }
function GravaChaves($o) { [IO.File]::WriteAllBytes((Join-Path $Casa 'conta.dat'), (Cifra ($o | ConvertTo-Json -Compress))) }
function LeChaves { $f = Join-Path $Casa 'conta.dat'; if (Test-Path -LiteralPath $f) { try { return (Decifra ([IO.File]::ReadAllBytes($f)) | ConvertFrom-Json) } catch { Anota 'conta: a chave guardada nao abriu' } }; return $null }
function TemConta { return [bool]((LeJson (Join-Path $Casa 'conta.json')) -and (Test-Path -LiteralPath (Join-Path $Casa 'conta.dat'))) }
function SaiDaConta { foreach ($n in 'conta.dat', 'conta.json') { Remove-Item -Force -LiteralPath (Join-Path $Casa $n) -ErrorAction SilentlyContinue }; $S.conta = $null; if ($S.jogo.estado -in 'pronto', 'semrede') { $S.jogo.estado = 'entrar' } }

# devolve @{ cod; o }. Nunca anota corpo nem cabecalho: ali passam as chaves da conta
function Pede($metodo, $url, $corpo, $tipo = 'application/json', $chave = '') {
  $q = [Net.HttpWebRequest]::Create($url); $q.Method = $metodo; $q.Accept = 'application/json'; $q.UserAgent = 'atualizador/1.0'; $q.Timeout = 30000
  if ($chave) { $q.Headers.Add('Authorization', "Bearer $chave") }
  if ($corpo) { $b = [Text.Encoding]::UTF8.GetBytes($corpo); $q.ContentType = $tipo; $q.ContentLength = $b.Length; $s1 = $q.GetRequestStream(); $s1.Write($b, 0, $b.Length); $s1.Close() }
  try { $r = $q.GetResponse() } catch {
    $x = $_.Exception; while ($x -and -not ($x -is [Net.WebException])) { $x = $x.InnerException }
    if (-not $x -or -not $x.Response) { throw 'Sem conexão com a Microsoft. Confira a internet e tente de novo.' }; $r = $x.Response
  }
  $cod = [int]$r.StatusCode; $l = New-Object IO.StreamReader $r.GetResponseStream(); $t = $l.ReadToEnd(); $l.Close(); $r.Close()
  $o = $null; try { $o = $t | ConvertFrom-Json } catch { }
  Anota ('conta: {0} {1}' -f $cod, ([Uri]$url).AbsolutePath); return @{ cod = $cod; o = $o }
}
function Formulario($h) { return (($h.GetEnumerator() | ForEach-Object { $_.Key + '=' + [Uri]::EscapeDataString($_.Value) }) -join '&') }
function B64Url($b) { return [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
function Sorteia($n) { $b = New-Object byte[] $n; $g = [Security.Cryptography.RandomNumberGenerator]::Create(); $g.GetBytes($b); return (B64Url $b) }

# abre a pagina da Microsoft no navegador da pessoa; a senha nunca passa por aqui. A resposta volta por localhost
function CodigoDoNavegador {
  $v = Sorteia 48; $est = Sorteia 16; $des = B64Url ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($v)))
  $o = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $o.Start(); $volta = "http://localhost:$($o.LocalEndpoint.Port)"
  try {
    Start-Process ("$UrlMs/authorize?" + (Formulario @{ client_id = $ClienteMs; response_type = 'code'; redirect_uri = $volta; response_mode = 'query'; scope = 'XboxLive.signin offline_access'; prompt = 'select_account'; state = $est; code_challenge = $des; code_challenge_method = 'S256' }))
    Diz 'Entre com a sua conta Microsoft no navegador que abriu' 0
    $ate = (Get-Date).AddMinutes(10)
    while ((Get-Date) -lt $ate) {
      if ($S.cancela) { throw 'Login cancelado.' }
      if (-not $o.Pending()) { Start-Sleep -Milliseconds 200; continue }
      $c = $o.AcceptTcpClient()
      try {
        $c.ReceiveTimeout = 3000; $n = $c.GetStream(); $linha = (New-Object IO.StreamReader $n).ReadLine()
        if ($linha -notmatch '^GET /\?(\S+) HTTP') { $x = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 404 Not Found`r`nContent-Length: 0`r`nConnection: close`r`n`r`n"); $n.Write($x, 0, $x.Length); continue }
        $h = @{}; foreach ($p in $Matches[1] -split '&') { $k, $w1 = $p -split '=', 2; $h[$k] = [Uri]::UnescapeDataString("$w1".Replace('+', ' ')) }
        if ($h.state -cne $est) { $x = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 400 Bad Request`r`nContent-Length: 0`r`nConnection: close`r`n`r`n"); $n.Write($x, 0, $x.Length); continue }
        $pg = [Text.Encoding]::UTF8.GetBytes('<!doctype html><meta charset="utf-8"><title>CobbleSpin</title><body style="background:#0A1620;color:#F2FAFF;font:20px sans-serif;text-align:center;padding-top:20vh">' + $(if ($h.code) { 'Pronto! Pode fechar esta aba e voltar ao CobbleSpin.' } else { 'O login não foi feito. Volte ao CobbleSpin e tente de novo.' }))
        $x = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $($pg.Length)`r`nConnection: close`r`n`r`n"); $n.Write($x, 0, $x.Length); $n.Write($pg, 0, $pg.Length); $n.Flush()
        if (-not $h.code) { Anota "conta: a Microsoft recusou ($($h.error))"; throw 'O login não foi feito. Tente de novo.' }
        return @{ code = $h.code; code_verifier = $v; redirect_uri = $volta }
      } catch [IO.IOException] { } finally { $c.Close() }
    }
    throw 'O login demorou demais. Clique para tentar de novo.'
  } finally { $o.Stop() }
}
function ChaveMicrosoft($h) {
  $h.client_id = $ClienteMs; $h.scope = 'XboxLive.signin offline_access'
  $r = Pede 'POST' "$UrlMs/token" (Formulario $h) 'application/x-www-form-urlencoded'
  if ($r.cod -ne 200 -or -not $r.o.access_token) { Anota "conta: $($r.o.error)"; if ($r.o.error -eq 'invalid_grant') { SaiDaConta; throw 'Seu login venceu. Entre de novo.' }; throw 'A Microsoft não aceitou o login agora. Tente de novo.' }
  return $r.o
}
# Microsoft, Xbox, Minecraft; confere que a conta tem o jogo e guarda o resultado
function ChaveMinecraft($ms) {
  Diz 'Conferindo a sua conta do Minecraft' 50
  $r = Pede 'POST' "$UrlXbl/user/authenticate" (@{ Properties = @{ AuthMethod = 'RPS'; SiteName = 'user.auth.xboxlive.com'; RpsTicket = "d=$($ms.access_token)" }; RelyingParty = 'http://auth.xboxlive.com'; TokenType = 'JWT' } | ConvertTo-Json -Depth 5)
  if ($r.cod -ne 200) { throw 'O Xbox não aceitou o login agora. Tente de novo daqui a pouco.' }
  $r = Pede 'POST' "$UrlXsts/xsts/authorize" (@{ Properties = @{ SandboxId = 'RETAIL'; UserTokens = @($r.o.Token) }; RelyingParty = 'rp://api.minecraftservices.com/'; TokenType = 'JWT' } | ConvertTo-Json -Depth 5)
  if ($r.cod -ne 200) {
    Anota "conta: XErr $($r.o.XErr)"
    throw $(switch ("$($r.o.XErr)") { '2148916227' { 'Essa conta está banida do Xbox.' } '2148916233' { 'Essa conta ainda não tem perfil do Xbox. Crie um em xbox.com e tente de novo.' } '2148916235' { 'O Xbox não funciona no país dessa conta.' } '2148916238' { 'Conta de menor de idade: um adulto precisa pôr ela numa família da Microsoft.' } default { 'O Xbox recusou essa conta.' } })
  }
  $r = Pede 'POST' "$UrlMc/authentication/login_with_xbox" (@{ identityToken = "XBL3.0 x=$($r.o.DisplayClaims.xui[0].uhs);$($r.o.Token)" } | ConvertTo-Json)
  if ($r.cod -eq 403) { throw 'O Minecraft ainda não liberou o login do nosso launcher. Avise a equipe do servidor.' }
  if ($r.cod -ne 200) { throw 'O Minecraft não aceitou o login agora. Tente de novo daqui a pouco.' }
  $k = $r.o.access_token; $vence = [DateTime]::UtcNow.AddSeconds([int]$r.o.expires_in - 1800).ToString('o')
  $r = Pede 'GET' "$UrlMc/entitlements/license?requestId=$([guid]::NewGuid())" $null '' $k
  if ($r.cod -ne 200) { throw 'Não consegui conferir se a conta tem o Minecraft. Tente de novo.' }
  if (-not @($r.o.items | Where-Object { $_.name -in 'product_minecraft', 'game_minecraft' }).Count) { throw 'Essa conta não tem o Minecraft Java. Entre com a conta que comprou o jogo.' }
  $r = Pede 'GET' "$UrlMc/minecraft/profile" $null '' $k
  if ($r.cod -eq 404) { throw 'Essa conta ainda não escolheu o nome no Minecraft. Escolha em minecraft.net e tente de novo.' }
  if ($r.cod -ne 200 -or -not $r.o.id) { throw 'Não consegui ler o seu perfil do Minecraft. Tente de novo.' }
  GravaChaves @{ renova = $ms.refresh_token; chave = $k; vence = $vence }
  GravaJson (Join-Path $Casa 'conta.json') @{ nome = $r.o.name; id = $r.o.id }
  return @{ nome = $r.o.name; id = $r.o.id; chave = $k }
}
function ContaPronta {
  $c = LeJson (Join-Path $Casa 'conta.json'); $k = LeChaves; if (-not $c -or -not $k) { SaiDaConta; throw 'Entre com a sua conta para jogar.' }
  if ([DateTime]::Parse($k.vence, [cultureinfo]::InvariantCulture, 'RoundtripKind') -gt [DateTime]::UtcNow) { return @{ nome = $c.nome; id = $c.id; chave = $k.chave } }
  return (ChaveMinecraft (ChaveMicrosoft @{ grant_type = 'refresh_token'; refresh_token = $k.renova }))
}
function Entra {
  try {
    $S.cancela = $false; $S.entrando = $true; $h = CodigoDoNavegador; $S.entrando = $false
    $h.grant_type = 'authorization_code'; $c = ChaveMinecraft (ChaveMicrosoft $h); $S.conta = $null
    if ($S.jogo.estado -eq 'entrar') { $S.jogo.estado = 'pronto' }; Diz "Oi, $($c.nome)! Clique em JOGAR." 100
  } catch { Anota "entrar: $($_.Exception.Message)"; Diz $_.Exception.Message 0 } finally { $S.entrando = $false; $S.fim = $true }
}

# --- abre o jogo
function Aspas($t) { if ($t -match '[\s"]') { return '"' + $t.Replace('"', '\"') + '"' }; return $t }
function LinhaDoJogo($l, $c, $onde) {
  $mc = PastaMinecraft; $p = PastaJogo; $cp = (@($l.libs) + @($l.cliente) | ForEach-Object { Join-Path $mc $_.caminho }) -join [IO.Path]::PathSeparator
  $nat = Join-Path $Casa 'natives'; New-Item -ItemType Directory -Force -Path $nat | Out-Null
  $troca = @{ auth_player_name = $c.nome; version_name = $l.versao; game_directory = $p; assets_root = (Join-Path $mc 'assets'); assets_index_name = $l.assets.id; auth_uuid = $c.id; auth_access_token = $c.chave; clientid = $ClienteMs; auth_xuid = '0'; user_type = 'msa'; version_type = 'CobbleSpin'; natives_directory = $nat; launcher_name = 'CobbleSpin'; launcher_version = '1'; classpath = $cp }
  $a = @("-Xmx$(MemoriaJogo)G", '-XX:+UnlockExperimentalVMOptions', '-XX:+UseG1GC', '-XX:G1NewSizePercent=20', '-XX:G1ReservePercent=20', '-XX:MaxGCPauseMillis=50', '-XX:G1HeapRegionSize=32M') + @($l.jvm) + $l.principal + @($l.jogo)
  if ($onde) { $a += '--quickPlayMultiplayer', $onde }
  return (($a | ForEach-Object { $t = $_; foreach ($k in $troca.Keys) { $t = $t.Replace('${' + $k + '}', [string]$troca[$k]) }; Aspas $t }) -join ' ')
}
function OndeJogar { if (-not $S.vivo.responde) { return '' }; if ($S.srv.pasta) { $pt = PortaLocal $S.srv.pasta; if ($pt -eq 25565) { return 'localhost' }; return "localhost:$pt" }; return [string](LeConfig).endereco }
function AbreDireto {
  try {
    $l = LeJson (Join-Path $Casa 'lanca.json'); $java = $(if ($l) { Join-Path (PastaJava $l) 'bin/javaw.exe' }); if (-not $l -or -not (Test-Path -LiteralPath $java)) { throw 'A instalação ficou pela metade. Clique em Conferir.' }
    Diz 'Abrindo o jogo' 30; $c = ContaPronta
    $i = New-Object Diagnostics.ProcessStartInfo; $i.FileName = $java; $i.Arguments = LinhaDoJogo $l $c (OndeJogar); $i.WorkingDirectory = PastaJogo; $i.UseShellExecute = $false
    foreach ($v in 'JAVA_TOOL_OPTIONS', '_JAVA_OPTIONS', 'JDK_JAVA_OPTIONS') { $i.EnvironmentVariables.Remove($v) }
    $x = [Diagnostics.Process]::Start($i); Diz 'Abrindo o jogo. A primeira vez demora mais.' 60
    if ($x.WaitForExit(12000) -and $x.ExitCode -ne 0) { throw "O jogo fechou logo ao abrir (código $($x.ExitCode)). Veja logs/latest.log na pasta do jogo." }
    Diz 'Bom jogo!' 100
  } catch { Anota "jogar: $($_.Exception.Message)"; Diz $_.Exception.Message 0 } finally { $S.olha = $true; $S.fim = $true }
}

# quem jogava pelo Modrinth leva tudo: opcoes, mundos, mapas, mods extras. A pasta antiga nao e mexida.
# jar e zip viram atalho de disco (hard link): nao ocupam espaco de novo, e trocar um nao muda o outro
function TrazDoModrinth($de, $para) {
  $j = JarJojo (Join-Path $de 'mods'); if ($j -and (EmUso $j.arquivo)) { throw 'Feche o jogo para eu levar as suas configurações.' }
  Diz 'Trazendo as suas configurações' 0
  $fora = 'logs', 'crash-reports', '.mixin.out', 'debug'; $de = (Get-Item -LiteralPath $de).FullName; $lista = Split-Path (Estado $de) -Leaf; if ($lista -ne 'cobblespin.json') { $fora += 'CobbleSpin.json', 'CobbleSpin.jar' }
  $pend = New-Object Collections.Queue; $pend.Enqueue($de); $arqs = @(); $pastas = @()
  while ($pend.Count) {
    $d = $pend.Dequeue()
    foreach ($x in Get-ChildItem -Force -LiteralPath $d) {
      if (($x.Attributes -band [IO.FileAttributes]::ReparsePoint) -or ($d -eq $de -and $fora -contains $x.Name)) { continue }
      if ($x.PSIsContainer) { $pend.Enqueue($x.FullName); $pastas += $x.FullName } else { $arqs += $x }
    }
  }
  $outro = [IO.Path]::GetPathRoot($de) -ne [IO.Path]::GetPathRoot($para)  # em outro disco nao da para fazer link, tudo e copiado
  $tam = 0L; foreach ($a in $arqs) { if ($outro -or $a.Name -notmatch '\.(jar|zip)(\.disabled)?$') { $tam += $a.Length } }
  TemEspaco $para $tam
  $tmp = "$para-montando"; if (Test-Path -LiteralPath $tmp) { Remove-Item -Recurse -Force -LiteralPath $tmp }
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  foreach ($p in $pastas) { New-Item -ItemType Directory -Force -Path (Join-Path $tmp $p.Substring($de.Length + 1)) | Out-Null }
  $i = 0
  foreach ($a in $arqs) {
    $i++; $S.pct = 100 * $i / $arqs.Count; $d = Join-Path $tmp $(if ($a.FullName -eq (Join-Path $de $lista)) { Split-Path (Estado $para) -Leaf } else { $a.FullName.Substring($de.Length + 1) }); $feito = $false
    if ($a.Name -match '\.(jar|zip)(\.disabled)?$') { try { New-Item -ItemType HardLink -Path $d -Target $(if ($PSVersionTable.PSVersion.Major -lt 6) { [Management.Automation.WildcardPattern]::Escape($a.FullName) } else { $a.FullName }) -ErrorAction Stop | Out-Null; $feito = $true } catch { } }
    if (-not $feito) { Copy-Item -Force -LiteralPath $a.FullName -Destination $d }
  }
  if (Test-Path -LiteralPath $para) { Remove-Item -Recurse -Force -LiteralPath $para }  # so havia o arquivo da versao, que volta logo depois
  Move-Item -LiteralPath $tmp -Destination $para
  Anota "trazido de: $de ($($arqs.Count) arquivos)"
}
function TemEspaco($p, $tam) {
  $livre = $null; try { $livre = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($p))).AvailableFreeSpace } catch { return }
  $quer = $tam + 1GB; if ($livre -lt $quer) { throw ('Falta espaço no disco: precisa de {0:0.0} GB livres e tem {1:0.0} GB.' -f ($quer / 1GB), ($livre / 1GB)) }
}
function JogoInstalado($p = (PastaJogo)) { return [bool]((Test-Path -LiteralPath (Estado $p)) -and (JarJojo (Join-Path $p 'mods'))) }

# --- jogo: deixa a instancia igual a versao publicada, sem tocar em mundo, opcoes ou mod que a pessoa colocou
function AtualizaJogo($pasta, $m, $v) {
  $nova = [version]$m.versao; $jar = JarJojo (Join-Path $pasta 'mods')
  if ($jar -and $jar.versao -gt $nova) { return @{ estado = 'maisnova'; versao = "$($jar.versao)" } }
  $fe = Estado $pasta; $est = LeJson $fe
  New-Item -ItemType Directory -Force -Path (Join-Path $pasta 'mods') | Out-Null
  if ($v.id -eq 'modrinth') { if ($(if ($est) { $est.loader } else { $m.jogo.loader_antigo }) -ne $m.jogo.loader) { return @{ estado = 'instalar'; versao = "$($jar.versao)"; traz = $true } } }  # la quem troca o Fabric e o Modrinth
  elseif ($v.raiz) { PoeInstancia $v $m }
  else { PoeVersao $m }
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
  $novoEst = @{ versao = $m.versao; loader = $m.jogo.loader; perfil = $m.jogo.fabric.id; arquivos = $atual }
  if (-not $falta.Count -and -not $sobra.Count) { if (-not $est -or $est.versao -ne $m.versao -or $est.perfil -ne $m.jogo.fabric.id) { GravaJson $fe $novoEst }; return @{ estado = 'pronto'; versao = $m.versao } }
  if ($jar -and (EmUso $jar.arquivo)) { return @{ estado = 'aberto'; versao = "$($jar.versao)" } }
  Diz "Atualizando o jogo para a $($m.versao)" 0
  $tam = 0L; foreach ($a in $falta) { $tam += 2 * [long]$a.tamanho }; if ($falta.Count) { TemEspaco $pasta $tam; BaixaLista $falta }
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
# quem tem (ou ja teve) o servidor neste PC ve os controles dele; os outros so veem se esta ligado
function Dono { return [bool]($S.srv.pasta -or (LeConfig).servidor) }
function AchaServidor($c) {
  # a pasta escolhida uma vez fica valendo; a janela mostra qual e, e deixa trocar
  if (PastaServidor $c.servidor) { return $c.servidor }
  # a pasta sumiu: pergunta, em vez de trocar sozinho por outra copia com outro mundo
  if ($c.servidor) { Anota "a pasta do servidor sumiu: $($c.servidor)"; return $null }
  $onde = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName })
  $onde += @((Join-Path $HOME 'Downloads'), [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'))
  $l = foreach ($r in ($onde | Where-Object { $_ })) { foreach ($d in @(Get-ChildItem -Directory -Path (Join-Path $r '*') -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Servidor-JoJo|CobbleSpin' -and $_.Name -notmatch 'backup|c[oó]pia' })) { foreach ($p in $d.FullName, (Join-Path $d.FullName 'Servidor-JoJo')) {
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
  Diz 'Instalando no servidor' 100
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

$ChavePublica = '@@CHAVE@@'
# devolve os bytes da lista se a assinatura confere com a chave publica; senao, nada
function Confere($a) {
  try {
    $b = [Convert]::FromBase64String([string]$a.manifesto); $k = New-Object Security.Cryptography.RSACryptoServiceProvider; $k.PersistKeyInCsp = $false; $k.FromXmlString($ChavePublica)
    if ($b.Length -and $k.VerifyData($b, 'SHA256', [Convert]::FromBase64String([string]$a.assinatura))) { return , $b }
  } catch { Anota "assinatura: $($_.Exception.Message)" }
  return $null
}
function BuscaManifesto {
  # so vale a lista assinada com a chave do Rafael; ela traz o SHA-512 de todo o resto, inclusive deste programa
  $S.semassina = $false; $f = Join-Path $Casa 'manifesto.json'; $fa = Join-Path $Casa 'manifesto.assinado.json'
  Baixa "$Fonte/manifesto.assinado.json" $fa '' 0 0 0
  $b = Confere (LeJson $fa)
  if (-not $b) { $S.semassina = $true; throw 'A versão publicada não tem a assinatura certa. Não instalei nada dela.' }
  [IO.File]::WriteAllBytes($f, $b); $m = LeJson $f
  if (-not $m -or $m.formato -ne 1) { throw 'A lista de versões veio em um formato que eu não conheço.' }
  return $m
}

function Trabalha {
  try {
    Diz 'Procurando versão nova' 0
    $c = LeConfig; $m = $null; $semRede = ''
    try { $m = BuscaManifesto } catch { $semRede = $_.Exception.Message; Anota $semRede }
    if ($m) {
      $S.publicada = $m.versao; $S.m = $m
      if ($Eu -and (Hash512 $Eu) -ne $m.programa.sha512) {
        $n = Join-Path $Casa 'novo.ps1'; Baixa $m.programa.url $n $m.programa.sha512 0 0 0
        Move-Item -Force -LiteralPath $n -Destination $Eu; Anota 'atualizador trocado'; $S.reinicia = $true; return
      }
    }
    # jogo
    try {
      MudaPasta; $v = EscolheVia; $p = $v.pasta; $i = $v.instancia
      if ($i) {
        $r = $(if ($m) { AtualizaJogo $i.pasta $m $v } else { @{ estado = 'semrede'; versao = "$($i.versao)" } })
        $r.id = $i.id; $r.modrinth = $true; if ($r.estado -ne 'instalar') { $r.pasta = $i.pasta }; $S.jogo = $r
      }
      elseif ($v.id -eq 'modrinth' -or -not (JogoInstalado $p)) { $S.jogo = @{ estado = 'instalar'; traz = $v.id -ne 'modrinth' -and (Intocada $p) -and [bool](DeOnde $v) } }
      else {
        $r = $(if ($m) { AtualizaJogo $p $m $v } else { @{ estado = 'semrede'; versao = "$((JarJojo (Join-Path $p 'mods')).versao)" } })
        $r.pasta = $p; $r.multi = [bool]$v.raiz
        if (Direto) { if ($m -and $r.estado -ne 'aberto') { PoeMinecraft $m }; if ($r.estado -in 'pronto', 'maisnova', 'semrede' -and -not (TemConta)) { $r.estado = 'entrar' } }
        elseif ($r.estado -ne 'aberto' -and $v.id -eq 'nenhum') { $r.estado = 'semlauncher' }
        $S.jogo = $r; if ($r.estado -ne 'aberto') { AcertaPerfil }
      }
    } catch { Anota "ERRO jogo: $($_ | Out-String)"; $S.jogo = @{ estado = 'erro'; msg = $_.Exception.Message; id = $i.id; modrinth = [bool]$i; pasta = $(if ($i) { $i.pasta } elseif ($p -and (JogoInstalado $p)) { $p }) } }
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
    if ($S.semassina) { Diz 'Versão nova sem assinatura certa: não instalei.' 0 }
    elseif (-not $m) { Diz 'Sem conexão. Ainda dá para jogar.' 0 }
    elseif ($S.jogo.estado -eq 'erro' -or $S.srv.estado -eq 'erro') { Diz 'Algo falhou. Clique em Conferir de novo.' 0 }
    elseif ($S.jogo.mudou -or $S.srv.mudou) { Diz "Atualizado para a $($m.versao)" 100 }
    elseif ($S.jogo.estado -eq 'semlauncher') { Diz 'Instalado. Clique em JOGAR.' 100 }
    elseif ($S.jogo.estado -eq 'pronto' -and $S.srv.estado -eq 'nenhum' -and $c.servidor) { Diz 'Jogo atualizado. Não achei a pasta do servidor.' 100 }
    elseif ($S.jogo.estado -eq 'pronto' -and $S.srv.estado -in 'pronto', 'nenhum') { Diz 'Tudo atualizado' 100 }
    else { Diz $(if ($S.jogo.estado -eq 'instalar') { 'Clique em Instalar jogo' } else { 'Falta um passo seu' }) 100 }
  } catch { Anota "ERRO: $($_ | Out-String)"; Diz "Algo falhou: $($_.Exception.Message)" 0 } finally { $S.fim = $true }
}

# de onde trazer configuracoes, mundos e mods extras, quando a pessoa ja tinha o CobbleSpin em outro lugar
function DeOnde($v) { $o = [string](LeConfig).deonde; if ($o -and $o -ne $v.pasta -and (JogoInstalado $o)) { return $o }; $i = AchaInstancia (AchaModrinth); if ($i) { return $i.pasta }; if ($v.raiz -and (JogoInstalado)) { return (PastaJogo) }; return $null }
# Primeira instalacao: traz o que a pessoa tinha no Modrinth, baixa o resto e deixa o launcher oficial pronto
function Instala {
  try {
    Diz 'Preparando a instalação' 0
    $m = BuscaManifesto; $S.m = $m; $S.publicada = $m.versao; MudaPasta; $v = EscolheVia; $p = $v.pasta
    if ($v.id -eq 'modrinth') { if (Importa $m) { Trabalha }; return }
    if (Intocada $p) { $i = DeOnde $v; if ($i) { TrazDoModrinth $i $p } }
    $r = AtualizaJogo $p $m $v; $r.pasta = $p; $r.multi = [bool]$v.raiz
    if ($r.estado -eq 'aberto') { $S.jogo = $r; Diz 'Feche o jogo e clique em Conferir.' 0; return }
    if (Direto) { PoeMinecraft $m; if (-not (TemConta)) { $r.estado = 'entrar' } }
    elseif (-not $v.raiz) {
      $of = $(if ($v.id -eq 'oficial') { $S.oficial }); if ($v.id -eq 'nenhum') { $r.estado = 'semlauncher' }
      try { PoePerfil $(if ($of) { $of } else { @{ perfis = 'launcher_profiles.json' } }) $m.jogo.fabric.id } catch { Anota "perfil: $($_.Exception.Message)" }  # o JOGAR tenta de novo
    }
    Remove-Item -Recurse -Force -LiteralPath $Baixando -ErrorAction SilentlyContinue
    $S.jogo = $r; Diz $(if ($r.estado -eq 'entrar') { 'Tudo instalado. Entre com a sua conta.' } elseif ($r.estado -eq 'semlauncher') { 'Instalado. Clique em JOGAR.' } else { 'Instalado. Clique em JOGAR.' }) 100
  } catch { Anota "ERRO instalar: $($_ | Out-String)"; Diz "$($_.Exception.Message)" 0 } finally { $S.fim = $true }
}

# opcional: o launcher oficial, para quem ainda nao tem
function PoeOficial {
  try {
    if (InstalaOficial) { [void](EscolheVia); if ($S.jogo.estado -eq 'semlauncher') { $S.jogo.estado = 'pronto'; Diz 'Instalado. Clique em JOGAR.' 100 } else { Diz 'Minecraft instalado' 100 } }
    else { Diz 'Instale pela página que abriu e clique em Conferir.' 100 }
  } catch { Anota "oficial: $($_.Exception.Message)"; Diz $_.Exception.Message 0 } finally { $S.fim = $true }
}

# --- fotos e noticias da tela de inicio
function BaixaVisual {
  $m = $S.m; if (-not $m) { $m = LeJson (Join-Path $Casa 'manifesto.json') }; if (-not $m -or -not $m.visual) { return }
  $d = Join-Path $Casa 'fotos'; New-Item -ItemType Directory -Force -Path $d | Out-Null
  $usa = @{}; $pct = $S.pct
  foreach ($f in @($m.visual.fotos) + @($m.visual.noticias | ForEach-Object { $_.imagem })) {
    if (-not $f) { continue }; $n = $f.sha512.Substring(0, 24) + '.jpg'; $usa[$n] = 1; $p = Join-Path $d $n
    if (-not (Test-Path -LiteralPath $p)) { try { Baixa $f.url $p $f.sha512 0 0 0 } catch { Anota "foto: $($_.Exception.Message)" } }
  }
  Get-ChildItem -LiteralPath $d -Filter '*.jpg' | Where-Object { -not $usa[$_.Name] } | Remove-Item -Force -ErrorAction SilentlyContinue
  $S.visual = $m.visual
}

# --- quem esta jogando: so o nome e o numero da conta ativa. As senhas e chaves da conta nao sao usadas nem guardadas
function ContaOficial {
  if (Direto) { $a = LeJson (Join-Path $Casa 'conta.json'); if ($a) { return , @([string]$a.id, [string]$a.nome) }; return }
  foreach ($n in 'launcher_accounts_microsoft_store.json', 'launcher_accounts.json') {
    $a = LeJson (Join-Path (PastaMinecraft) $n); if (-not $a -or -not $a.activeAccountLocalId -or -not $a.accounts) { continue }
    $x = $a.accounts.PSObject.Properties[[string]$a.activeAccountLocalId]
    if ($x -and $x.Value.minecraftProfile.name) { return , @([string]$x.Value.minecraftProfile.id, [string]$x.Value.minecraftProfile.name) }
  }
}
function LeConta {
  try {
    $l = @(); $c = ContaOficial
    if ($c) { $l = @(, $c) } elseif (-not (Direto)) { $mr = AchaModrinth; if ($mr) { $l = ConsultaSqlite $mr.db 'select uuid, username from minecraft_users where active = 1 limit 1' } }
    if (-not $l.Count) { return }
    $u = $l[0][0] -replace '-', ''; $pele = Join-Path $Casa "pele-$u.png"; $S.conta = @{ nome = $l[0][1]; pele = $(if (Test-Path -LiteralPath $pele) { $pele }) }
    if (-not (Test-Path -LiteralPath $pele) -or (Get-Item -LiteralPath $pele).LastWriteTime -lt (Get-Date).AddDays(-1)) {
      $j = Join-Path $Casa 'perfil.json'; Baixa "https://sessionserver.mojang.com/session/minecraft/profile/$u" $j '' 0 0 0
      $t = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((LeJson $j).properties[0].value)) | ConvertFrom-Json
      if ($t.textures.SKIN.url) { Baixa ($t.textures.SKIN.url -replace '^http:', 'https:') $pele '' 0 0 0; $S.conta = @{ nome = $l[0][1]; pele = $pele } }
      Remove-Item -Force -LiteralPath $j -ErrorAction SilentlyContinue
    }
  } catch { Anota "conta: $($_.Exception.Message)" }
}

# --- pergunta ao servidor quantos estao jogando, do mesmo jeito que a lista de servidores do jogo faz
function PreparaRede {
  if ('CobbleSpin.Rede' -as [type]) { return }
  Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.Net.Sockets; using System.Text;
namespace CobbleSpin { public static class Rede {
 static void V(List<byte> b, int v) { uint u = (uint)v; do { byte x = (byte)(u & 127); u >>= 7; if (u != 0) x |= 128; b.Add(x); } while (u != 0); }
 static int LV(Stream s) { int r = 0, d = 0, b; do { b = s.ReadByte(); if (b < 0 || d > 28) throw new IOException("resposta cortada"); r |= (b & 127) << d; d += 7; } while ((b & 128) != 0); return r; }
 static byte[] L(Stream s, int n) { if (n < 0 || n > 2000000) throw new IOException("resposta grande"); var b = new byte[n]; int i = 0; while (i < n) { int k = s.Read(b, i, n - i); if (k <= 0) throw new IOException("resposta cortada"); i += k; } return b; }
 static void Manda(Stream s, List<byte> c) { var t = new List<byte>(); V(t, c.Count); t.AddRange(c); var a = t.ToArray(); s.Write(a, 0, a.Length); s.Flush(); }
 public static string[] Estado(string host, int porta, int ms) {
  using (var c = new TcpClient()) { var ar = c.BeginConnect(host, porta, null, null); if (!ar.AsyncWaitHandle.WaitOne(ms)) throw new IOException("sem resposta"); c.EndConnect(ar);
   c.NoDelay = true; c.ReceiveTimeout = ms; c.SendTimeout = ms; var s = c.GetStream();
   var h = new List<byte>(); V(h, 0); V(h, 767); var n = Encoding.UTF8.GetBytes(host); V(h, n.Length); h.AddRange(n); h.Add((byte)(porta >> 8)); h.Add((byte)porta); V(h, 1); Manda(s, h);
   Manda(s, new List<byte> { 0 }); LV(s); LV(s); string j = Encoding.UTF8.GetString(L(s, LV(s)));
   var p = new List<byte> { 1, 0, 0, 0, 0, 0, 0, 0, 7 }; var w = Stopwatch.StartNew(); Manda(s, p); LV(s); LV(s); L(s, 8);
   return new[] { j, Math.Max(1, w.ElapsedMilliseconds).ToString() }; } } } }
'@
}
function Endereco($t) { $h = "$t".Trim(); $p = 25565; if ($h -match '^(.+):(\d+)$') { $h = $Matches[1]; $p = [int]$Matches[2] }; return @{ host = $h; porta = $p } }
# endereco sem porta pode apontar para outra maquina e porta (registro SRV), como o jogo faz; guarda a resposta por 10 minutos
function AchaPorta($t) {
  $o = Endereco $t; if ("$t" -match ':\d+\s*$' -or $o.host -notmatch '\.[a-zA-Z][a-zA-Z0-9-]*$') { return $o }
  if ($script:Srv -and $script:Srv.nome -eq $o.host -and ((Get-Date) - $script:Srv.hora).TotalMinutes -lt 10) { return $script:Srv.onde }
  try { $r = @(Resolve-DnsName -Name "_minecraft._tcp.$($o.host)" -Type SRV -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object { $_.NameTarget -and $_.Port })[0]; if ($r) { $o = @{ host = $r.NameTarget; porta = [int]$r.Port } } } catch { }
  $script:Srv = @{ nome = (Endereco $t).host; hora = Get-Date; onde = $o }; return $o
}
function PortaLocal($pasta) { $f = Join-Path $pasta 'servidor/server.properties'; if (Test-Path -LiteralPath $f) { foreach ($l in [IO.File]::ReadAllLines($f)) { if ($l -match '^server-port=(\d+)') { return [int]$Matches[1] } } }; return 25565 }
function ProcessoServidor($pasta) {
  $r = (Join-Path $pasta 'servidor') + [IO.Path]::DirectorySeparatorChar
  return (Get-CimInstance Win32_Process -Filter "Name='java.exe'" | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($r, 'OrdinalIgnoreCase') } | Select-Object -First 1)
}
function LeFim($f, $bytes) {
  try { $h = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite, Delete') } catch { return '' }
  try { $n = [math]::Min($bytes, $h.Length); [void]$h.Seek(-$n, 'End'); $b = New-Object byte[] $n; $k = $h.Read($b, 0, $n); $t = [Text.Encoding]::UTF8.GetString($b, 0, $k); if ($n -lt $h.Length) { $t = $t.Substring($t.IndexOf("`n") + 1) }; return $t } finally { $h.Close() }
}
# Uma volta da vigia: o que esta ligado agora, sem mudar nada
function Olha {
  $v = @{ hora = Get-Date }; $c = LeConfig; $p = $S.srv.pasta; $g = $S.jogo.pasta
  if ($g) { $j = JarJojo (Join-Path $g 'mods'); $v.jogo = [bool]($j -and (EmUso $j.arquivo)) }
  $onde = $null
  if ($p) {
    $v.servidor = ServidorLigado $p; $onde = @{ host = '127.0.0.1'; porta = (PortaLocal $p) }
    if ($v.servidor) { try { $x = ProcessoServidor $p; if ($x) { $v.pid = [int]$x.ProcessId; $v.ram = [double]$x.WorkingSetSize / 1GB; if ($x.CommandLine -match '-Xmx(\d+)G') { $v.teto = [int]$Matches[1] } } } catch { } }
    $v.log = LeFim (Join-Path $p 'servidor/logs/latest.log') 40000
  } elseif ($c.endereco) { $onde = AchaPorta $c.endereco }
  if ($onde -and ($v.servidor -or -not $p)) {
    try { PreparaRede; $e = [CobbleSpin.Rede]::Estado($onde.host, $onde.porta, 2500); $j = $e[0] | ConvertFrom-Json; $v.responde = $true; $v.agora = $j.players.online; $v.max = $j.players.max; $v.ping = $e[1] } catch { $v.responde = $false }
  }
  $S.vivo = $v
}
function Vigia {
  $k = 0
  while (-not $S.para) {
    try { Olha } catch { Anota "vigia: $($_.Exception.Message)" }
    if ($S.fim -and -not $S.visual) { try { BaixaVisual } catch { Anota "visual: $($_.Exception.Message)" } }
    if ($S.fim -and -not $S.conta -and ($k -lt 3 -or $S.vivo.jogo -or (Direto))) { $k++; LeConta }
    foreach ($i in 1..25) { if ($S.para -or $S.olha) { $S.olha = $false; break }; Start-Sleep -Milliseconds 200 }
  }
}

# --- escreve um comando na janela do servidor, como se fosse digitado la
function DigitaNo($alvo, $texto) {
  Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
namespace CobbleSpin { public static class Tecla {
 [StructLayout(LayoutKind.Explicit, CharSet = CharSet.Unicode)] struct R { [FieldOffset(0)] public ushort tipo; [FieldOffset(4)] public int baixo; [FieldOffset(8)] public ushort vezes; [FieldOffset(10)] public ushort vk; [FieldOffset(12)] public ushort scan; [FieldOffset(14)] public char c; [FieldOffset(16)] public uint ctrl; }
 [DllImport("kernel32.dll")] static extern bool FreeConsole(); [DllImport("kernel32.dll", SetLastError = true)] static extern bool AttachConsole(int pid);
 [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateFileW(string n, uint a, uint s, IntPtr x, uint d, uint f, IntPtr t);
 [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool WriteConsoleInputW(IntPtr h, R[] r, int n, out int k);
 public static int Digita(int pid, string t) { FreeConsole(); if (!AttachConsole(pid)) return Marshal.GetLastWin32Error();
  IntPtr h = CreateFileW("CONIN$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero); if (h == new IntPtr(-1)) return Marshal.GetLastWin32Error();
  var r = new R[(t.Length + 1) * 2]; for (int i = 0; i <= t.Length; i++) { char c = i < t.Length ? t[i] : '\r'; for (int b = 0; b < 2; b++) { r[i * 2 + b].tipo = 1; r[i * 2 + b].baixo = 1 - b; r[i * 2 + b].vezes = 1; r[i * 2 + b].c = c; if (c == '\r') { r[i * 2 + b].vk = 13; r[i * 2 + b].scan = 28; } } }
  int k; return WriteConsoleInputW(h, r, r.Length, out k) && k == r.Length ? 0 : 1; } } }
'@
  return [CobbleSpin.Tecla]::Digita($alvo, $texto)
}
# em outro processo, porque trocar de console atrapalharia a janela do launcher
function MandaComando($alvo, $texto) {
  $a = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Casa "{1}" -ParaPid {2} -Comando "{3}"' -f $Eu, $Casa, $alvo, ([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($texto)))
  $x = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList $a -WindowStyle Hidden -PassThru -Wait
  if ($x.ExitCode -ne 0) { throw "O Windows não deixou escrever na janela do servidor (código $($x.ExitCode)). Digite direto nela." }
}
# digita stop, espera o servidor salvar e sair, e fecha a janela preta que fica no "pressione qualquer tecla"
function FechaServidor {
  $x = ProcessoServidor $S.srv.pasta; if (-not $x) { throw 'O servidor não está ligado.' }
  $bat = $null; try { $pai = Get-CimInstance Win32_Process -Filter "ProcessId=$($x.ParentProcessId)"; $avo = Get-CimInstance Win32_Process -Filter "ProcessId=$($pai.ParentProcessId)"; if ($pai.Name -match 'powershell' -and $avo.Name -eq 'cmd.exe') { $bat = [int]$avo.ProcessId } } catch { }
  Diz 'Fechando o servidor e salvando o mundo' 10
  MandaComando ([int]$x.ProcessId) 'stop'
  foreach ($i in 1..180) { Start-Sleep -Seconds 1; if (-not (Get-Process -Id $x.ProcessId -ErrorAction SilentlyContinue)) { break }; $S.pct = 10 + $i / 3 }
  if (Get-Process -Id $x.ProcessId -ErrorAction SilentlyContinue) { throw 'O servidor não fechou em 3 minutos. Veja a janela dele. Não forcei nada.' }
  Start-Sleep -Seconds 1; if ($bat) { try { MandaComando $bat '' } catch { Anota "janela antiga: $($_.Exception.Message)" } }
}
function Comanda($texto) {
  try {
    if ($texto -eq 'stop') { FechaServidor; Diz 'Servidor desligado, com o mundo salvo' 100 }
    else { $x = ProcessoServidor $S.srv.pasta; if (-not $x) { throw 'O servidor não está ligado.' }; MandaComando ([int]$x.ProcessId) $texto; Diz "Enviado ao servidor: $texto" }
  } catch { Diz $_.Exception.Message } finally { $S.olha = $true; $S.fim = $true }
}
function AbreServidor($p) { Start-Process -FilePath (Join-Path $p '2 - Abrir servidor.bat') -WorkingDirectory $p }
# Fecha com stop (o servidor salva o mundo), atualiza se houver versao nova e abre de novo
function ReiniciaServidor {
  try {
    $p = $S.srv.pasta; FechaServidor
    $v = @{}; foreach ($k in @($S.vivo.Keys)) { $v[$k] = $S.vivo[$k] }; $v.servidor = $false; $v.responde = $false; $S.vivo = $v  # a ultima olhada ainda via o servidor antigo
    Trabalha; $S.fim = $false
    if ($S.srv.estado -notin 'pronto', 'maisnova', 'semrede') { return }
    AbreServidor $p; Diz 'Servidor ligando de novo. Espere o selo LIGADO.' 100
  } catch { Anota "reiniciar: $($_ | Out-String)"; Diz $_.Exception.Message 0 } finally { $S.olha = $true; $S.fim = $true }
}

# --- memoria do servidor: o "2 - Abrir servidor" le este arquivo
function LeMemoria($p) { $f = Join-Path $p 'memoria.txt'; if ((Test-Path -LiteralPath $f) -and [IO.File]::ReadAllText($f).Trim() -match '^\d+$') { return [int]$Matches[0] }; return 0 }
function GravaMemoria($p, $gb) { $f = Join-Path $p 'memoria.txt'; if ($gb -gt 0) { [IO.File]::WriteAllText($f, "$gb") } else { Remove-Item -Force -LiteralPath $f -ErrorAction SilentlyContinue } }

# --- pacotes que da para ligar e desligar sem quebrar o jogo
$Pacotes = @(
  @{ id = 'iris'; nome = 'Shader'; texto = 'Desligue se o jogo estiver pesado.'; usa = 'mods/iris-', 'shaderpacks/' }
  @{ id = 'texturas'; nome = 'Texturas Whimscape'; texto = 'Ao ligar, escolha no jogo em Opções, Pacotes de recursos.'; usa = @('resourcepacks/') }
  @{ id = 'jei'; nome = 'Receitas (JEI)'; texto = 'Itens e receitas ao lado do inventário.'; usa = 'mods/jei-', 'mods/mezz_config-' }
)
function ArquivosPacote($k) { return @($S.m.jogo.arquivos | Where-Object { $a = $_; $a.opcional -and @($k.usa | Where-Object { $a.caminho.StartsWith($_) }).Count } | ForEach-Object { $_.caminho }) }
function PacoteLigado($k, $pasta) { foreach ($a in ArquivosPacote $k) { if (-not (Test-Path -LiteralPath (Join-Path $pasta $a))) { return $false } }; return $true }
function LigaPacote($k, $pasta, $liga) {
  $j = JarJojo (Join-Path $pasta 'mods'); if ($j -and (EmUso $j.arquivo)) { throw 'Feche o jogo para mudar os pacotes.' }
  foreach ($a in ArquivosPacote $k) {
    $f = Join-Path $pasta $a; $de = $(if ($liga) { "$f.disabled" } else { $f }); $para = $(if ($liga) { $f } else { "$f.disabled" })
    if (Test-Path -LiteralPath $de) { Move-Item -Force -LiteralPath $de -Destination $para }
    elseif ($liga -and -not (Test-Path -LiteralPath $f)) { $fe = Estado $pasta; $e = LeJson $fe; if ($e) { $e.arquivos.PSObject.Properties.Remove($a); GravaJson $fe $e }; $S.confere = $true }
  }
}
if ($SoNucleo) { return }
if ($ParaPid) { exit (DigitaNo $ParaPid ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Comando)))) }
