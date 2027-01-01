# Teste do launcher em pasta temporaria. Nao abre jogo nem servidor, nao instala nada, nao toca na .minecraft nem no Modrinth.
param([Parameter(Mandatory)][string]$Prog, [Parameter(Mandatory)][string]$Fonte)
$T = Join-Path ([IO.Path]::GetTempPath()) ('cobblespin-teste-' + [guid]::NewGuid().ToString('N').Substring(0, 6)); New-Item -ItemType Directory -Force $T | Out-Null
"PowerShell $($PSVersionTable.PSVersion)  pasta $T"
$env:APPDATA = "$T\roam"; $env:LOCALAPPDATA = "$T\loc"; New-Item -ItemType Directory -Force $env:APPDATA, $env:LOCALAPPDATA | Out-Null
$copia = "$T\prog.ps1"; Copy-Item -LiteralPath $Prog $copia
. $copia -SoNucleo -Casa "$T\loc\CobbleSpin" -Fonte $Fonte
"1. oficial: " + (AchaOficial | ConvertTo-Json -Compress) + "  aberto: $(OficialAberto)  ram: $(TotalRam) auto: $(MemoriaAuto (TotalRam))"
try { $f = "$T\m.msi"; Baixa 'https://launcher.mojang.com/download/MinecraftInstaller.msi' $f '' 0 0 0; $a = Get-AuthenticodeSignature -LiteralPath $f; "2. msi: $((Get-Item $f).Length) bytes, $($a.Status), $($a.SignerCertificate.Subject)" } catch { "2. msi FALHOU: $($_.Exception.Message)" }
# troca do Modrinth com uma instancia de mentira
$m = "$T\inst [velha]"; New-Item -ItemType Directory -Force "$m\mods", "$m\saves\Mundo", "$m\logs" | Out-Null
'x' * 99 | Set-Content -LiteralPath "$m\mods\extra [a].jar"; 'y' | Set-Content -LiteralPath "$m\mods\meu.jar"; 'fov:0.5' | Set-Content -LiteralPath "$m\options.txt"; 'w' | Set-Content -LiteralPath "$m\saves\Mundo\level.dat"; 'l' | Set-Content -LiteralPath "$m\logs\latest.log"
New-Item -ItemType Directory -Force (PastaMinecraft) | Out-Null
try { TrazDoModrinth $m (PastaJogo); "3. trouxe: " + ((Get-ChildItem -Recurse -File (PastaJogo) | ForEach-Object { $_.Name }) -join ', ') + "  links: " + ((Get-ChildItem "$(PastaJogo)\mods" | ForEach-Object { "$($_.Name)=$($_.LinkType)" }) -join ', ') } catch { "3. FALHOU: $($_ | Out-String)" }
# instalacao de verdade (uns 410 MB) na pasta temporaria
function AchaServidor { $null }; function InstalaOficial { $true }; function Start-Process { "abriria: $args" }
Instala; "4. instala: $($S.jogo.estado) $($S.jogo.versao) | $($S.texto) | mods: $(@(Get-ChildItem "$(PastaJogo)\mods").Count)"
Trabalha; "5. confere: $($S.jogo.estado) | $($S.texto)"
'{"profiles":{"abc":{"name":"Meu Jogão","type":"latest-release","lastUsed":"2026-01-01T00:00:00.000Z"}},"settings":{"lista":[1]},"version":3}' | ForEach-Object { [IO.File]::WriteAllText("$(PastaMinecraft)\launcher_profiles.json", $_, (New-Object Text.UTF8Encoding $false)) }
function OficialAberto { $false }
try { PoePerfil @{ abre = ''; perfis = 'launcher_profiles.json' } 'fabric-loader-0.20.1-1.21.1'; '6. perfis:'; [IO.File]::ReadAllText("$(PastaMinecraft)\launcher_profiles.json") -replace 'base64,[^"]+', 'base64..' } catch { "6. FALHOU: $($_ | Out-String)" }
'7. registro:'; Get-Content -Encoding UTF8 "$T\loc\CobbleSpin\registro.txt" | Select-String 'ERRO|falhou|ruim'
"PASTA=$T"
