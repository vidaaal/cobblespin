# Chave secreta das versoes do CobbleSpin. Roda so no PC do Rafael. Nada aqui manda a chave para fora nem a mostra na tela.
# -Cria    cria a chave (nunca troca uma que ja existe) e mostra so a parte publica
# -Assina  <endereco do manifesto.json do ramo vX> -Sha256 <hash que o publica.sh mostrou>: mostra a assinatura
# -Copia   pede uma senha e grava a copia de seguranca; -Volta recupera a chave a partir dela
param([switch]$Cria, [string]$Assina = '', [string]$Sha256 = '', [switch]$Copia, [switch]$Volta, [string]$Pasta = (Join-Path $env:LOCALAPPDATA 'CobbleSpin-chave'))
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Security
$f = Join-Path $Pasta 'chave.dat'; $u = [Text.Encoding]::UTF8
function Nova([string]$xml) { $r = New-Object Security.Cryptography.RSACryptoServiceProvider 3072; $r.PersistKeyInCsp = $false; if ($xml) { $r.FromXmlString($xml) }; return $r }
function Guarda([string]$xml) { New-Item -ItemType Directory -Force -Path $Pasta | Out-Null; [IO.File]::WriteAllBytes($f, [Security.Cryptography.ProtectedData]::Protect($u.GetBytes($xml), $null, 'CurrentUser')) }
function Le { if (-not (Test-Path -LiteralPath $f)) { throw 'A chave nao esta neste PC.' }; return $u.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($f), $null, 'CurrentUser')) }
function Publica { return (Nova (Le)).ToXmlString($false) }
function Senha($t) { $s = Read-Host $t -AsSecureString; return (New-Object Net.NetworkCredential '', $s).Password }
function Deriva([string]$senha, [byte[]]$sal) { $d = New-Object Security.Cryptography.Rfc2898DeriveBytes $senha, $sal, 600000, ([Security.Cryptography.HashAlgorithmName]::SHA256); return , $d.GetBytes(64) }
function Tranca([string]$xml, [string]$senha) {
  $sal = New-Object byte[] 16; $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider; $rng.GetBytes($sal); $k = Deriva $senha $sal
  $a = [Security.Cryptography.Aes]::Create(); $a.Key = [byte[]]$k[0..31]; $b = $u.GetBytes($xml); $c = $a.CreateEncryptor().TransformFinalBlock($b, 0, $b.Length)
  $h = New-Object Security.Cryptography.HMACSHA256 (, [byte[]]$k[32..63]); $mac = $h.ComputeHash([byte[]]($sal + $a.IV + $c))
  return @{ formato = 1; sal = [Convert]::ToBase64String($sal); iv = [Convert]::ToBase64String($a.IV); dados = [Convert]::ToBase64String($c); confere = [Convert]::ToBase64String($mac) } | ConvertTo-Json
}
function Destranca([string]$json, [string]$senha) {
  $j = $json | ConvertFrom-Json; $sal = [Convert]::FromBase64String($j.sal); $iv = [Convert]::FromBase64String($j.iv); $c = [Convert]::FromBase64String($j.dados); $k = Deriva $senha $sal
  $h = New-Object Security.Cryptography.HMACSHA256 (, [byte[]]$k[32..63])
  if ([Convert]::ToBase64String($h.ComputeHash([byte[]]($sal + $iv + $c))) -ne $j.confere) { throw 'Senha errada ou arquivo estragado.' }
  $a = [Security.Cryptography.Aes]::Create(); $a.Key = [byte[]]$k[0..31]; $a.IV = $iv; return $u.GetString($a.CreateDecryptor().TransformFinalBlock($c, 0, $c.Length))
}
if ($Cria) { if (Test-Path -LiteralPath $f) { 'Ja existe uma chave; nao troquei.' } else { Guarda ((Nova '').ToXmlString($true)) }; Publica }
elseif ($Assina) {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $b = (New-Object Net.WebClient).DownloadData($Assina); $h = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)) -replace '-', '').ToLower()
  if (-not $Sha256 -or $h -ne $Sha256.ToLower()) { throw "O arquivo nao e o esperado: $h" }
  $m = $u.GetString($b) | ConvertFrom-Json; if ($m.formato -ne 1 -or -not $m.programa.sha512) { throw 'Isso nao e uma lista de versoes.' }
  "versao $($m.versao)"; [Convert]::ToBase64String((Nova (Le)).SignData($b, 'SHA256'))
}
elseif ($Copia) {
  $xml = Le; Write-Host 'Escolha uma senha para a copia da chave. Ela nao aparece enquanto voce digita. Sem ela, a copia nao serve.'
  do { $s1 = Senha 'Senha (8 letras ou mais)'; $s2 = Senha 'Repita a senha'; $ok = $s1.Length -ge 8 -and $s1 -ceq $s2; if (-not $ok) { Write-Host 'As duas tem que ser iguais e ter 8 letras ou mais.' } } until ($ok)
  Add-Type -AssemblyName System.Windows.Forms; $d = New-Object Windows.Forms.SaveFileDialog; $d.Title = 'Onde guardar a copia (pendrive, Google Drive...)'; $d.FileName = 'copia-da-chave-cobblespin.json'; $d.Filter = 'Copia da chave|*.json'
  if ($d.ShowDialog() -ne 'OK') { 'Nada foi gravado.'; return }
  $t = Tranca $xml $s1; if ((Destranca $t $s1) -cne $xml) { throw 'A copia nao conferiu.' }
  [IO.File]::WriteAllText($d.FileName, $t); [IO.File]::WriteAllText((Join-Path $Pasta 'copia-feita.txt'), (Get-Date -Format s)); Write-Host "Copia gravada e conferida: $($d.FileName)"
}
elseif ($Volta) {
  if (Test-Path -LiteralPath $f) { throw 'Este PC ja tem a chave; nao troquei.' }
  Add-Type -AssemblyName System.Windows.Forms; $d = New-Object Windows.Forms.OpenFileDialog; $d.Title = 'Escolha a copia da chave'; if ($d.ShowDialog() -ne 'OK') { return }
  Guarda (Destranca ([IO.File]::ReadAllText($d.FileName)) (Senha 'Senha da copia')); Write-Host 'Chave de volta neste PC.'
}
