# Launcher do CobbleSpin: confere a versao publicada, baixa so o que mudou e abre o jogo ou o servidor.
param([switch]$SoNucleo, [string]$Casa = '', [string]$Retrato = '', [string]$Aba = 'Inicio', [string]$Fonte = '', [int]$ParaPid = 0, [string]$Comando = '')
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
function PastaMinecraft { return (Join-Path $env:APPDATA '.minecraft') }
# dentro da .minecraft porque o launcher da loja grava la de verdade, e separada dos outros jogos da pessoa
function PastaJogo { return (Join-Path (PastaMinecraft) 'cobblespin') }
function AchaOficial {
  foreach ($r in ${env:ProgramFiles(x86)}, $env:ProgramFiles) { if ($r) { $x = Join-Path $r 'Minecraft Launcher\MinecraftLauncher.exe'; if (Test-Path -LiteralPath $x) { return @{ abre = $x; perfis = 'launcher_profiles.json' } } } }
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
  Diz 'Baixando o launcher do Minecraft' 0
  New-Item -ItemType Directory -Force -Path $Baixando | Out-Null
  $f = Join-Path $Baixando 'MinecraftInstaller.msi'
  try {
    Baixa 'https://launcher.mojang.com/download/MinecraftInstaller.msi' $f '' 0 0 0
    $a = Get-AuthenticodeSignature -LiteralPath $f
    if ($a.Status -ne 'Valid' -or $a.SignerCertificate.Subject -notmatch 'O="?(Mojang|Microsoft)') { throw "assinatura: $($a.Status) $($a.SignerCertificate.Subject)" }
    Diz 'Instalando o launcher do Minecraft. Aceite a permissão do Windows.' 50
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
      throw 'Feche o launcher do Minecraft e clique em JOGAR de novo, para ele ver o CobbleSpin.'
    }
    $agora = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    if (-not $p) { $p = [pscustomobject]@{ name = 'CobbleSpin'; type = 'custom'; created = $agora; icon = $(if (Test-Path -LiteralPath (Join-Path $Casa 'icone.png')) { 'data:image/png;base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $Casa 'icone.png'))) } else { 'Grass' }) } }
    foreach ($k in @{ gameDir = $pasta; lastVersionId = $versaoId; javaArgs = $java; lastUsed = $agora }.GetEnumerator()) { $p | Add-Member -Force -NotePropertyName $k.Key -NotePropertyValue $k.Value }
    $o.profiles | Add-Member -Force -NotePropertyName cobblespin -NotePropertyValue $p
    if ($tem -and -not (Test-Path -LiteralPath "$f.antes-do-cobblespin")) { Copy-Item -LiteralPath $f -Destination "$f.antes-do-cobblespin" }
    [IO.File]::WriteAllText("$f.novo", ($o | ConvertTo-Json -Depth 30), (New-Object Text.UTF8Encoding $false)); Move-Item -Force -LiteralPath "$f.novo" -Destination $f
  }
}
function AbreJogo {
  try {
    $of = AchaOficial; if (-not $of) { throw 'Não achei o launcher do Minecraft. Clique em Conferir.' }
    $e = LeJson (Join-Path (PastaJogo) 'cobblespin.json'); if (-not $e -or -not $e.perfil) { throw 'A instalação ficou pela metade. Clique em Conferir.' }
    PoePerfil $of $e.perfil
    Start-Process $of.abre
    Diz 'No launcher do Minecraft, com o CobbleSpin escolhido, clique em JOGAR' 100
  } catch { Anota "jogar: $($_ | Out-String)"; Diz $_.Exception.Message 0 } finally { $S.fim = $true }
}

# quem jogava pelo Modrinth leva tudo: opcoes, mundos, mapas, mods extras. A pasta antiga nao e mexida.
# jar e zip viram atalho de disco (hard link): nao ocupam espaco de novo, e trocar um nao muda o outro
function TrazDoModrinth($de, $para) {
  $j = JarJojo (Join-Path $de 'mods'); if ($j -and (EmUso $j.arquivo)) { throw 'Feche o jogo aberto pelo Modrinth para eu levar as suas configurações.' }
  Diz 'Trazendo as suas configurações do Modrinth' 0
  $fora = 'logs', 'crash-reports', '.mixin.out', 'debug'; $de = (Get-Item -LiteralPath $de).FullName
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
    $i++; $S.pct = 100 * $i / $arqs.Count; $d = Join-Path $tmp $a.FullName.Substring($de.Length + 1); $feito = $false
    if ($a.Name -match '\.(jar|zip)(\.disabled)?$') { try { New-Item -ItemType HardLink -Path $d -Target $(if ($PSVersionTable.PSVersion.Major -lt 6) { [Management.Automation.WildcardPattern]::Escape($a.FullName) } else { $a.FullName }) -ErrorAction Stop | Out-Null; $feito = $true } catch { } }
    if (-not $feito) { Copy-Item -Force -LiteralPath $a.FullName -Destination $d }
  }
  Move-Item -LiteralPath $tmp -Destination $para
  Anota "trazido do Modrinth: $de ($($arqs.Count) arquivos)"
}
function TemEspaco($p, $tam) {
  $livre = $null; try { $livre = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($p))).AvailableFreeSpace } catch { return }
  $quer = $tam + 1GB; if ($livre -lt $quer) { throw ('Falta espaço no disco: precisa de {0:0.0} GB livres e tem {1:0.0} GB.' -f ($quer / 1GB), ($livre / 1GB)) }
}
function JogoInstalado { $p = PastaJogo; return [bool]((Test-Path -LiteralPath (Join-Path $p 'cobblespin.json')) -and (JarJojo (Join-Path $p 'mods'))) }

# --- jogo: deixa a instancia igual a versao publicada, sem tocar em mundo, opcoes ou mod que a pessoa colocou
function AtualizaJogo($pasta, $m) {
  $nova = [version]$m.versao; $jar = JarJojo (Join-Path $pasta 'mods')
  if ($jar -and $jar.versao -gt $nova) { return @{ estado = 'maisnova'; versao = "$($jar.versao)" } }
  $fe = Join-Path $pasta 'cobblespin.json'; $est = LeJson $fe
  New-Item -ItemType Directory -Force -Path (Join-Path $pasta 'mods') | Out-Null
  PoeVersao $m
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
function AchaServidor($c) {
  # a pasta escolhida uma vez fica valendo; a janela mostra qual e, e deixa trocar
  if (PastaServidor $c.servidor) { return $c.servidor }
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
      $S.publicada = $m.versao; $S.m = $m
      if ($Eu -and (Hash512 $Eu) -ne $m.programa.sha512) {
        $n = Join-Path $Casa 'novo.ps1'; Baixa $m.programa.url $n $m.programa.sha512 0 0 0
        Move-Item -Force -LiteralPath $n -Destination $Eu; Anota 'atualizador trocado'; $S.reinicia = $true; return
      }
    }
    # jogo
    try {
      $p = PastaJogo
      if (-not (JogoInstalado)) { $S.jogo = @{ estado = 'instalar'; modrinth = [bool]((-not (Test-Path -LiteralPath $p)) -and (AchaInstancia (AchaModrinth))) } }
      else {
        $r = $(if ($m) { AtualizaJogo $p $m } else { @{ estado = 'semrede'; versao = "$((JarJojo (Join-Path $p 'mods')).versao)" } })
        $r.pasta = $p; if ($r.estado -ne 'aberto' -and -not (AchaOficial)) { $r.estado = 'semlauncher' }; $S.jogo = $r
      }
    } catch { Anota "ERRO jogo: $($_ | Out-String)"; $S.jogo = @{ estado = 'erro'; msg = $_.Exception.Message; pasta = $(if (JogoInstalado) { PastaJogo }) } }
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
    if (-not $m) { Diz 'Sem conexão. Dá para jogar com a versão que você tem.' 0 }
    elseif ($S.jogo.estado -eq 'erro' -or $S.srv.estado -eq 'erro') { Diz 'Algo falhou. Clique em Conferir de novo.' 0 }
    elseif ($S.jogo.mudou -or $S.srv.mudou) { Diz "Atualizado para a $($m.versao)" 100 }
    elseif ($S.jogo.estado -eq 'pronto' -and $S.srv.estado -in 'pronto', 'nenhum') { Diz 'Tudo na versão mais nova' 100 }
    else { Diz 'Falta um passo seu' 100 }
  } catch { Anota "ERRO: $($_ | Out-String)"; Diz "Algo falhou: $($_.Exception.Message)" 0 } finally { $S.fim = $true }
}

# Primeira instalacao: traz o que a pessoa tinha no Modrinth, baixa o resto e deixa o launcher oficial pronto
function Instala {
  try {
    Diz 'Preparando a instalação' 0
    $m = BuscaManifesto; $S.m = $m; $S.publicada = $m.versao; $p = PastaJogo
    if (-not (Test-Path -LiteralPath $p)) { $i = AchaInstancia (AchaModrinth); if ($i) { TrazDoModrinth $i.pasta $p } }
    $r = AtualizaJogo $p $m; $r.pasta = $p
    if ($r.estado -eq 'aberto') { $S.jogo = $r; Diz 'Feche o jogo e clique em Conferir.' 0; return }
    if (-not (AchaOficial) -and -not (InstalaOficial)) {
      $r.estado = 'semlauncher'; $S.jogo = $r; Diz 'Falta o launcher do Minecraft. Abri a página dele: instale e clique em Conferir.' 100; return
    }
    Remove-Item -Recurse -Force -LiteralPath $Baixando -ErrorAction SilentlyContinue
    $S.jogo = $r; Diz 'Tudo instalado. Clique em JOGAR.' 100
  } catch { Anota "ERRO instalar: $($_ | Out-String)"; Diz "$($_.Exception.Message)" 0 } finally { $S.fim = $true }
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
  foreach ($n in 'launcher_accounts_microsoft_store.json', 'launcher_accounts.json') {
    $a = LeJson (Join-Path (PastaMinecraft) $n); if (-not $a -or -not $a.activeAccountLocalId -or -not $a.accounts) { continue }
    $x = $a.accounts.PSObject.Properties[[string]$a.activeAccountLocalId]
    if ($x -and $x.Value.minecraftProfile.name) { return , @([string]$x.Value.minecraftProfile.id, [string]$x.Value.minecraftProfile.name) }
  }
}
function LeConta {
  try {
    $l = @(); $c = ContaOficial
    if ($c) { $l = @(, $c) } else { $mr = AchaModrinth; if ($mr) { $l = ConsultaSqlite $mr.db 'select uuid, username from minecraft_users where active = 1 limit 1' } }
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
  } elseif ($c.endereco) { $onde = Endereco $c.endereco }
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
    if ($S.fim -and -not $S.conta -and ($k -lt 3 -or $S.vivo.jogo)) { $k++; LeConta }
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
  @{ id = 'iris'; nome = 'Shader'; texto = 'Iris e Complementary Reimagined. Desligue se o jogo estiver pesado.'; usa = 'mods/iris-', 'shaderpacks/' }
  @{ id = 'texturas'; nome = 'Texturas Whimscape'; texto = 'O visual dos blocos, das folhas e dos pokémon. Ao ligar de novo, escolha em Opções, Pacotes de recursos, dentro do jogo.'; usa = @('resourcepacks/') }
  @{ id = 'jei'; nome = 'Receitas (JEI)'; texto = 'A lista de itens e receitas ao lado do inventário.'; usa = 'mods/jei-', 'mods/mezz_config-' }
)
function ArquivosPacote($k) { return @($S.m.jogo.arquivos | Where-Object { $a = $_; $a.opcional -and @($k.usa | Where-Object { $a.caminho.StartsWith($_) }).Count } | ForEach-Object { $_.caminho }) }
function PacoteLigado($k, $pasta) { foreach ($a in ArquivosPacote $k) { if (-not (Test-Path -LiteralPath (Join-Path $pasta $a))) { return $false } }; return $true }
function LigaPacote($k, $pasta, $liga) {
  $j = JarJojo (Join-Path $pasta 'mods'); if ($j -and (EmUso $j.arquivo)) { throw 'Feche o jogo para mudar os pacotes.' }
  foreach ($a in ArquivosPacote $k) {
    $f = Join-Path $pasta $a; $de = $(if ($liga) { "$f.disabled" } else { $f }); $para = $(if ($liga) { $f } else { "$f.disabled" })
    if (Test-Path -LiteralPath $de) { Move-Item -Force -LiteralPath $de -Destination $para }
    elseif ($liga -and -not (Test-Path -LiteralPath $f)) { $fe = Join-Path $pasta 'cobblespin.json'; $e = LeJson $fe; if ($e) { $e.arquivos.PSObject.Properties.Remove($a); GravaJson $fe $e }; $S.confere = $true }
  }
}
if ($SoNucleo) { return }
if ($ParaPid) { exit (DigitaNo $ParaPid ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Comando)))) }
