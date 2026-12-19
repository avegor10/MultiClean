using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Windows.Forms;

internal static class MultiCleanLauncher
{
    [STAThread]
    private static int Main(string[] args)
    {
        string scriptPath = null;
        try
        {
            byte[] scriptBytes;
            using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("MultiClean.ps1"))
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

            string baseDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MultiClean", "runtime");
            Directory.CreateDirectory(baseDir);

            // Уникальное имя для каждого запуска: предсказуемый путь заменить/подложить нельзя.
            scriptPath = Path.Combine(baseDir, "MultiClean-" + Guid.NewGuid().ToString("N") + ".ps1");
            try
            {
                WriteAndVerifyScript(scriptPath, scriptBytes);
            }
            catch (Exception ex)
            {
                MessageBox.Show("Не удалось распаковать скрипт MultiClean: " + ex.Message, "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 3;
            }

            ExtractIcon(baseDir);

            return StartPowershell(baseDir, scriptPath, args);
        }
        catch (Exception ex)
        {
            MessageBox.Show("Не удалось запустить MultiClean: " + ex.Message, "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        finally
        {
            if (scriptPath != null)
            {
                try { if (File.Exists(scriptPath)) File.Delete(scriptPath); }
                catch { /* не падаем, если временный скрипт занят или удалять не удалось */ }
            }
        }
    }

    private static void WriteAndVerifyScript(string path, byte[] data)
    {
        using (FileStream fs = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            fs.Write(data, 0, data.Length);
        }
        byte[] onDisk = File.ReadAllBytes(path);
        if (onDisk.Length != data.Length || !BytesEqual(onDisk, data))
        {
            throw new IOException("Размер или содержимое записанного скрипта не совпадают со встроенным.");
        }
    }

    private static bool BytesEqual(byte[] a, byte[] b)
    {
        if (a == null || b == null || a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }

    private static void ExtractIcon(string baseDir)
    {
        try
        {
            string iconPath = Path.Combine(baseDir, "icon.ico");
            if (File.Exists(iconPath)) return;
            Icon icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            if (icon == null) return;
            using (FileStream fs = new FileStream(iconPath, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                icon.Save(fs);
            }
            icon.Dispose();
        }
        catch { /* иконка не критична: запуск не должен ломаться */ }
    }

    private static int StartPowershell(string workDir, string scriptPath, string[] args)
    {
        string windowsDir = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        string powershell = Path.Combine(windowsDir, @"System32\WindowsPowerShell\v1.0\powershell.exe");
        if (!File.Exists(powershell))
        {
            throw new FileNotFoundException("Windows PowerShell не найден: " + powershell);
        }

        StringBuilder cmd = new StringBuilder();
        cmd.Append("-NoProfile -ExecutionPolicy Bypass -File ");
        cmd.Append(QuoteArgument(scriptPath));
        foreach (string a in args)
        {
            cmd.Append(' ');
            cmd.Append(QuoteArgument(a ?? string.Empty));
        }

        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = powershell;
        psi.Arguments = cmd.ToString();
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = workDir;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        try { psi.EnvironmentVariables["MULTICLEAN_LAUNCHER"] = Application.ExecutablePath; } catch { }

        using (Process p = new Process())
        {
            p.StartInfo = psi;

            StringBuilder stdout = new StringBuilder();
            StringBuilder stderr = new StringBuilder();
            object sync = new object();

            // Потоки читаем в фоне, чтобы не было дедлока при большом объёме вывода.
            Thread outThread = new Thread(delegate() { ReadToEnd(p.StandardOutput, stdout, sync); });
            Thread errThread = new Thread(delegate() { ReadToEnd(p.StandardError, stderr, sync); });
            outThread.IsBackground = true;
            errThread.IsBackground = true;

            if (!p.Start())
            {
                throw new Exception("Не удалось запустить PowerShell.");
            }
            errThread.Start();
            outThread.Start();

            p.WaitForExit();
            int exitCode = p.ExitCode;

            // Даём читающим потокам закончить чтение с ограничением по времени.
            outThread.Join(3000);
            errThread.Join(3000);

            if (exitCode != 0)
            {
                string err = null, outp = null;
                lock (sync) { err = stderr.ToString(); outp = stdout.ToString(); }
                SaveErrorLog(exitCode, outp, err);
                string tail = GetTail(err, 1500);
                if (string.IsNullOrEmpty(tail)) tail = GetTail(outp, 1000);
                if (string.IsNullOrEmpty(tail)) tail = "(нет вывода)";
                MessageBox.Show(
                    "MultiClean завершился с ошибкой (код " + exitCode + ").\n\n" + tail +
                    "\n\nПодробности в %LOCALAPPDATA%\\MultiClean\\logs\\launcher-error.log",
                    "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }

            return exitCode;
        }
    }

    private static void ReadToEnd(StreamReader reader, StringBuilder sb, object sync)
    {
        try
        {
            string line;
            while ((line = reader.ReadLine()) != null)
            {
                lock (sync) { sb.AppendLine(line); }
            }
        }
        catch { }
        finally { try { reader.Close(); } catch { } }
    }

    private static string GetTail(string text, int maxChars)
    {
        if (string.IsNullOrEmpty(text)) return string.Empty;
        text = text.Trim();
        if (text.Length <= maxChars) return text;
        return "…" + text.Substring(text.Length - maxChars);
    }

    private static void SaveErrorLog(int exitCode, string stdout, string stderr)
    {
        try
        {
            string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MultiClean", "logs");
            Directory.CreateDirectory(dir);
            string file = Path.Combine(dir, "launcher-error.log");
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("=== " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " | exit code " + exitCode + " ===");
            if (!string.IsNullOrEmpty(stdout)) sb.AppendLine("[stdout]" + Environment.NewLine + stdout.Trim());
            if (!string.IsNullOrEmpty(stderr)) sb.AppendLine("[stderr]" + Environment.NewLine + stderr.Trim());
            File.AppendAllText(file, sb.ToString(), Encoding.UTF8);
        }
        catch { }
    }

    // Экранирование аргумента по правилам CommandLineToArgvW:
    // при пробелах/спецсимволах оборачивается в кавычки, обратные слэши перед кавычкой удваиваются.
    private static string QuoteArgument(string arg)
    {
        if (string.IsNullOrEmpty(arg)) return "\"\"";
        bool needQuotes = false;
        for (int i = 0; i < arg.Length; i++)
        {
            char c = arg[i];
            if (c == ' ' || c == '\t' || c == '\n' || c == '\v' || c == '"')
            {
                needQuotes = true;
                break;
            }
        }
        if (!needQuotes) return arg;

        StringBuilder sb = new StringBuilder();
        sb.Append('"');
        int backslashes = 0;
        for (int i = 0; i < arg.Length; i++)
        {
            char c = arg[i];
            if (c == '\\')
            {
                backslashes++;
            }
            else if (c == '"')
            {
                sb.Append('\\', backslashes * 2 + 1);
                sb.Append('"');
                backslashes = 0;
            }
            else
            {
                if (backslashes > 0) { sb.Append('\\', backslashes); backslashes = 0; }
                sb.Append(c);
            }
        }
        if (backslashes > 0) sb.Append('\\', backslashes * 2);
        sb.Append('"');
        return sb.ToString();
    }
}