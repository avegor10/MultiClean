using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Forms;

internal static class MultiCleanLauncher
{
    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            byte[] scriptBytes;
            using (Stream stream = asm.GetManifestResourceStream("MultiClean.ps1"))
            {
                if (stream == null)
                {
                    MessageBox.Show("Встроенный скрипт MultiClean не найден.", "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return 2;
                }
                using (MemoryStream ms = new MemoryStream())
                {
                    stream.CopyTo(ms);
                    scriptBytes = ms.ToArray();
                }
            }

            string hash;
            using (SHA256 sha = SHA256.Create())
            {
                byte[] h = sha.ComputeHash(scriptBytes);
                StringBuilder sb = new StringBuilder();
                for (int i = 0; i < 8; i++) sb.Append(h[i].ToString("x2"));
                hash = sb.ToString();
            }

            string baseDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MultiClean", "runtime");
            Directory.CreateDirectory(baseDir);
            string scriptPath = Path.Combine(baseDir, "MultiClean-" + hash + ".ps1");
            if (!File.Exists(scriptPath))
            {
                File.WriteAllBytes(scriptPath, scriptBytes);
            }

            try
            {
                string iconPath = Path.Combine(baseDir, "icon.ico");
                if (!File.Exists(iconPath))
                {
                    Icon icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                    if (icon != null)
                    {
                        using (FileStream fs = File.Create(iconPath)) { icon.Save(fs); }
                        icon.Dispose();
                    }
                }
            }
            catch { }

            string windowsDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            string powershell = Path.Combine(windowsDir, @"System32\WindowsPowerShell\v1.0\powershell.exe");
            string arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + scriptPath + "\"";
            foreach (string arg in args)
            {
                arguments += " " + arg;
            }

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = powershell;
            psi.Arguments = arguments;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = baseDir;
            Process p = Process.Start(psi);
            if (p == null)
            {
                MessageBox.Show("Не удалось запустить PowerShell.", "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 3;
            }
            p.WaitForExit();
            return p.ExitCode;
        }
        catch (Exception ex)
        {
            MessageBox.Show("Не удалось запустить MultiClean: " + ex.Message, "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
