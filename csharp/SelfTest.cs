using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading;

namespace MultiClean
{
    public static class SelfTest
    {
        private static string Num(double value)
        {
            return Convert.ToString(value, CultureInfo.InvariantCulture);
        }

        public static int Run()
        {
            HealthData h = SystemHealth.GetHealthData();
            Console.WriteLine("Health: score=" + h.Score + " status=" + h.Status);
            string cpuLoad = h.CpuLoad.HasValue ? Convert.ToString(h.CpuLoad.Value, CultureInfo.InvariantCulture) : "";
            Console.WriteLine("OS=" + h.OsName + " build=" + h.OsBuild + " | CPU=" + h.CpuName +
                " (" + h.CpuCores + "c/" + h.CpuThreads + "t) load=" + cpuLoad + "% | RAM=" +
                Num(h.RamUsed) + "/" + Num(h.RamTotal) + " GB (" + h.RamPct + "%)");
            Console.WriteLine("Disk free=" + Num(Math.Round(h.DiskFree / 1073741824.0, 2)) + " GB (" +
                h.DiskFreePct + "%) model=" + h.DiskModel + " | GPU=" + h.GpuNames);
            Console.WriteLine("Defender=" + (h.Defender.HasValue ? (h.Defender.Value ? "True" : "False") : "") +
                " Firewall=" + (h.Firewall.HasValue ? (h.Firewall.Value ? "True" : "False") : "") +
                " PendingReboot=" + (h.PendingReboot ? "True" : "False") +
                " WindowsOld=" + (h.WindowsOld ? "True" : "False") + " Net=" + h.Network);
            Console.WriteLine("Uptime=" + h.UptimeText + " | LastUpdate=" + h.LastUpdate);

            CleanupCategory browserDef = CleanupEngine.Categories.FirstOrDefault(c => c.Key == "BrowserCaches");
            long browserSize = 0;
            if (browserDef != null) browserSize = CleanupEngine.MeasureCategory(browserDef).Bytes;
            Console.WriteLine("BrowserCache=" + SystemHealth.FormatBytes(browserSize));

            string sb = Path.Combine(Path.GetTempPath(), "MultiCleanSelfTest_" + Process.GetCurrentProcess().Id);
            Directory.CreateDirectory(sb);
            string oldFile = Path.Combine(sb, "old.tmp");
            string newFile = Path.Combine(sb, "new.tmp");
            File.WriteAllText(oldFile, "old");
            File.WriteAllText(newFile, "new");
            File.SetLastWriteTime(oldFile, DateTime.Now.AddDays(-2));
            ClearResult r = CleanupEngine.ClearOldInDir(sb, DateTime.Now.AddHours(-12));
            bool pass = (r.Ok == 1) && !File.Exists(oldFile) && File.Exists(newFile);
            try { Directory.Delete(sb, true); } catch { }
            Console.WriteLine("SELFTEST_CLEAN Ok=" + r.Ok + " Fail=" + r.Fail + " Bytes=" + r.Bytes +
                " Pass=" + (pass ? "True" : "False"));

            string sd = Path.Combine(Path.GetTempPath(), "MultiCleanSelfTestDisk_" + Process.GetCurrentProcess().Id);
            try
            {
                Directory.CreateDirectory(Path.Combine(sd, "sub"));
                File.WriteAllBytes(Path.Combine(sd, "sub", "a.bin"), new byte[100]);
                File.WriteAllBytes(Path.Combine(sd, "b.bin"), new byte[50]);
                DiskScanResult dr = DiskAnalyzer.ScanFolder(sd, CancellationToken.None, null);
                bool diskPass = dr.TotalSize == 150 && dr.Folders.Count == 1 && dr.Folders[0].Size == 100 &&
                    dr.Files.Count == 1 && dr.Files[0].Size == 50 && dr.FilesScanned == 2;
                Console.WriteLine("SELFTEST_DISK Total=" + dr.TotalSize + " Folders=" + dr.Folders.Count +
                    " Files=" + dr.Files.Count + " Pass=" + (diskPass ? "True" : "False"));
            }
            catch (Exception ex)
            {
                Console.WriteLine("SELFTEST_DISK Pass=False Error=" + ex.Message);
            }
            finally
            {
                try { Directory.Delete(sd, true); } catch { }
            }
            return 0;
        }
    }
}
