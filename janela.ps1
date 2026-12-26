# ---------------------------------------------------------------- janela
$trava = New-Object Threading.Mutex $false, 'CobbleSpinAtualizador'
$minha = $false; try { $minha = $trava.WaitOne(4000) } catch [Threading.AbandonedMutexException] { $minha = $true }
if (-not $minha) { exit }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
function DeBase64($t) { return , [Convert]::FromBase64String(($t -replace '\s', '')) }
function ImagemDe($bytes) { $b = New-Object Windows.Media.Imaging.BitmapImage; $b.BeginInit(); $b.CacheOption = 'OnLoad'; $b.StreamSource = New-Object IO.MemoryStream (, $bytes); $b.EndInit(); $b.Freeze(); return $b }
function Pincel($c) { return [Windows.Media.BrushConverter]::new().ConvertFromString($c) }
$FUNDO = '@@FUNDO@@'
$LETRAS = '@@LETRAS@@'
$BOLA = '@@BOLA@@'
$ICONE = '@@ICONE@@'
$LETRA = '@@LETRA@@'
[xml]$x = @'
@@XAML@@
'@
# agrupa na barra de tarefas como CobbleSpin, e nao como PowerShell
try { Add-Type -Namespace CobbleSpin -Name Barra -MemberDefinition '[DllImport("shell32.dll", CharSet=CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'; [void][CobbleSpin.Barra]::SetCurrentProcessExplicitAppUserModelID('CobbleSpin.Launcher') } catch { Anota "barra: $($_.Exception.Message)" }
$w = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $x))
$ui = @{}; foreach ($n in $x.SelectNodes('//@*[local-name()="Name" and namespace-uri()="http://schemas.microsoft.com/winfx/2006/xaml"]')) { $e = $w.FindName($n.Value); if ($e) { $ui[$n.Value] = $e } }
$ui.FundoA.Source = ImagemDe (DeBase64 $FUNDO); $ui.Letras.Source = ImagemDe (DeBase64 $LETRAS); $ui.Bola.Source = ImagemDe (DeBase64 $BOLA); $w.Icon = ImagemDe (DeBase64 $ICONE)
try { $lf = Join-Path $Casa 'ChakraPetch-SemiBold.ttf'; if (-not (Test-Path -LiteralPath $lf)) { [IO.File]::WriteAllBytes($lf, (DeBase64 $LETRA)) }
  $w.Resources['Titulo'] = [Windows.Media.FontFamily]::new([Uri]($Casa.TrimEnd('\') + '\'), './#Chakra Petch SemiBold') } catch { Anota "letra: $($_.Exception.Message)" }
$ui.Minimiza.Add_Click({ $w.WindowState = 'Minimized' }); $ui.Fecha.Add_Click({ $w.Close() })
$ui.Maximiza.Add_Click({ $w.WindowState = $(if ($w.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) })
$w.Add_StateChanged({ $m = $w.WindowState -eq 'Maximized'; $ui.Tudo.Margin = $(if ($m) { '7' } else { '0' }); $ui.Maximiza.Content = [string][char]$(if ($m) { 0xE923 } else { 0xE922 }); $ui.Maximiza.ToolTip = $(if ($m) { 'Restaurar' } else { 'Maximizar' }) })
$cfg = LeConfig; $anima = [Windows.SystemParameters]::ClientAreaAnimation

# --- a bola verde da logo gira enquanto trabalha
$giro = $ui.Bola.RenderTransform; $script:girando = $false
function Gira($liga) {
  if ($liga -eq $script:girando -or -not $anima) { return }
  $script:girando = $liga; $p = [Windows.Media.RotateTransform]::AngleProperty; $de = $giro.Angle % 360
  $an = New-Object Windows.Media.Animation.DoubleAnimation; $an.From = $de
  if ($liga) { $an.To = $de + 360; $an.Duration = [Windows.Duration][TimeSpan]::FromSeconds(1.6); $an.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever }
  else { $an.To = 360; $an.Duration = [Windows.Duration][TimeSpan]::FromSeconds(1.2); $an.EasingFunction = New-Object Windows.Media.Animation.CubicEase }
  $giro.BeginAnimation($p, $an)
}

# --- fotos do servidor no fundo
$script:foto = -1; $script:naB = $false
function CaminhoFoto($f) { return (Join-Path $Casa ('fotos\' + $f.sha512.Substring(0, 24) + '.jpg')) }
function TrocaFoto {
  $l = @($S.visual.fotos | Where-Object { Test-Path -LiteralPath (CaminhoFoto $_) }); if (-not $l.Count) { return }
  $script:foto = ($script:foto + 1) % $l.Count; $f = $l[$script:foto]
  try { $img = ImagemDe ([IO.File]::ReadAllBytes((CaminhoFoto $f))) } catch { Anota "foto ruim: $($_.Exception.Message)"; return }
  $t = [Windows.Duration][TimeSpan]::FromSeconds($(if ($anima) { 1.4 } else { 0 }))
  if ($script:naB) { $ui.FundoA.Source = $img; $para = 0.0 } else { $ui.FundoB.Source = $img; $para = 1.0 }
  $script:naB = -not $script:naB
  $ui.FundoB.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation $para, $t)); $ui.Lugar.Text = $f.lugar
}
$relFoto = New-Object Windows.Threading.DispatcherTimer; $relFoto.Interval = [TimeSpan]::FromSeconds(9)
$relFoto.Add_Tick({ if ($w.WindowState -ne 'Minimized' -and $ui.AbaInicio.IsChecked) { TrocaFoto } })

# --- noticias
function Quando($d) { try { $n = ((Get-Date).Date - [datetime]::ParseExact($d, 'yyyy-MM-dd', $null)).Days } catch { return '' }; if ($n -le 0) { 'Hoje' } elseif ($n -eq 1) { 'Ontem' } elseif ($n -lt 30) { "$n dias atrás" } else { $d.Substring(8, 2) + '/' + $d.Substring(5, 2) + '/' + $d.Substring(0, 4) } }
$CorTipo = @{ NOVIDADE = '#F5C451', '#3D3218'; EVENTO = '#D3A6FF', '#38244F'; CONSERTO = '#8CC8FF', '#19344D'; AVISO = '#FFB38A', '#4A2A1A' }
function PintaNoticias {
  $ui.ListaNot.Children.Clear()
  foreach ($n in @($S.visual.noticias | Select-Object -First 3)) {
    $c = $CorTipo[[string]$n.tipo]; if (-not $c) { $c = $CorTipo.NOVIDADE }
    $b = New-Object Windows.Controls.Border; $b.Background = Pincel '#B3262A36'; $b.CornerRadius = 7; $b.Padding = '10'; $b.Margin = '0,0,0,10'; $b.BorderBrush = Pincel '#40FFFFFF'; $b.BorderThickness = 1
    $d = New-Object Windows.Controls.DockPanel
    if ($n.imagem -and (Test-Path -LiteralPath (CaminhoFoto $n.imagem))) {
      $q = New-Object Windows.Controls.Border; $q.Width = 56; $q.Height = 56; $q.CornerRadius = 5; $q.VerticalAlignment = 'Top'; $q.Margin = '0,2,12,0'
      $ib = New-Object Windows.Media.ImageBrush (ImagemDe ([IO.File]::ReadAllBytes((CaminhoFoto $n.imagem)))); $ib.Stretch = 'UniformToFill'; $q.Background = $ib; [void]$d.Children.Add($q)
    }
    $p = New-Object Windows.Controls.StackPanel
    $e = New-Object Windows.Controls.Border; $e.Background = Pincel $c[1]; $e.CornerRadius = 4; $e.Padding = '7,1,7,2'; $e.HorizontalAlignment = 'Left'
    $et = New-Object Windows.Controls.TextBlock; $et.Text = $n.tipo; $et.FontSize = 11.5; $et.FontWeight = 'SemiBold'; $et.Foreground = Pincel $c[0]; $e.Child = $et
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $n.texto; $t.TextWrapping = 'Wrap'; $t.FontSize = 13.5; $t.LineHeight = 18; $t.Margin = '0,4,0,2'
    $h = New-Object Windows.Controls.TextBlock; $h.Text = Quando $n.data; $h.FontSize = 12; $h.Foreground = Pincel '#B4BAC8'
    foreach ($i in $e, $t, $h) { [void]$p.Children.Add($i) }
    [void]$d.Children.Add($p); $b.Child = $d; [void]$ui.ListaNot.Children.Add($b)
  }
  if ($ui.ListaNot.Children.Count) { $ui.Noticias.Visibility = 'Visible' }
}

# --- quem esta jogando
function PintaConta {
  $ui.Nome.Text = $S.conta.nome; $ui.Conta.Visibility = 'Visible'
  if (-not $S.conta.pele) { $ui.Cara.Visibility = 'Collapsed'; return }
  try { $k = ImagemDe ([IO.File]::ReadAllBytes($S.conta.pele)); $e = [int]($k.PixelWidth / 64)
    $ui.CaraA.Source = New-Object Windows.Media.Imaging.CroppedBitmap $k, (New-Object Windows.Int32Rect (8 * $e), (8 * $e), (8 * $e), (8 * $e))
    $ui.CaraB.Source = New-Object Windows.Media.Imaging.CroppedBitmap $k, (New-Object Windows.Int32Rect (40 * $e), (8 * $e), (8 * $e), (8 * $e)); $ui.Cara.Visibility = 'Visible' } catch { Anota "pele: $($_.Exception.Message)"; $ui.Cara.Visibility = 'Collapsed' }
}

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

# --- trabalho fora da janela, para ela nunca travar
function NovoRunspace($codigo, $arg = '') {
  $r = [runspacefactory]::CreateRunspace(); $r.ApartmentState = 'STA'; $r.Open(); $r.SessionStateProxy.SetVariable('S', $S)
  $p = [powershell]::Create(); $p.Runspace = $r
  [void]$p.AddScript("param(`$f, `$casa, `$fonte, `$arg) . `$f -SoNucleo -Casa `$casa -Fonte `$fonte; $codigo").AddArgument($Eu).AddArgument($Casa).AddArgument($Fonte).AddArgument($arg)
  [void]$p.BeginInvoke(); return $p
}
function Comeca($tarefa, $arg = '') {
  if (-not $S.fim -and $script:ps) { return }
  if ($script:ps) { try { $script:ps.Runspace.Dispose(); $script:ps.Dispose() } catch { } }
  $S.fim = $false; $script:pintado = ''; $script:ps = NovoRunspace $tarefa $arg; Pinta
}

# --- textos e botoes
function Letreiro($b, $t) { $b.Content = $t; $b.FontSize = $(if ($t -eq 'JOGAR') { 30 } else { 21 }) }
function Ponto($e, $cor) { $e.Fill = Pincel $cor }
function Pinta {
  $j = $S.jogo; $v = $j.versao; $fim = $S.fim; $vi = $S.vivo; $pub = $S.publicada
  $b = 'JOGAR'; $cor = '#6B7284'
  switch ($j.estado) {
    'conferindo' { $t = 'Conferindo.'; $ok = $false }
    'pronto' { $t = "Versão $v, pronta para jogar."; $ok = $true; $cor = '#4CC38A' }
    'maisnova' { $t = "Versão $v, mais nova que a publicada. Não mexi nela."; $ok = $true; $cor = '#4CC38A' }
    'semrede' { $t = "Versão $v. Não consegui ver se saiu outra."; $ok = $true }
    'aberto' { $t = "O jogo está aberto na $v. Feche o jogo e clique em Conferir de novo para receber a $pub."; $b = 'Jogo aberto'; $ok = $false; $cor = '#F5C451' }
    'semmodrinth' { $t = 'Falta o Modrinth App neste PC. Instale, entre com a sua conta do Minecraft e volte aqui.'; $b = 'Baixar o Modrinth'; $ok = $true }
    'reimportar' { $t = 'O CobbleSpin precisa ser instalado no Modrinth. É só desta vez.'; $b = 'Instalar o jogo'; $ok = [bool]$pub }
    default { $t = "Não deu para atualizar. $($j.msg)"; $ok = [bool]$j.id; $cor = '#FF8A80' }
  }
  if ($vi.jogo -and $j.estado -in 'pronto', 'maisnova', 'semrede') { $t = "Versão $v, aberto."; $b = 'Jogo aberto'; $ok = $false; $cor = '#4CC38A' }
  $ui.TxtJogo.Text = $t; Letreiro $ui.Jogar $b; $ui.Jogar.IsEnabled = $ok -and $fim; Ponto $ui.PtoJogo $cor
  if ($S.conta) { $ui.ContaT.Text = $(if ($vi.jogo) { 'jogando' } else { 'fora do jogo' }); Ponto $ui.ContaP $(if ($vi.jogo) { '#4CC38A' } else { '#8A91A3' }) }

  $s2 = $S.srv; $v = $s2.versao; $b = 'Ligar servidor'; $cor = '#6B7284'; $lig = [bool]$vi.servidor
  switch ($s2.estado) {
    'conferindo' { $t = 'Conferindo.'; $ok = $false }
    'pronto' { $t = "Versão $v, desligado."; $ok = $true }
    'maisnova' { $t = "Versão $v, mais nova que a publicada. Não mexi nela."; $ok = $true }
    'semrede' { $t = "Versão $v. Não consegui ver se saiu outra."; $ok = $true }
    'aberto' { $t = "Ligado na $v. Reinicie para receber a $pub."; $ok = $true; $cor = '#F5C451'; $b = 'Reiniciar e atualizar' }
    'nenhum' { $t = $(if ($vi.responde) { 'Ligado.' } elseif ((LeConfig).endereco) { 'Não respondeu. Pode estar desligado.' } else { 'Nenhum servidor neste PC. Se você só joga, não precisa.' }); if ($vi.responde) { $cor = '#4CC38A' }; $b = 'Escolher a pasta'; $ok = $true }
    'semeula' { $t = 'Falta aceitar os termos do Minecraft. O instalador vai perguntar.'; $b = 'Abrir o instalador'; $ok = $true }
    default { $t = "Não deu para atualizar. $($s2.msg)"; $ok = $false; $cor = '#FF8A80' }
  }
  if ($lig -and $s2.estado -in 'pronto', 'maisnova', 'semrede') { $t = $(if ($vi.responde) { "Versão $v, ligado." } else { "Versão $v, ligando. Espere `"Tudo pronto! Pode entrar.`" na janela dele." }); $b = $(if ($vi.responde) { 'Servidor ligado' } else { 'Ligando' }); $ok = $false; $cor = $(if ($vi.responde) { '#4CC38A' } else { '#F5C451' }) }
  if ($s2.estado -eq 'aberto' -and -not $lig -and $vi.hora) { $t = "Fechado na $v. Clique em Conferir de novo para receber a $pub."; $b = 'Ligar servidor'; $ok = $false }
  $ui.TxtSrv.Text = $t; $ui.TxtSrv.ToolTip = $s2.pasta; $ui.TxtLigar.Text = $b; $ui.Ligar.IsEnabled = $ok -and $fim; Ponto $ui.PtoSrv $cor
  $ui.PtoLigar.Visibility = $(if ($b -eq 'Servidor ligado') { 'Visible' } else { 'Collapsed' })
  $script:botaoSrv = $b
  foreach ($k in 'Trocar', 'Ram') { $ui[$k].Visibility = $(if ($s2.pasta) { 'Visible' } else { 'Collapsed' }) }
  $ui.Trocar.ToolTip = "Agora: $($s2.pasta)"; $ui.PastaJogo.Visibility = $(if ($j.pasta) { 'Visible' } else { 'Collapsed' })
  $ui.Reinicia.Visibility = $(if ($lig) { 'Visible' } else { 'Collapsed' }); $ui.Reinicia.IsEnabled = $fim; $ui.DeNovo.IsEnabled = $fim; $ui.Trocar.IsEnabled = $fim
  $ui.Dados.Visibility = $(if ($vi.responde -or ($lig -and $vi.ram)) { 'Visible' } else { 'Collapsed' })
  $ui.CxRam.Visibility = $(if ($vi.ram) { 'Visible' } else { 'Collapsed' }); if ($vi.ram) { $ui.DRam.Text = 'RAM: {0:0.0} GB' -f $vi.ram; if ($vi.teto) { $ui.CxRam.ToolTip = "O Java usa um pouco além do limite de $($vi.teto) GB do servidor" } }
  if ($vi.responde) { $ui.DJog.Text = "Jogadores: $($vi.agora)/$($vi.max)"; $ui.DPing.Text = "Ping: $($vi.ping) ms" } else { $ui.DJog.Text = 'Jogadores: ...'; $ui.DPing.Text = 'Ping: ...' }

  if ($ui.AbaConsole.IsChecked) {
    $ui.ConsoleT.Text = $(if (-not $s2.pasta) { 'Nenhum servidor neste PC' } elseif ($lig) { 'Ligado' } else { 'Desligado. Aqui está o registro da última vez.' }); $ui.EnviaCmd.IsEnabled = $lig -and $fim; $ui.Cmd.IsEnabled = $lig
    if ($vi.log -ne $script:logVisto) { $script:logVisto = $vi.log; $fundo = ($ui.Log.VerticalOffset + $ui.Log.ViewportHeight) -ge ($ui.Log.ExtentHeight - 40); $ui.Log.Text = $vi.log; if ($fundo) { $ui.Log.ScrollToEnd() } }
  }
}

# --- abas
function PintaMods {
  $ui.ListaPac.Children.Clear(); $ui.ListaMods.Text = ''; $g = $S.jogo.pasta
  $ui.PastaMods.Visibility = $(if ($g) { 'Visible' } else { 'Collapsed' })
  $ui.TitMods.Visibility = $(if ($g -and $S.m) { 'Visible' } else { 'Collapsed' })
  if (-not $g -or -not $S.m) { $ui.ModsAviso.Text = 'Os pacotes aparecem aqui depois que o jogo estiver instalado e o launcher conseguir ver a versão publicada.'; return }
  $ui.ModsAviso.Text = $(if ($S.vivo.jogo) { 'Feche o jogo para mudar os pacotes.' } else { 'Desligar um pacote não apaga nada, e as atualizações respeitam a sua escolha.' })
  foreach ($k in $Pacotes) {
    $c = New-Object Windows.Controls.CheckBox; $c.Style = $w.FindResource('Chave'); $c.Margin = '0,8,0,4'; $c.Tag = $k; $c.IsChecked = PacoteLigado $k $g; $c.IsEnabled = -not $S.vivo.jogo -and $S.fim
    $p = New-Object Windows.Controls.StackPanel; $a = New-Object Windows.Controls.TextBlock; $a.Text = $k.nome; $a.FontWeight = 'SemiBold'; $a.FontSize = 15
    $d = New-Object Windows.Controls.TextBlock; $d.Text = $k.texto; $d.TextWrapping = 'Wrap'; $d.Foreground = Pincel '#B4BAC8'; [void]$p.Children.Add($a); [void]$p.Children.Add($d); $c.Content = $p
    [Windows.Automation.AutomationProperties]::SetName($c, $k.nome)
    $c.Add_Click({ param($quem) try { LigaPacote $quem.Tag $S.jogo.pasta ([bool]$quem.IsChecked); $S.texto = "$($quem.Tag.nome): $(if ($quem.IsChecked) { 'ligado' } else { 'desligado' })"; if ($S.confere) { $S.confere = $false; Comeca 'Trabalha' } } catch { $S.texto = $_.Exception.Message; $quem.IsChecked = -not $quem.IsChecked } })
    [void]$ui.ListaPac.Children.Add($c)
  }
  $ui.ListaMods.Text = (@($S.m.jogo.arquivos | Where-Object { -not $_.opcional -and $_.caminho -like 'mods/*' } | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.caminho) -replace '[-_](fabric|bundled|v?\d).*$', '' }) | Sort-Object) -join ', '
}
function PintaConfig {
  $p = $S.srv.pasta; $c = LeConfig; $ui.CfgSrv.Visibility = $(if ($p) { 'Visible' } else { 'Collapsed' }); $ui.CfgEnd.Visibility = $(if ($p) { 'Collapsed' } else { 'Visible' })
  $ui.SrvPasta.Text = $(if ($p) { $p } else { 'Nenhum servidor neste PC.' }); $ui.AbrirSrv.IsEnabled = [bool]$p; $ui.End.Text = "$($c.endereco)"; $ui.Trocando.IsChecked = -not $c.fotoparada
  if (-not $p) { return }
  $tot = 16; try { $tot = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB) } catch { }
  $agora = LeMemoria $p; $ui.MemTxt.Text = "Este PC tem $tot GB. O jogo também precisa de memória, então deixe sobrar. Vale na próxima vez que o servidor ligar. A memória do jogo se muda no Modrinth."
  $ui.MemOp.Children.Clear()
  foreach ($g in @(0) + @(3, 4, 6, 8, 10, 12 | Where-Object { $_ -le $tot - 6 -or $_ -eq 3 })) {
    $b = New-Object Windows.Controls.Button; $b.Style = $w.FindResource('Chip'); $b.Tag = [string][char]$(if ($g -eq $agora) { 0xE73E } else { 0xE950 }); $b.Content = $(if ($g) { "$g GB" } else { 'Automático' }); $b.DataContext = $g
    if ($g -eq $agora) { $b.BorderBrush = Pincel '#F5C451'; $b.FontWeight = 'SemiBold' }
    $b.Add_Click({ param($quem) try { GravaMemoria $S.srv.pasta ([int]$quem.DataContext); $S.texto = $(if ($S.vivo.servidor) { 'Memória mudada. Reinicie o servidor para valer.' } else { 'Memória do servidor mudada.' }) } catch { $S.texto = "Não consegui mudar: $($_.Exception.Message)" }; PintaConfig })
    [void]$ui.MemOp.Children.Add($b)
  }
}
function MostraAba($a) {
  foreach ($p in 'Inicio', 'Mods', 'Config', 'Console') { $ui["Pag$p"].Visibility = $(if ($p -eq $a) { 'Visible' } else { 'Collapsed' }) }
  if ($a -eq 'Mods') { PintaMods } elseif ($a -eq 'Config') { PintaConfig } elseif ($a -eq 'Console') { $script:logVisto = $null; Pinta; $ui.Log.UpdateLayout(); $ui.Log.ScrollToEnd() }
}
$ui.AbaInicio.Add_Checked({ MostraAba 'Inicio' }); $ui.AbaMods.Add_Checked({ MostraAba 'Mods' }); $ui.AbaConfig.Add_Checked({ MostraAba 'Config' }); $ui.AbaConsole.Add_Checked({ MostraAba 'Console' })

# --- cliques
function Pergunta($t) { return ([Windows.MessageBox]::Show($w, $t, 'CobbleSpin', 'YesNo', 'Question', 'No') -eq 'Yes') }
function Reiniciar {
  $n = [int]$S.vivo.agora; $q = $(if ($n) { "$n $(if ($n -eq 1) { 'pessoa está jogando e vai cair' } else { 'pessoas estão jogando e vão cair' }). " } else { '' })
  if (Pergunta "${q}Reiniciar o servidor? O mundo é salvo antes.") { Comeca 'ReiniciaServidor' }
}
function EscolhePasta {
  $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Escolha a pasta do servidor, a que tem "1 - Instalar" dentro'
  if ($d.ShowDialog() -ne 'OK') { return }
  if (PastaServidor $d.SelectedPath) { $c = LeConfig; $c.servidor = $d.SelectedPath; GravaConfig $c; $S.srv = @{ estado = 'conferindo' }; Comeca 'Trabalha' }
  else { $S.texto = 'Essa pasta não tem um servidor instalado. Escolha a que tem "1 - Instalar" dentro.' }
}
function Abre($p) { if ($p -and (Test-Path -LiteralPath $p)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $p + '"') } else { $S.texto = 'Essa pasta não existe mais.' } }
$ui.Trocar.Add_Click({ EscolhePasta }); $ui.Trocar2.Add_Click({ EscolhePasta }); $ui.AbrirSrv.Add_Click({ Abre $S.srv.pasta }); $ui.PastaJogo.Add_Click({ Abre $S.jogo.pasta }); $ui.PastaMods.Add_Click({ Abre (Join-Path $S.jogo.pasta 'mods') })
$ui.Ram.Add_Click({ $ui.AbaConfig.IsChecked = $true }); $ui.Reinicia.Add_Click({ Reiniciar }); $ui.Registro.Add_Click({ Start-Process notepad.exe ('"' + (Join-Path $Casa 'registro.txt') + '"') })
$ui.Trocando.Add_Click({ $c = LeConfig; $c.fotoparada = -not $ui.Trocando.IsChecked; GravaConfig $c; if ($c.fotoparada) { $relFoto.Stop() } else { $relFoto.Start() } })
$ui.SalvaEnd.Add_Click({ $c = LeConfig; $c.endereco = $ui.End.Text.Trim(); GravaConfig $c; $S.olha = $true; $S.texto = $(if ($c.endereco) { 'Endereço salvo' } else { 'Endereço apagado' }) })
function EnviaDoConsole { $t = $ui.Cmd.Text.Trim() -replace '^/', ''; if (-not $t -or -not $S.fim) { return }; if ($t -eq 'stop' -and -not (Pergunta 'Desligar o servidor? O mundo é salvo antes.')) { return }; $ui.Cmd.Text = ''; Comeca 'Comanda $arg' $t }
$ui.EnviaCmd.Add_Click({ EnviaDoConsole }); $ui.Cmd.Add_KeyDown({ param($quem, $e) if ($e.Key -eq 'Return') { EnviaDoConsole } })
$ui.Jogar.Add_Click({
    try {
      if ($S.jogo.estado -eq 'semmodrinth') { Start-Process 'https://modrinth.com/app'; return }
      if ($S.jogo.estado -eq 'reimportar') { Comeca 'Importa'; return }
      if ($S.jogo.id) {
        $u = 'modrinth://launch/instance/' + [Uri]::EscapeDataString($S.jogo.id); $onde = ''
        if ($S.vivo.responde) { $onde = $(if ($S.srv.pasta) { $pt = PortaLocal $S.srv.pasta; if ($pt -eq 25565) { 'localhost' } else { "localhost:$pt" } } else { (LeConfig).endereco }) }
        if ($onde) { $u += '?server=' + [Uri]::EscapeDataString($onde) }
        Start-Process $u; $S.texto = $(if ($onde) { 'Abrindo o jogo. No menu, clique em JOGAR' } else { 'Abrindo o jogo pelo Modrinth' })
      } else { Start-Process -FilePath (AchaProgramaModrinth); $S.texto = 'No Modrinth, abra o CobbleSpin e clique em Play' }
    } catch { Anota "jogar: $($_.Exception.Message)"; $S.texto = "Não consegui abrir o Modrinth: $($_.Exception.Message)" }
  })
$ui.Ligar.Add_Click({
    try {
      if ($S.srv.estado -eq 'nenhum') { EscolhePasta; return }
      if ($script:botaoSrv -eq 'Reiniciar e atualizar') { Reiniciar; return }
      if ($S.srv.estado -eq 'semeula') { Start-Process -FilePath (Join-Path $S.srv.pasta '1 - Instalar.bat') -WorkingDirectory $S.srv.pasta; return }
      AbreServidor $S.srv.pasta; $ui.Ligar.IsEnabled = $false; $S.olha = $true; $S.texto = 'Servidor ligando. Espere "Tudo pronto! Pode entrar." na janela dele.'
    } catch { Anota "ligar: $($_.Exception.Message)"; $S.texto = "Não consegui abrir o servidor: $($_.Exception.Message)" }
  })
$ui.DeNovo.Add_Click({ $S.jogo = @{ estado = 'conferindo' }; $S.srv = @{ estado = 'conferindo' }; Comeca 'Trabalha' })

# --- relogio da janela
$script:pintado = ''; $script:botaoSrv = ''; $script:ps = $null
$rel = New-Object Windows.Threading.DispatcherTimer; $rel.Interval = [TimeSpan]::FromMilliseconds(120)
$rel.Add_Tick({
    try {
      $ui.Barra.Width = $ui.Tudo.ActualWidth * $S.pct / 100; $ui.Status.Text = $S.texto; Gira (-not $S.fim)
      if ($S.reinicia) { $rel.Stop(); $S.para = $true; $trava.ReleaseMutex(); Start-Process -WindowStyle Hidden -FilePath (Get-Process -Id $PID).Path -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $Eu + '"'); $w.Close(); return }
      if ($S.visual -and -not $script:temVisual) { $script:temVisual = $true; PintaNoticias; TrocaFoto; if (-not (LeConfig).fotoparada) { $relFoto.Start() } }
      if ($S.conta -and "$($S.conta.nome)|$($S.conta.pele)" -ne $script:contaVista) { $script:contaVista = "$($S.conta.nome)|$($S.conta.pele)"; PintaConta }
      $k = "$($S.fim)|$($S.jogo.estado)|$($S.srv.estado)|$($S.publicada)|$($S.vivo.hora.Ticks)|$($S.conta.nome)"
      if ($k -ne $script:pintado) { $script:pintado = $k; Pinta }
    } catch { Anota "janela: $($_.Exception.Message) linha $($_.InvocationInfo.ScriptLineNumber)" }
  })
$w.Add_Closing({ param($quem, $e) if (-not $S.fim -and -not $S.reinicia -and -not $Retrato -and -not (Pergunta 'Ainda estou trabalhando. Fechar mesmo assim?')) { $e.Cancel = $true } })
$w.Add_ContentRendered({
    if ($Retrato) {
      $w.UpdateLayout(); $w.Dispatcher.Invoke([Action] { }, 'ApplicationIdle')
      $g = $w.Content; $r = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$g.ActualWidth), ([int]$g.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32); $r.Render($g)
      $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($r)); $f = [IO.File]::Create($Retrato); $e.Save($f); $f.Close(); $w.Close(); return
    }
    $rel.Start(); CriaAtalho; Comeca 'Trabalha'; $script:vigia = NovoRunspace 'Vigia'
  })
if ($Retrato) {
  # retrato para conferir o desenho: dados de exemplo, nada e procurado nem mudado
  $S.m = BuscaManifesto; $S.publicada = $S.m.versao; $ex = $S.m.versao; BaixaVisual; $anima = $false
  $S.jogo = @{ estado = 'pronto'; versao = $ex; pasta = 'C:\Exemplo\jogo' }; $S.srv = @{ estado = 'pronto'; versao = $ex; pasta = 'C:\Exemplo\Servidor-JoJo' }
  $S.vivo = @{ hora = Get-Date; servidor = $true; responde = $true; agora = 2; max = 6; ping = 1; ram = 3.1; teto = 4; log = "[12:00:00] [Server thread/INFO]: Exemplo de linha do servidor`n" * 30 }
  $S.conta = @{ nome = 'Exemplo' }; $S.fim = $true; $S.texto = 'Tudo na versão mais nova'; $ui.Barra.Width = 1200; $ui.Status.Text = $S.texto
  PintaConta; Pinta; PintaNoticias; TrocaFoto; if ($Aba -ne 'Inicio') { $ui["Aba$Aba"].IsChecked = $true }
}
[void]$w.ShowDialog()
$S.para = $true
foreach ($p in $script:ps, $script:vigia) { if ($p) { try { [void]$p.BeginStop($null, $null) } catch { } } }
[Environment]::Exit(0)
