using System;
using System.IO;
using System.Text;
using System.Windows.Forms;

namespace MultiClean
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            bool selfTest = false;
            if (args != null)
            {
                foreach (string a in args)
                {
                    if (string.Equals(a, "-SelfTest", StringComparison.OrdinalIgnoreCase)) { selfTest = true; break; }
                }
            }
            if (selfTest)
            {
                EnsureConsole();
                try { return SelfTest.Run(); }
                catch (Exception ex)
                {
                    try { Console.WriteLine("SELFTEST_ERROR " + ex.Message); } catch { }
                    return 1;
                }
            }

            try { Native.SetProcessDPIAware(); } catch { }
            Native.InitCpu();
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
            return 0;
        }

        private static void EnsureConsole()
        {
            try
            {
                if (!Native.AttachConsole(Native.ATTACH_PARENT_PROCESS))
                {
                    Native.AttachConsole(-1);
                }
                try { Console.OutputEncoding = new UTF8Encoding(false); } catch { }
                try
                {
                    Stream stdout = Console.OpenStandardOutput();
                    if (stdout != null && stdout != Stream.Null)
                    {
                        StreamWriter writer = new StreamWriter(stdout, new UTF8Encoding(false));
                        writer.AutoFlush = true;
                        Console.SetOut(writer);
                        Console.SetError(writer);
                    }
                }
                catch { }
            }
            catch { }
        }
    }
}
