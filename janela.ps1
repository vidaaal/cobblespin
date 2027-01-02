# ---------------------------------------------------------------- janela
$trava = New-Object Threading.Mutex $false, ('CobbleSpinAtualizador' + $(if ($Casa -ne (Join-Path $env:LOCALAPPDATA 'CobbleSpin')) { '-' + ($Casa -replace '\W', '_') }))  # uma janela por pasta
$minha = $false; try { $minha = $trava.WaitOne(4000) } catch [Threading.AbandonedMutexException] { $minha = $true }
if (-not $minha -and -not $Retrato) { exit }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing
function DeBase64($t) { return , [Convert]::FromBase64String(($t -replace '\s', '')) }
function ImagemDe($bytes) { $b = New-Object Windows.Media.Imaging.BitmapImage; $b.BeginInit(); $b.CacheOption = 'OnLoad'; $b.StreamSource = New-Object IO.MemoryStream (, $bytes); $b.EndInit(); $b.Freeze(); return $b }
function Pincel($c) { return [Windows.Media.BrushConverter]::new().ConvertFromString($c) }
$FUNDO = '@@FUNDO@@'
$LETRAS = '@@LETRAS@@'
$BOLA = '@@BOLA@@'
$ICONE = '@@ICONE@@'
$MONOCRAFT = '@@MONOCRAFT@@'
$MONOCRAFT_BOLD = '@@MONOCRAFT_BOLD@@'
[xml]$x = @'
@@XAML@@
'@
# agrupa na barra de tarefas como CobbleSpin, e nao como PowerShell
try { Add-Type -Namespace CobbleSpin -Name Barra -MemberDefinition '[DllImport("shell32.dll", CharSet=CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'; [void][CobbleSpin.Barra]::SetCurrentProcessExplicitAppUserModelID('CobbleSpin.Launcher') } catch { Anota "barra: $($_.Exception.Message)" }
$w = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $x))
$ui = @{}; foreach ($n in $x.SelectNodes('//@*[local-name()="Name" and namespace-uri()="http://schemas.microsoft.com/winfx/2006/xaml"]')) { $e = $w.FindName($n.Value); if ($e) { $ui[$n.Value] = $e } }
$ui.FundoA.Source = ImagemDe (DeBase64 $FUNDO); $ui.Letras.Source = ImagemDe (DeBase64 $LETRAS); $ui.Bola.Source = ImagemDe (DeBase64 $BOLA); $w.Icon = ImagemDe (DeBase64 $ICONE)
try {
  $fd = Join-Path $Casa 'fontes'
  New-Item -ItemType Directory -Force -Path $fd | Out-Null
  $fReg = Join-Path $fd 'Monocraft.ttf'; if (-not (Test-Path -LiteralPath $fReg)) { [IO.File]::WriteAllBytes($fReg, (DeBase64 $MONOCRAFT)) }
  $fBold = Join-Path $fd 'Monocraft-SemiBold.ttf'; if (-not (Test-Path -LiteralPath $fBold)) { [IO.File]::WriteAllBytes($fBold, (DeBase64 $MONOCRAFT_BOLD)) }
  $famPixel = [Windows.Media.FontFamily]::new([Uri]($fd.TrimEnd('\') + '\'), './#Monocraft')
  $w.Resources['Titulo'] = $famPixel
  $w.Resources['Texto'] = $famPixel
  $w.FontFamily = $famPixel
} catch { Anota "letra: $($_.Exception.Message)" }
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

# --- fotos do servidor no fundo + indicadores em pixel
$script:foto = -1; $script:naB = $false
function CaminhoFoto($f) { return (Join-Path $Casa ('fotos\' + $f.sha512.Substring(0, 24) + '.jpg')) }
function PintaDotsFoto($total, $atual) {
  $ui.DotsFoto.Children.Clear()
  if ($total -le 1) { return }
  $max = [math]::Min($total, 14)
  for ($i = 0; $i -lt $max; $i++) {
    $ativo = ($i -eq ($atual % $max))
    $r = New-Object Windows.Shapes.Rectangle
    $r.Height = 5
    $r.Width = $(if ($ativo) { 18 } else { 6 })
    $r.RadiusX = 1.5; $r.RadiusY = 1.5
    $r.Margin = '0,0,5,0'
    $r.Fill = Pincel $(if ($ativo) { '#FFDA5C' } else { '#66264C61' })
    if ($ativo) { $r.Stroke = Pincel '#2B1902'; $r.StrokeThickness = 0.5 }
    [void]$ui.DotsFoto.Children.Add($r)
  }
}
function TrocaFoto {
  $l = @($S.visual.fotos | Where-Object { Test-Path -LiteralPath (CaminhoFoto $_) }); if (-not $l.Count) { return }
  $script:foto = ($script:foto + 1) % $l.Count; $f = $l[$script:foto]
  try { $img = ImagemDe ([IO.File]::ReadAllBytes((CaminhoFoto $f))) } catch { Anota "foto ruim: $($_.Exception.Message)"; return }
  $t = [Windows.Duration][TimeSpan]::FromSeconds($(if ($anima) { 1.4 } else { 0 }))
  if ($script:naB) { $ui.FundoA.Source = $img; $para = 0.0 } else { $ui.FundoB.Source = $img; $para = 1.0 }
  $script:naB = -not $script:naB
  $ui.FundoB.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation $para, $t))
  $ui.Lugar.Text = $f.lugar; $ui.SeloLugar.Visibility = 'Visible'
  PintaDotsFoto $l.Count $script:foto
}
$relFoto = New-Object Windows.Threading.DispatcherTimer; $relFoto.Interval = [TimeSpan]::FromSeconds(9)
$relFoto.Add_Tick({ if ($w.WindowState -ne 'Minimized' -and $ui.AbaInicio.IsChecked) { TrocaFoto } })

# --- noticias com acento colorido por categoria
function Quando($d) { try { $n = ((Get-Date).Date - [datetime]::ParseExact($d, 'yyyy-MM-dd', $null)).Days } catch { return '' }; if ($n -le 0) { 'Hoje' } elseif ($n -eq 1) { 'Ontem' } elseif ($n -lt 30) { "$n dias atrás" } else { $d.Substring(8, 2) + '/' + $d.Substring(5, 2) + '/' + $d.Substring(0, 4) } }
$CorTipo = @{
  NOVIDADE = '#FFDA63', '#2F250E', '#F5BA38'
  EVENTO   = '#D8B0FF', '#2A1B3D', '#B675FF'
  CONSERTO = '#63F2DF', '#0E2E30', '#20D3B8'
  AVISO    = '#FFB099', '#3B1E18', '#FF785A'
}
function PintaNoticias {
  $ui.ListaNot.Children.Clear()
  foreach ($n in @($S.visual.noticias | Select-Object -First 3)) {
    $c = $CorTipo[[string]$n.tipo]; if (-not $c) { $c = $CorTipo.NOVIDADE }
    $b = New-Object Windows.Controls.Border
    $b.Background = Pincel '#D40E1E2B'
    $b.CornerRadius = 9
    $b.Margin = '0,0,0,8'
    $b.BorderBrush = Pincel '#1E3E52'
    $b.BorderThickness = 1
    $g = New-Object Windows.Controls.Grid
    $faixa = New-Object Windows.Controls.Border
    $faixa.Width = 4; $faixa.CornerRadius = 2; $faixa.Margin = '0,8,0,8'; $faixa.HorizontalAlignment = 'Left'; $faixa.Background = Pincel $c[2]
    [void]$g.Children.Add($faixa)
    $d = New-Object Windows.Controls.DockPanel
    $d.Margin = '11,8,10,8'
    if ($n.imagem -and (Test-Path -LiteralPath (CaminhoFoto $n.imagem))) {
      $qm = New-Object Windows.Controls.Border
      $qm.Width = 52; $qm.Height = 52; $qm.CornerRadius = 6; $qm.VerticalAlignment = 'Center'; $qm.Margin = '0,0,11,0'
      $qm.BorderBrush = Pincel '#284E63'; $qm.BorderThickness = 1; $qm.Background = Pincel '#071018'; $qm.ClipToBounds = $true
      $ib = New-Object Windows.Media.ImageBrush (ImagemDe ([IO.File]::ReadAllBytes((CaminhoFoto $n.imagem)))); $ib.Stretch = 'UniformToFill'; $qm.Child = (New-Object Windows.Controls.Border); $qm.Child.Background = $ib
      [void]$d.Children.Add($qm)
    }
    $p = New-Object Windows.Controls.StackPanel; $p.VerticalAlignment = 'Center'
    $topo = New-Object Windows.Controls.DockPanel
    $h = New-Object Windows.Controls.TextBlock; $h.Text = Quando $n.data; $h.FontSize = 10; $h.Foreground = Pincel '#7EA2B5'; $h.VerticalAlignment = 'Center'
    [Windows.Controls.DockPanel]::SetDock($h, 'Right')
    $e = New-Object Windows.Controls.Border; $e.Background = Pincel $c[1]; $e.BorderBrush = Pincel $c[2]; $e.BorderThickness = 1; $e.CornerRadius = 4; $e.Padding = '6,1,6,2'; $e.HorizontalAlignment = 'Left'
    $et = New-Object Windows.Controls.TextBlock; $et.Text = $n.tipo; $et.FontSize = 9.5; $et.FontWeight = 'SemiBold'; $et.Foreground = Pincel $c[0]; $e.Child = $et
    [void]$topo.Children.Add($h); [void]$topo.Children.Add($e)
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $n.texto; $t.TextWrapping = 'Wrap'; $t.FontSize = 11; $t.LineHeight = 15; $t.Foreground = Pincel '#EBF6FC'; $t.Margin = '0,5,0,0'
    [void]$p.Children.Add($topo); [void]$p.Children.Add($t)
    [void]$d.Children.Add($p); [void]$g.Children.Add($d); $b.Child = $g
    [void]$ui.ListaNot.Children.Add($b)
  }
  if ($ui.ListaNot.Children.Count) { $ui.Noticias.Visibility = 'Visible' }
}

# --- quem esta jogando
function PintaConta {
  $ui.Nome.Text = $S.conta.nome; $ui.Conta.Visibility = 'Visible'
  if (-not $S.conta.pele) { $ui.Cara.Visibility = 'Collapsed'; $ui.CaraIcone.Visibility = 'Visible'; return }
  try { $k = ImagemDe ([IO.File]::ReadAllBytes($S.conta.pele)); $e = [int]($k.PixelWidth / 64)
    $ui.CaraA.Source = New-Object Windows.Media.Imaging.CroppedBitmap $k, (New-Object Windows.Int32Rect (8 * $e), (8 * $e), (8 * $e), (8 * $e))
    $ui.CaraB.Source = New-Object Windows.Media.Imaging.CroppedBitmap $k, (New-Object Windows.Int32Rect (40 * $e), (8 * $e), (8 * $e), (8 * $e)); $ui.Cara.Visibility = 'Visible'; $ui.CaraIcone.Visibility = 'Collapsed' } catch { Anota "pele: $($_.Exception.Message)"; $ui.Cara.Visibility = 'Collapsed'; $ui.CaraIcone.Visibility = 'Visible' }
}

function CriaAtalho {
  $c = LeConfig; if ($c.atalho -and (Test-Path -LiteralPath (Join-Path $Casa 'icone.png'))) { return }; $novo = -not $c.atalho
  try {
    $png = DeBase64 $ICONE; [IO.File]::WriteAllBytes((Join-Path $Casa 'icone.png'), $png); $ico = Join-Path $Casa 'cobblespin.ico'
    $b = New-Object IO.MemoryStream; $e = New-Object IO.BinaryWriter $b
    $e.Write([uint16]0); $e.Write([uint16]1); $e.Write([uint16]1); $e.Write([byte]0); $e.Write([byte]0); $e.Write([byte]0); $e.Write([byte]0); $e.Write([uint16]1); $e.Write([uint16]32); $e.Write([uint32]$png.Length); $e.Write([uint32]22); $e.Write($png); $e.Flush()
    [IO.File]::WriteAllBytes($ico, $b.ToArray())
    if (-not $novo) { return }  # quem apagou o atalho de proposito continua sem ele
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

# --- auxiliares visuais de badges e grades
function SetaBadge($borda, $texto, $ponto, $label, $corPto, $fundo, $bordaCor, $corTxt) {
  $texto.Text = $label
  $ponto.Fill = Pincel $corPto
  $borda.Background = Pincel $fundo
  $borda.BorderBrush = Pincel $bordaCor
  $texto.Foreground = Pincel $corTxt
}
function AjustaColuna($col, $visivel) {
  if ($visivel) { $col.Width = New-Object Windows.GridLength 1, 'Star' }
  else { $col.Width = New-Object Windows.GridLength 0 }
}
function AjustaGap($col, $visivel, $px = 8) {
  if ($visivel) { $col.Width = New-Object Windows.GridLength $px }
  else { $col.Width = New-Object Windows.GridLength 0 }
}

# --- textos e botoes
function Letreiro($b, $t) { $b.Content = $t; $b.FontSize = $(if ($t -eq 'JOGAR') { 27 } elseif ($t.Length -gt 14) { 14 } else { 17 }) }
function Ponto($e, $cor) { $e.Fill = Pincel $cor }
function Pinta {
  $j = $S.jogo; $v = $j.versao; $fim = $S.fim; $vi = $S.vivo; $pub = $S.publicada
  $b = 'JOGAR'; $cor = '#6B8899'; $bj = 'CONFERINDO'; $bjF = '#10222E'; $bjB = '#284A5E'; $bjT = '#A7C7D8'
  switch ($j.estado) {
    'conferindo' { $t = 'Conferindo versão...'; $ok = $false }
    'pronto' { $t = "Versão $v"; $ok = $true; $cor = '#4CE06F'; $bj = 'PRONTO'; $bjF = '#0D2922'; $bjB = '#267A52'; $bjT = '#8BF5B0' }
    'maisnova' { $t = "Versão $v (mais nova). Não mexi."; $ok = $true; $cor = '#4CE06F'; $bj = 'ATUAL'; $bjF = '#0D2922'; $bjB = '#267A52'; $bjT = '#8BF5B0' }
    'semrede' { $t = "Versão $v (sem conexão)."; $ok = $true; $bj = 'OFFLINE'; $bjF = '#21262E'; $bjB = '#4A5866'; $bjT = '#C4D2DC' }
    'aberto' { $t = "Aberto na $v. Feche para receber a $pub."; $b = 'Jogo aberto'; $ok = $false; $cor = '#F5C451'; $bj = 'ABERTO'; $bjF = '#2C2310'; $bjB = '#8F6C1B'; $bjT = '#FFE28A' }
    'instalar' { $t = $(if ($j.traz) { 'Suas configurações vêm junto.' } elseif ($S.via.id -eq 'modrinth') { 'Confirme na janela que vai abrir.' } else { 'Jogo e mods, num clique só.' }); $b = 'Instalar jogo'; $ok = [bool]$pub; $bj = 'INSTALAR'; $bjF = '#2C2310'; $bjB = '#8F6C1B'; $bjT = '#FFE28A' }
    'entrar' { $t = 'Entre uma vez com a conta Microsoft que tem o Minecraft Java.'; $b = 'Entrar na conta'; $ok = $true; $bj = 'ENTRAR'; $bjF = '#2C2310'; $bjB = '#8F6C1B'; $bjT = '#FFE28A' }
    'semlauncher' { $t = "Versão $v instalada."; $b = 'JOGAR'; $ok = $true; $cor = '#4CE06F'; $bj = 'PRONTO'; $bjF = '#0D2922'; $bjB = '#267A52'; $bjT = '#8BF5B0' }
    default { $t = "Falhou: $($j.msg)"; $ok = [bool]$j.pasta; $cor = '#FF8A80'; $bj = 'ERRO'; $bjF = '#36181A'; $bjB = '#9E3E44'; $bjT = '#FFB3AD' }
  }
  if ($vi.jogo -and $j.estado -in 'pronto', 'maisnova', 'semrede') { $t = "Versão $v em execução."; $b = 'Jogo aberto'; $ok = $false; $cor = '#4CE06F'; $bj = 'JOGANDO'; $bjF = '#0D2922'; $bjB = '#267A52'; $bjT = '#8BF5B0' }
  $ui.TxtJogo.Text = $t; $ui.TxtJogo.ToolTip = $t; Letreiro $ui.Jogar $b; $ui.Jogar.IsEnabled = ($ok -and $fim) -or $S.entrando
  if ($S.entrando) { Letreiro $ui.Jogar 'Cancelar' }
  $ui.SaiConta.Visibility = $(if ((Direto) -and $S.conta) { 'Visible' } else { 'Collapsed' }); $ui.SaiConta.IsEnabled = $fim
  SetaBadge $ui.BadgeJogo $ui.BadgeJogoT $ui.PtoJogo $bj $cor $bjF $bjB $bjT
  if ($S.conta) { $ui.ContaT.Text = $(if ($vi.jogo) { 'jogando' } else { 'fora do jogo' }); Ponto $ui.ContaP $(if ($vi.jogo) { '#4CE06F' } else { '#7EA2B5' }) }

  $dono = Dono; $s2 = $S.srv; $v = $s2.versao; $b = 'Ligar servidor'; $cor = '#6B8899'; $lig = [bool]$vi.servidor
  $bs = 'CONFERINDO'; $bsF = '#10222E'; $bsB = '#284A5E'; $bsT = '#A7C7D8'
  switch ($s2.estado) {
    'conferindo' { $t = 'Conferindo...' ; $ok = $false }
    'pronto' { $t = "Versão $v, desligado."; $ok = $true; $bs = 'DESLIGADO'; $bsF = '#14202B'; $bsB = '#2E485C'; $bsT = '#A7C7D8' }
    'maisnova' { $t = "Versão $v (mais nova)."; $ok = $true; $bs = 'ATUAL'; $bsF = '#14202B'; $bsB = '#2E485C'; $bsT = '#A7C7D8' }
    'semrede' { $t = "Versão $v (sem rede)."; $ok = $true; $bs = 'OFFLINE'; $bsF = '#1F242B'; $bsB = '#495561'; $bsT = '#C4D2DC' }
    'aberto' { $t = "Na $v. Reinicie para $pub."; $ok = $true; $cor = '#F5C451'; $b = 'Reiniciar e atualizar'; $bs = 'ATUALIZAR'; $bsF = '#2C2310'; $bsB = '#8F6C1B'; $bsT = '#FFE28A' }
    'nenhum' {
      $t = 'Não achei a pasta do servidor.'
      $bs = 'SEM PASTA'; $bsF = '#2C2310'; $bsB = '#8F6C1B'; $bsT = '#FFE28A'; $cor = '#F5C451'
      $b = 'Escolher pasta'; $ok = $true
    }
    'semeula' { $t = 'Falta aceitar os termos.'; $b = 'Abrir instalador'; $ok = $true; $bs = 'EULA'; $bsF = '#2C2310'; $bsB = '#8F6C1B'; $bsT = '#FFE28A' }
    default { $t = 'Não deu para atualizar.'; $ok = $false; $cor = '#FF8A80'; $bs = 'ERRO'; $bsF = '#36181A'; $bsB = '#9E3E44'; $bsT = '#FFB3AD' }
  }
  if ($lig -and $s2.estado -in 'pronto', 'maisnova', 'semrede') {
    if ($vi.responde) { if ($S.texto -like '*Espere o selo LIGADO.') { $S.texto = 'Servidor ligado.' }; $t = "Versão $v"; $b = 'Servidor ligado'; $ok = $false; $cor = '#4CE06F'; $bs = 'LIGADO'; $bsF = '#0D2922'; $bsB = '#267A52'; $bsT = '#8BF5B0' }
    else { $t = "Ligando a $v..."; $b = 'Ligando...'; $ok = $false; $cor = '#F5C451'; $bs = 'LIGANDO'; $bsF = '#2C2310'; $bsB = '#8F6C1B'; $bsT = '#FFE28A' }
  }
  if ($s2.estado -eq 'aberto' -and -not $lig -and $vi.hora) { $t = "Fechado na $v. Clique em Conferir."; $b = 'Ligar servidor'; $ok = $false; $bs = 'FECHADO'; $bsF = '#2C2310'; $bsB = '#8F6C1B'; $bsT = '#FFE28A' }
  if (-not $dono) {
    $t = ''; $ok = $false; $cor = '#6B8899'; $bsF = '#14202B'; $bsB = '#2E485C'; $bsT = '#A7C7D8'
    if ($vi.responde) { $bs = 'ONLINE'; $cor = '#4CE06F'; $bsF = '#0D2922'; $bsB = '#267A52'; $bsT = '#8BF5B0' }
    elseif (-not (LeConfig).endereco) { $bs = 'SEM ENDEREÇO' } elseif ($vi.hora -and $vi.Contains('responde')) { $bs = 'OFFLINE' } else { $bs = 'CONFERINDO' }
  }
  $ui.Ligar.Visibility = $(if ($dono) { 'Visible' } else { 'Collapsed' }); $ui.AbaConsole.Visibility = $ui.Ligar.Visibility
  if (-not $dono -and $ui.AbaConsole.IsChecked) { $ui.AbaInicio.IsChecked = $true }
  $ui.PtoTxtSrv.Visibility = $(if ($t) { 'Visible' } else { 'Collapsed' }); $ui.TxtSrv.Text = $t; $ui.TxtSrv.ToolTip = $(if ($s2.pasta) { "$t`n$($s2.msg)`n$($s2.pasta)".Replace("`n`n", "`n") } else { $t }); $ui.TxtLigar.Text = $b; $ui.Ligar.IsEnabled = $ok -and $fim
  SetaBadge $ui.BadgeSrv $ui.BadgeSrvT $ui.PtoSrv $bs $cor $bsF $bsB $bsT
  $ui.PtoLigar.Visibility = $(if ($b -eq 'Servidor ligado') { 'Visible' } else { 'Collapsed' })
  $script:botaoSrv = $b

  # Visibilidade e alinhamento simetrico das acoes do Jogo
  $temJogo = [bool]$j.pasta
  $ui.PastaJogo.Visibility = $(if ($temJogo) { 'Visible' } else { 'Collapsed' })
  if ($temJogo) { $ui.ColPastaJogo.Width = New-Object Windows.GridLength 1, 'Star'; $ui.AcoesJogo.ColumnDefinitions[1].Width = New-Object Windows.GridLength 8 }
  else { $ui.ColPastaJogo.Width = New-Object Windows.GridLength 0; $ui.AcoesJogo.ColumnDefinitions[1].Width = New-Object Windows.GridLength 0 }

  # Visibilidade e alinhamento simetrico das acoes do Servidor (1 linha sem buracos)
  $temSrv = [bool]$s2.pasta
  foreach ($k in 'Trocar', 'Ram') { $ui[$k].Visibility = $(if ($temSrv) { 'Visible' } else { 'Collapsed' }) }
  $ui.Trocar.ToolTip = "Trocar pasta do servidor (agora: $($s2.pasta))"
  $ui.Reinicia.Visibility = $(if ($lig) { 'Visible' } else { 'Collapsed' })
  $ui.Reinicia.IsEnabled = $fim; $ui.DeNovo.IsEnabled = $fim; $ui.Trocar.IsEnabled = $fim
  AjustaColuna $ui.ColTrocar $temSrv
  AjustaGap $ui.GapSrv1 ($temSrv -and $temSrv)
  AjustaColuna $ui.ColRam $temSrv
  AjustaGap $ui.GapSrv2 ($temSrv -and $lig)
  AjustaColuna $ui.ColReinicia $lig
  $ui.AcoesSrv.Visibility = $(if ($temSrv -or $lig) { 'Visible' } else { 'Collapsed' })

  # HUD de Telemetria
  $temDados = [bool]($vi.responde -or ($lig -and $vi.ram))
  $ui.Dados.Visibility = $(if ($temDados) { 'Visible' } else { 'Collapsed' })
  $ui.SemDados.Visibility = $(if ($temDados) { 'Collapsed' } else { 'Visible' })
  if (-not $temDados) {
    $ui.SemDadosT.Text = $(if (-not $dono) { switch ($bs) { 'SEM ENDEREÇO' { 'Ponha o endereço em Configurações.' } 'OFFLINE' { 'Desligado, ou o endereço está errado.' } default { 'Conferindo...' } } } elseif ($s2.estado -eq 'nenhum') { 'Clique em Escolher pasta.' } elseif ($s2.estado -eq 'semeula') { 'Abra o instalador e aceite os termos.' } elseif ($s2.estado -notin 'pronto', 'maisnova', 'semrede', 'aberto', 'conferindo') { "$($s2.msg)" } elseif ($s2.estado -eq 'conferindo') { 'Conferindo...' } else { 'Servidor desligado.' })
  }
  $temRam = [bool]$vi.ram
  $ui.CxRam.Visibility = $(if ($temRam) { 'Visible' } else { 'Collapsed' })
  AjustaColuna $ui.ColDadoRam $temRam
  AjustaGap $ui.GapDado1 $temRam
  if ($temRam) { $ui.DRam.Text = ([double]$vi.ram).ToString('0.0', [cultureinfo]::InvariantCulture).Replace('.', ',') + ' GB'; if ($vi.teto) { $ui.CxRam.ToolTip = "O Java usa um pouco além do limite de $($vi.teto) GB do servidor" } }
  if ($vi.responde) { $ui.DJog.Text = "$($vi.agora) / $($vi.max)"; $ui.DPing.Text = "$($vi.ping) ms" } else { $ui.DJog.Text = '...'; $ui.DPing.Text = '...' }

  if ($pub) { $ui.CfgVersao.Text = "v$pub" }

  if ($ui.AbaConsole.IsChecked) {
    if (-not $s2.pasta) {
      $ui.ConsoleT.Text = 'Sem a pasta do servidor'; $ui.PtoConsole.Fill = Pincel '#6F93A6'
      $ui.BadgeConsole.Background = Pincel '#12202B'; $ui.BadgeConsole.BorderBrush = Pincel '#2C4A5E'; $ui.ConsoleT.Foreground = Pincel '#9ABCCD'
    } elseif ($lig) {
      $ui.ConsoleT.Text = 'Ligado'; $ui.PtoConsole.Fill = Pincel '#4CE06F'
      $ui.BadgeConsole.Background = Pincel '#0D2922'; $ui.BadgeConsole.BorderBrush = Pincel '#267A52'; $ui.ConsoleT.Foreground = Pincel '#9BF5BC'
    } else {
      $ui.ConsoleT.Text = 'Desligado (última sessão)'; $ui.PtoConsole.Fill = Pincel '#F5C451'
      $ui.BadgeConsole.Background = Pincel '#2B2310'; $ui.BadgeConsole.BorderBrush = Pincel '#7D601A'; $ui.ConsoleT.Foreground = Pincel '#FFE28A'
    }
    $ui.EnviaCmd.IsEnabled = $lig -and $fim; $ui.Cmd.IsEnabled = $lig
    if ($vi.log -ne $script:logVisto) { $script:logVisto = $vi.log; $fundo = ($ui.Log.VerticalOffset + $ui.Log.ViewportHeight) -ge ($ui.Log.ExtentHeight - 40); $ui.Log.Text = $vi.log; if ($fundo) { $ui.Log.ScrollToEnd() } }
  }
}

# --- abas
$IconePac = @{ iris = [string][char]0xE706; texturas = [string][char]0xE790; jei = [string][char]0xE82D }
$CorPac = @{ iris = '#F5C451'; texturas = '#34D16A'; jei = '#20D3B8' }
function PintaMods {
  $ui.ListaPac.IsEnabled = $true; $ui.ListaPac.Children.Clear(); $ui.ListaModsChips.Children.Clear(); $ui.ListaMods.Text = ''; $g = $S.jogo.pasta
  $ui.PastaMods.Visibility = $(if ($g) { 'Visible' } else { 'Collapsed' })
  $ui.CardMods.Visibility = $(if ($g -and $S.m) { 'Visible' } else { 'Collapsed' })
  if (-not $g -or -not $S.m) { $ui.ModsAviso.Text = $(if ($S.jogo.estado -eq 'conferindo') { 'Conferindo...' } else { 'Instale o jogo para ver os pacotes.' }); return }
  $ui.ModsAviso.Text = $(if ($S.vivo.jogo) { 'Feche o jogo para mudar os pacotes.' } else { 'Desligar não apaga nada.' })
  foreach ($k in $Pacotes) {
    $ligado = PacoteLigado $k $g
    $cor = $(if ($CorPac[$k.id]) { $CorPac[$k.id] } else { '#20D3B8' })
    $card = New-Object Windows.Controls.Border
    $card.Background = Pincel '#0E1D2A'
    $card.BorderBrush = Pincel $(if ($ligado) { '#2A634A' } else { '#1E3B4F' })
    $card.BorderThickness = 1
    $card.CornerRadius = 11
    $card.Margin = '0,0,0,6'
    $cg = New-Object Windows.Controls.Grid
    $bar = New-Object Windows.Controls.Border; $bar.Width = 4; $bar.CornerRadius = 2; $bar.Margin = '0,7,0,7'; $bar.HorizontalAlignment = 'Left'; $bar.Background = Pincel $(if ($ligado) { '#34D16A' } else { '#254357' })
    [void]$cg.Children.Add($bar)
    $c = New-Object Windows.Controls.CheckBox; $c.Style = $w.FindResource('Chave'); $c.Margin = '14,8,14,8'; $c.Tag = $k; $c.IsChecked = $ligado; $c.IsEnabled = -not $S.vivo.jogo -and $S.fim
    $dp = New-Object Windows.Controls.DockPanel
    $ic = New-Object Windows.Controls.Border; $ic.Width = 38; $ic.Height = 38; $ic.CornerRadius = 9; $ic.Background = Pincel '#071018'; $ic.BorderBrush = Pincel $cor; $ic.BorderThickness = 1; $ic.Margin = '0,0,14,0'; $ic.VerticalAlignment = 'Center'
    $it = New-Object Windows.Controls.TextBlock; $it.Text = $(if ($IconePac[$k.id]) { $IconePac[$k.id] } else { [string][char]0xE71D }); $it.FontFamily = New-Object Windows.Media.FontFamily 'Segoe MDL2 Assets'; $it.FontSize = 16; $it.Foreground = Pincel $cor; $it.HorizontalAlignment = 'Center'; $it.VerticalAlignment = 'Center'; $ic.Child = $it
    $p = New-Object Windows.Controls.StackPanel; $p.VerticalAlignment = 'Center'
    $a = New-Object Windows.Controls.TextBlock; $a.Text = $k.nome; $a.FontWeight = 'SemiBold'; $a.FontSize = 13.5; $a.Foreground = Pincel '#F2FAFF'
    $d = New-Object Windows.Controls.TextBlock; $d.Text = $k.texto; $d.TextWrapping = 'Wrap'; $d.FontSize = 11; $d.Foreground = Pincel '#9ABCCD'; $d.Margin = '0,3,0,0'
    [void]$p.Children.Add($a); [void]$p.Children.Add($d); [void]$dp.Children.Add($ic); [void]$dp.Children.Add($p); $c.Content = $dp
    [Windows.Automation.AutomationProperties]::SetName($c, $k.nome)
    $c.Add_Click({ param($quem) try { LigaPacote $quem.Tag $S.jogo.pasta ([bool]$quem.IsChecked); $S.texto = "$($quem.Tag.nome): $(if ($quem.IsChecked) { 'ligado' } else { 'desligado' })"; if ($S.confere) { $S.confere = $false; Comeca 'Trabalha' }; PintaMods } catch { $S.texto = $_.Exception.Message; $quem.IsChecked = -not $quem.IsChecked } })
    [void]$cg.Children.Add($c); $card.Child = $cg; [void]$ui.ListaPac.Children.Add($card)
  }
  $nomesMods = @($S.m.jogo.arquivos | Where-Object { -not $_.opcional -and $_.caminho -like 'mods/*' } | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.caminho) -replace '[-_](fabric|bundled|v?\d).*$', '' } | Sort-Object)
  $ui.QtdMods.Text = "$($nomesMods.Count) MODS"
  $ui.ListaMods.Text = $nomesMods -join ', '
  if ($nomesMods.Count) {
    $ui.ListaMods.Visibility = 'Collapsed'
    $ui.ListaModsChips.Visibility = 'Visible'
    foreach ($nm in $nomesMods) {
      $chip = New-Object Windows.Controls.Border
      $chip.Background = Pincel '#071018'; $chip.BorderBrush = Pincel '#1E3E52'; $chip.BorderThickness = 1; $chip.CornerRadius = 6; $chip.Padding = '9,4'; $chip.Margin = '0,0,7,7'
      $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
      $px = New-Object Windows.Shapes.Rectangle; $px.Width = 5; $px.Height = 5; $px.Fill = Pincel '#20D3B8'; $px.Margin = '0,0,7,0'; $px.VerticalAlignment = 'Center'
      $tx = New-Object Windows.Controls.TextBlock; $tx.Text = $nm; $tx.FontSize = 11; $tx.Foreground = Pincel '#CBE8F5'
      [void]$sp.Children.Add($px); [void]$sp.Children.Add($tx); $chip.Child = $sp
      [void]$ui.ListaModsChips.Children.Add($chip)
    }
  } else {
    $ui.ListaMods.Visibility = 'Visible'
    $ui.ListaModsChips.Visibility = 'Collapsed'
  }
}
function PintaMemoria($grade, $agora, $opcoes, $autoTxt, $muda) {
  $grade.Children.Clear()
  foreach ($g in @(0) + @($opcoes)) {
    $ativo = ($g -eq $agora)
    $b = New-Object Windows.Controls.Button
    $b.Style = $w.FindResource($(if ($ativo) { 'ChipVerde' } else { 'Chip' }))
    $b.Tag = [string][char]$(if ($ativo) { 0xE73E } else { 0xE950 })
    $b.Content = $(if ($g) { "$g GB" } else { $autoTxt })
    $b.DataContext = $g
    $b.Margin = '0,0,7,7'
    $b.Padding = '8,0'
    if ($ativo) { $b.FontWeight = 'SemiBold' }
    $b.Add_Click($muda)
    [void]$grade.Children.Add($b)
  }
}
function PintaConfig {
  $p = $S.srv.pasta; $c = LeConfig; $ui.CfgSrv.Visibility = $(if ($p) { 'Visible' } else { 'Collapsed' }); $ui.CfgEnd.Visibility = $(if ($p) { 'Collapsed' } else { 'Visible' }); $ui.CfgPasta.Visibility = $(if (Dono) { 'Visible' } else { 'Collapsed' }); $ui.CfgCartao.VerticalAlignment = $(if (Dono) { 'Stretch' } else { 'Top' })
  $ui.SrvPasta.Text = $(if ($p) { $p } else { "Não achei: $($c.servidor)" }); $ui.AbrirSrv.IsEnabled = [bool]$p; $ui.End.Text = "$($c.endereco)"; $ui.Trocando.IsChecked = -not $c.fotoparada
  $v = $S.via; $muda = [bool](AbreCom) -or [bool]$c.jeito
  $ui.AbreComTxt.Text = $(if (-not $v) { 'Procurando...' } elseif (AbreCom) { [IO.Path]::GetFileNameWithoutExtension((AbreCom)) } elseif ($c.jeito -eq 'oficial') { 'Minecraft' } elseif ($v.id -eq 'nenhum') { 'Não achei o Minecraft neste PC.' } else { 'Automático' }); $ui.AbreComTxt.ToolTip = $v.exe
  $ui.AbreComPadrao.Visibility = $(if ($muda) { 'Visible' } else { 'Collapsed' }); $ui.AbreComPadrao.IsEnabled = $S.fim; $ui.AbreComEscolhe.IsEnabled = $S.fim
  $ui.AbreComInstala.Visibility = $(if ($v.id -eq 'nenhum') { 'Visible' } else { 'Collapsed' }); $ui.AbreComInstala.IsEnabled = $S.fim
  $tot = TotalRam
  $ui.MemJogoTxt.Text = "Este PC tem $tot GB. Vale na próxima vez que o jogo abrir."
  $ui.MemJogo.IsEnabled = -not $S.jogo.modrinth; if ($S.jogo.modrinth) { $ui.MemJogoTxt.Text = "Mude a memória no seu launcher." }
  PintaMemoria $ui.MemJogo ([int]$c.memoriajogo) @(3, 4, 6, 8, 10, 12 | Where-Object { $_ -le $tot - 3 -or $_ -eq 3 }) 'Automático' { param($quem) $c = LeConfig; $c.memoriajogo = [int]$quem.DataContext; GravaConfig $c; AcertaPerfil; $S.texto = 'Memória do jogo mudada.'; PintaConfig }
  if (-not $p) { return }
  $ui.MemTxt.Text = "Deixe memória sobrando para o jogo. Vale na próxima vez que o servidor ligar."
  PintaMemoria $ui.MemOp (LeMemoria $p) @(3, 4, 6, 8, 10, 12 | Where-Object { $_ -le $tot - 6 -or $_ -eq 3 }) 'Automático' { param($quem) try { GravaMemoria $S.srv.pasta ([int]$quem.DataContext); $S.texto = $(if ($S.vivo.servidor) { 'Memória mudada. Reinicie o servidor para valer.' } else { 'Memória do servidor mudada.' }) } catch { $S.texto = "Não consegui mudar: $($_.Exception.Message)" }; PintaConfig }
}
function MostraAba($a) {
  foreach ($p in 'Inicio', 'Mods', 'Config', 'Console') {
    $el = $ui["Pag$p"]
    if ($p -eq $a) {
      $el.Visibility = 'Visible'
      if ($anima) {
        $fo = New-Object Windows.Media.Animation.DoubleAnimation 0, 1, ([Windows.Duration][TimeSpan]::FromMilliseconds(180))
        $el.BeginAnimation([Windows.UIElement]::OpacityProperty, $fo)
        $tr = $el.RenderTransform
        if ($tr -is [Windows.Media.TranslateTransform]) {
          $so = New-Object Windows.Media.Animation.DoubleAnimation 10, 0, ([Windows.Duration][TimeSpan]::FromMilliseconds(200))
          $so.EasingFunction = New-Object Windows.Media.Animation.CubicEase
          $tr.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $so)
        }
      } else {
        $el.Opacity = 1
        if ($el.RenderTransform -is [Windows.Media.TranslateTransform]) { $el.RenderTransform.Y = 0 }
      }
    } else {
      $el.Visibility = 'Collapsed'
    }
  }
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
# lista dos programas do PC, com nome e icone, como o "Abrir com" do Windows
function MostraProgramas($depois = 'Trabalha') {
  $script:depoisDeEscolher = $depois; $ui.Programas.Visibility = 'Visible'; $ui.ProgBusca.Text = ''; $ui.ProgLista.Items.Clear(); $script:semIcone = New-Object Collections.Queue
  foreach ($p in @($S.programas | Where-Object { $_ })) {
    $i = New-Object Windows.Controls.ListBoxItem; $i.DataContext = $p; $i.ToolTip = $p.alvo; [Windows.Automation.AutomationProperties]::SetName($i, $p.nome); $i.Cursor = 'Hand'; $i.Padding = '8,6,8,6'
    $s1 = New-Object Windows.Controls.StackPanel; $s1.Orientation = 'Horizontal'; $im = New-Object Windows.Controls.Image; $im.Width = 24; $im.Height = 24; $im.Margin = '0,0,10,0'
    $tx = New-Object Windows.Controls.TextBlock; $tx.Text = $p.nome; $tx.VerticalAlignment = 'Center'; $tx.Foreground = Pincel '#E6F4FA'; $tx.FontSize = 13
    [void]$s1.Children.Add($im); [void]$s1.Children.Add($tx); $i.Content = $s1; [void]$ui.ProgLista.Items.Add($i); $script:semIcone.Enqueue(@($im, $p.alvo))
  }
  $ui.ProgVazio.Visibility = $(if ($ui.ProgLista.Items.Count) { 'Collapsed' } else { 'Visible' }); $relIcone.Start(); [void]$ui.ProgBusca.Focus()
}
# os icones entram aos poucos, para a lista abrir na hora
$relIcone = New-Object Windows.Threading.DispatcherTimer; $relIcone.Interval = [TimeSpan]::FromMilliseconds(30)
$relIcone.Add_Tick({
    foreach ($k in 1..6) {
      if (-not $script:semIcone.Count -or $ui.Programas.Visibility -ne 'Visible') { $relIcone.Stop(); return }
      $x = $script:semIcone.Dequeue()
      try { $ic = [Drawing.Icon]::ExtractAssociatedIcon($x[1]); $x[0].Source = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($ic.Handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions()); $ic.Dispose() } catch { }
    }
  })
function FiltraProgramas { $ui.ProgLista.SelectedItem = $null; $q = $ui.ProgBusca.Text.Trim(); $ui.ProgDica.Visibility = $(if ($ui.ProgBusca.Text) { 'Collapsed' } else { 'Visible' }); $n = 0; foreach ($i in $ui.ProgLista.Items) { $ve = -not $q -or $i.DataContext.nome.IndexOf($q, [StringComparison]::CurrentCultureIgnoreCase) -ge 0; $i.Visibility = $(if ($ve) { $n++; 'Visible' } else { 'Collapsed' }) }; $ui.ProgVazio.Visibility = $(if ($n) { 'Collapsed' } else { 'Visible' }) }
function GuardaPrograma($abre, $nome) {
  $ui.Programas.Visibility = 'Collapsed'
  if ($abre -match '\\(CurseForge|ATLauncher|GDLauncher)\.exe$') { $S.texto = 'Esse não abre o CobbleSpin. Escolha outro.'; return }
  $c = LeConfig; $c.abrecom = $(if ($abre -eq 'oficial') { '' } else { $abre }); $c.jeito = $(if ($abre -eq 'oficial') { 'oficial' } else { '' }); GravaConfig $c; $S.texto = "O JOGAR abre: $nome"; PintaConfig; Comeca $script:depoisDeEscolher
}
function EscolheLauncher {
  # comeca onde esta o launcher de agora; sem nenhum, na Area de Trabalho, porque o atalho tambem serve
  $d = New-Object Windows.Forms.OpenFileDialog; $d.Title = 'Escolha o programa em que você clica para abrir o Minecraft'; $d.Filter = 'Programas e atalhos|*.exe;*.lnk'
  $x = $(if (AbreCom) { AbreCom } else { $S.oficial.exe }); $d.InitialDirectory = $(if ($x) { Split-Path $x -Parent } else { [Environment]::GetFolderPath('Desktop') }); if ($x) { $d.FileName = Split-Path $x -Leaf }
  if ($d.ShowDialog() -ne 'OK') { return }
  if ($d.FileName -notlike '*.exe') { $S.texto = 'Esse atalho não leva a um programa. Escolha o .exe.'; return }
  GuardaPrograma $d.FileName ([IO.Path]::GetFileNameWithoutExtension($d.FileName))
}
$ui.AbreComEscolhe.Add_Click({ MostraProgramas }); $ui.AbreComInstala.Add_Click({ Comeca 'PoeOficial' })
$ui.AbreComPadrao.Add_Click({ $c = LeConfig; $c.abrecom = ''; $c.jeito = ''; GravaConfig $c; $S.texto = 'Automático de novo.'; PintaConfig; Comeca 'Trabalha' })
function Abre($p) { if ($p -and (Test-Path -LiteralPath $p)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $p + '"') } else { $S.texto = 'Essa pasta não existe mais.' } }
$ui.Trocar.Add_Click({ EscolhePasta }); $ui.Trocar2.Add_Click({ EscolhePasta }); $ui.AbrirSrv.Add_Click({ Abre $S.srv.pasta }); $ui.PastaJogo.Add_Click({ Abre $S.jogo.pasta }); $ui.PastaMods.Add_Click({ Abre (Join-Path $S.jogo.pasta 'mods') })
$ui.Ram.Add_Click({ $ui.AbaConfig.IsChecked = $true }); $ui.Reinicia.Add_Click({ Reiniciar }); $ui.Registro.Add_Click({ Start-Process notepad.exe ('"' + (Join-Path $Casa 'registro.txt') + '"') })
$ui.Trocando.Add_Click({ $c = LeConfig; $c.fotoparada = -not $ui.Trocando.IsChecked; GravaConfig $c; if ($c.fotoparada) { $relFoto.Stop() } else { $relFoto.Start() } })
$ui.SalvaEnd.Add_Click({ $c = LeConfig; $c.endereco = $ui.End.Text.Trim(); GravaConfig $c; $S.olha = $true; $S.texto = $(if ($c.endereco) { 'Endereço salvo' } else { 'Endereço apagado' }) })
function EnviaDoConsole { $t = $ui.Cmd.Text.Trim() -replace '^/', ''; if (-not $t -or -not $S.fim) { return }; if ($t -eq 'stop' -and -not (Pergunta 'Desligar o servidor? O mundo é salvo antes.')) { return }; $ui.Cmd.Text = ''; Comeca 'Comanda $arg' $t }
$ui.EnviaCmd.Add_Click({ EnviaDoConsole }); $ui.Cmd.Add_KeyDown({ param($quem, $e) if ($e.Key -eq 'Return') { EnviaDoConsole } })
$ui.Jogar.Add_Click({
    if ($S.entrando) { $S.cancela = $true; return }
    if ($S.via.id -eq 'nenhum' -and $S.jogo.estado -in 'instalar', 'semlauncher') { $ui.Pergunta.Visibility = 'Visible'; return }
    Comeca $(if ($S.jogo.estado -eq 'instalar') { 'Instala' } elseif ($S.jogo.multi) { 'AbreMulti' } elseif ($S.jogo.modrinth) { 'AbreModrinth' } elseif ((AbreCom) -or -not (Direto)) { 'AbreJogo' } elseif ($S.jogo.estado -eq 'entrar') { 'Entra' } else { 'AbreDireto' })
  })
$ui.PergOficial.Add_Click({ $ui.Pergunta.Visibility = 'Collapsed'; Comeca $(if ($S.jogo.estado -eq 'instalar') { 'Instala; if ($S.jogo.estado -eq "semlauncher") { $S.fim = $false; PoeOficial }' } else { 'PoeOficial' }) })
$ui.PergOutro.Add_Click({ $ui.Pergunta.Visibility = 'Collapsed'; MostraProgramas $(if ($S.jogo.estado -eq 'instalar') { 'Instala' } else { 'Trabalha' }) })
$ui.ProgBusca.Add_TextChanged({ FiltraProgramas }); $ui.ProgFecha.Add_Click({ $ui.Programas.Visibility = 'Collapsed' }); $ui.ProgArquivo.Add_Click({ EscolheLauncher })
function PegaPrograma { $i = $ui.ProgLista.SelectedItem; if ($i) { GuardaPrograma $i.DataContext.abre $i.DataContext.nome } }
$ui.ProgLista.Add_MouseLeftButtonUp({ PegaPrograma }); $ui.ProgLista.Add_KeyDown({ param($quem, $e) if ($e.Key -eq 'Return') { PegaPrograma } })
$ui.PergFecha.Add_Click({ $ui.Pergunta.Visibility = 'Collapsed' })
$ui.SaiConta.Add_Click({ if (Pergunta 'Sair da sua conta neste launcher? Para jogar de novo, é só entrar outra vez.') { SaiDaConta; $ui.Conta.Visibility = 'Collapsed'; $script:contaVista = ''; $S.texto = 'Você saiu da conta.'; Pinta } })
$ui.Ligar.Add_Click({
    try {
      if ($S.srv.estado -eq 'nenhum') { EscolhePasta; return }
      if ($script:botaoSrv -eq 'Reiniciar e atualizar') { Reiniciar; return }
      if ($S.srv.estado -eq 'semeula') { Start-Process -FilePath (Join-Path $S.srv.pasta '1 - Instalar.bat') -WorkingDirectory $S.srv.pasta; return }
      AbreServidor $S.srv.pasta; $ui.Ligar.IsEnabled = $false; $S.olha = $true; $S.texto = 'Servidor ligando. Espere o selo LIGADO.'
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
      $k = "$($S.fim)|$($S.jogo.estado)|$($S.srv.estado)|$($S.publicada)|$($S.vivo.hora.Ticks)|$($S.conta.nome)|$($S.entrando)"
      if ($k -ne $script:pintado) { $script:pintado = $k; Pinta }
      # a aba Mods acompanha o fim da conferencia e o jogo abrindo ou fechando
      $km = "$($S.fim)|$($S.jogo.estado)|$($S.jogo.pasta)|$($S.publicada)|$([bool]$S.vivo.jogo)"
      if ($km -ne $script:modsVisto) { $script:modsVisto = $km; if ($ui.AbaConfig.IsChecked -and -not $ui.End.IsKeyboardFocused) { PintaConfig }; if (-not $ui.AbaMods.IsChecked) { } elseif ($S.jogo.estado -eq 'conferindo') { $ui.ListaPac.IsEnabled = $false } else { PintaMods } }
    } catch { Anota "janela: $($_.Exception.Message) linha $($_.InvocationInfo.ScriptLineNumber)" }
  })
$w.Add_Closing({ param($quem, $e) if (-not $S.fim -and -not $S.reinicia -and -not $Retrato -and -not (Pergunta 'Ainda estou trabalhando. Fechar mesmo assim?')) { $e.Cancel = $true } })
$w.Add_ContentRendered({
    if ($Retrato) {
      $w.UpdateLayout(); $w.Dispatcher.Invoke([Action] { }, 'ApplicationIdle')
      $ui.Barra.Width = $ui.Tudo.ActualWidth
      if ($Aba -eq 'Console') { $ui.Log.ScrollToEnd() }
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
  [void](EscolheVia); $S.conta = @{ nome = 'Exemplo' }; $S.fim = $true; $S.texto = 'Tudo atualizado'; $ui.Barra.Width = 1200; $ui.Status.Text = $S.texto
  if ($Aba -like 'Amigo*') {
    $S.srv = @{ estado = 'nenhum' }; $S.vivo = @{ hora = Get-Date; responde = $true; agora = 2; max = 6; ping = 24 }
    if ($Aba -eq 'AmigoFora') { $S.vivo = @{ hora = Get-Date; responde = $false } }; $Aba = $(if ($Aba -eq 'AmigoConfig') { 'Config' } else { 'Inicio' })
  }
  PintaConta; Pinta; PintaNoticias; TrocaFoto; if ($Aba -eq 'Pergunta') { $ui.Pergunta.Visibility = 'Visible' } elseif ($Aba -eq 'Programas') { MostraProgramas; while ($script:semIcone.Count) { $w.Dispatcher.Invoke([Action] { }, 'ApplicationIdle'); Start-Sleep -Milliseconds 30 } } elseif ($Aba -ne 'Inicio') { $ui["Aba$Aba"].IsChecked = $true }
}
[void]$w.ShowDialog()
$S.para = $true
foreach ($p in $script:ps, $script:vigia) { if ($p) { try { [void]$p.BeginStop($null, $null) } catch { } } }
[Environment]::Exit(0)
