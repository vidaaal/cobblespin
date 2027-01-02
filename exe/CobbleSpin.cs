// O arquivo que as pessoas baixam. Baixa o launcher na primeira vez, confere e abre.
// O launcher se atualiza sozinho: este aqui quase nunca precisa mudar. Montar: exe/monta.sh
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("CobbleSpin")]
[assembly: AssemblyProduct("CobbleSpin")]
[assembly: AssemblyDescription("Abre o launcher do CobbleSpin")]
[assembly: AssemblyVersion("1.0.0.0")]

static class Programa {
  const string Lista = "https://raw.githubusercontent.com/vidaaal/cobblespin/main/publicado/manifesto.json";

  // /casa "pasta" e /naoabre sao para testes: outra pasta, e sem abrir o launcher
  [STAThread]
  static int Main(string[] a) {
    string casa = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CobbleSpin"); bool abre = true;
    for (int i = 0; i < a.Length; i++) { if (a[i] == "/casa" && i + 1 < a.Length) casa = a[++i]; else if (a[i] == "/naoabre") abre = false; }
    Application.EnableVisualStyles();
    string f = Path.Combine(casa, "atualizador.ps1");
    if (!File.Exists(f)) {
      string erro = abre ? ComJanela(casa, f) : Baixa(casa, f);
      if (erro != null) {
        if (!abre) { Console.Error.WriteLine(erro); return 1; }
        MessageBox.Show("Não consegui baixar o CobbleSpin. Confira a internet e abra de novo.\n\n" + erro, "CobbleSpin", MessageBoxButtons.OK, MessageBoxIcon.Warning); return 1;
      }
    }
    if (!abre) return 0;
    try {
      var p = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"), "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + f + "\"");
      p.UseShellExecute = false; p.CreateNoWindow = true; p.WorkingDirectory = casa; Process.Start(p); return 0;
    } catch (Exception e) { MessageBox.Show("Não consegui abrir o CobbleSpin.\n\n" + e.Message, "CobbleSpin", MessageBoxButtons.OK, MessageBoxIcon.Warning); return 1; }
  }

  // devolve o erro, ou null se deu certo. So usa o arquivo que bate com a lista publicada
  static string Baixa(string casa, string f) {
    try {
      ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072; // TLS 1.2
      Directory.CreateDirectory(casa); byte[] b;
      using (var w = new WebClient()) {
        w.Encoding = System.Text.Encoding.UTF8; string m = w.DownloadString(Lista);
        var x = Regex.Match(m, "\"programa\"\\s*:\\s*\\{(.*?)\\}", RegexOptions.Singleline).Groups[1].Value;
        string url = Regex.Match(x, "\"url\"\\s*:\\s*\"(https://[^\"]+)\"").Groups[1].Value, certo = Regex.Match(x, "\"sha512\"\\s*:\\s*\"([0-9a-f]{128})\"").Groups[1].Value;
        if (url == "" || certo == "") return "A lista de versões veio estragada.";
        b = w.DownloadData(url);
        using (var h = SHA512.Create()) if (BitConverter.ToString(h.ComputeHash(b)).Replace("-", "").ToLowerInvariant() != certo) return "O arquivo baixado veio estragado.";
      }
      File.WriteAllBytes(f + ".tmp", b); if (File.Exists(f)) File.Delete(f); File.Move(f + ".tmp", f); return null;
    } catch (Exception e) { return e.Message; }
  }

  static string ComJanela(string casa, string f) {
    string erro = null;
    using (var j = Janela()) {
      j.Shown += delegate {
        var t = new Thread(delegate () { erro = Baixa(casa, f); j.BeginInvoke((MethodInvoker)j.Close); }); t.IsBackground = true; t.Start();
      };
      Application.Run(j);
    }
    return erro;
  }

  static Form Janela() {
    var j = new Form { Text = "CobbleSpin", FormBorderStyle = FormBorderStyle.None, StartPosition = FormStartPosition.CenterScreen, BackColor = Color.FromArgb(11, 24, 35), ClientSize = new Size(440, 210), Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath) };
    var logo = new PictureBox { Image = Image.FromStream(Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.png")), SizeMode = PictureBoxSizeMode.Zoom, Bounds = new Rectangle(60, 28, 320, 104) };
    var txt = new Label { Text = "Baixando o launcher...", ForeColor = Color.FromArgb(169, 210, 227), Font = new Font("Segoe UI", 10f), TextAlign = ContentAlignment.MiddleCenter, Bounds = new Rectangle(0, 142, 440, 24) };
    var bar = new ProgressBar { Style = ProgressBarStyle.Marquee, MarqueeAnimationSpeed = 25, Bounds = new Rectangle(60, 174, 320, 6) };
    j.Controls.AddRange(new Control[] { logo, txt, bar }); return j;
  }
}
