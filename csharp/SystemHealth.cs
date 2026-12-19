using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Reflection;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace MultiClean
{
    public static class SystemHealth
    {
        private const double KB = 1024.0;
        private const double MB = 1024.0 * 1024.0;
        private const double GB = 1024.0 * 1024.0 * 1024.0;

        private static readonly object StaticLock = new object();
        private static HealthStaticInfo _staticCache;
        private static DateTime _staticAt = DateTime.MinValue;

        public static string FormatBytes(double b)
        {
            if (double.IsNaN(b) || double.IsInfinity(b) || b < 0) b = 0;
            if (b >= GB) return (b / GB).ToString("N2") + " ГБ";
            if (b >= MB)
            {
                if (b < 100 * MB) return (b / MB).ToString("N1") + " МБ";
                if (Math.Round(b / MB, 0) >= 1024) return (b / GB).ToString("N2") + " ГБ";
                return (b / MB).ToString("N0") + " МБ";
            }
            if (b >= KB)
            {
                if (Math.Round(b / KB, 0) >= 1024) return (b / MB).ToString("N1") + " МБ";
                return (b / KB).ToString("N0") + " КБ";
            }
            if (Math.Round(b, 0) >= 1024) return (b / KB).ToString("N0") + " КБ";
            return ((int)Math.Round(b, 0)).ToString() + " Б";
        }

        public static string GetSystemDriveRoot()
        {
            string sys = "C:";
            try
            {
                string env = Environment.GetEnvironmentVariable("SystemDrive");
                if (!string.IsNullOrWhiteSpace(env)) sys = env.Trim();
            }
            catch { }
            sys = sys.TrimEnd('\\');
            if (!Regex.IsMatch(sys, "^[A-Za-z]:$"))
            {
                if (sys.Length >= 1) sys = sys.Substring(0, 1) + ":";
                else sys = "C:";
            }
            return sys;
        }

        public static DriveStats GetDriveStats()
        {
            DriveStats res = new DriveStats();
            string letter = "C";
            try
            {
                string sys = GetSystemDriveRoot();
                if (sys.Length >= 1) letter = sys.Substring(0, 1);
            }
            catch { }
            try
            {
                DriveInfo d = new DriveInfo(letter);
                res.Total = d.TotalSize;
                res.Free = d.AvailableFreeSpace;
            }
            catch
            {
                try
                {
                    DriveInfo[] all = DriveInfo.GetDrives();
                    foreach (DriveInfo d in all)
                    {
                        if (d.Name.StartsWith(letter, StringComparison.OrdinalIgnoreCase))
                        {
                            res.Total = d.TotalSize;
                            res.Free = d.AvailableFreeSpace;
                            break;
                        }
                    }
                }
                catch { }
            }
            return res;
        }

        public static OsInfo GetOsInfo()
        {
            string name = "Windows";
            string build = "";
            try
            {
                using (RegistryKey reg = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
                {
                    if (reg != null)
                    {
                        string prod = reg.GetValue("ProductName") as string;
                        if (!string.IsNullOrWhiteSpace(prod)) name = prod.Trim();
                        int buildNum = 0;
                        string cbn = reg.GetValue("CurrentBuildNumber") as string;
                        if (!string.IsNullOrWhiteSpace(cbn)) int.TryParse(cbn.Trim(), out buildNum);
                        if (buildNum <= 0)
                        {
                            string cb = reg.GetValue("CurrentBuild") as string;
                            if (!string.IsNullOrWhiteSpace(cb)) int.TryParse(cb.Trim(), out buildNum);
                        }
                        if (buildNum <= 0)
                        {
                            try { buildNum = Environment.OSVersion.Version.Build; } catch { buildNum = 0; }
                        }
                        if (buildNum >= 22000 && name.IndexOf("Windows 10", StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            name = Regex.Replace(name, "Windows 10", "Windows 11", RegexOptions.IgnoreCase);
                        }
                        int ubr = 0;
                        object ubrObj = reg.GetValue("UBR");
                        if (ubrObj != null && ubrObj != DBNull.Value) int.TryParse(Convert.ToString(ubrObj).Trim(), out ubr);
                        if (buildNum > 0) build = buildNum + "." + ubr;
                    }
                }
            }
            catch { }
            if (string.IsNullOrWhiteSpace(name)) name = "Windows";
            return new OsInfo { Name = name, Build = build };
        }

        public static string GetCpuName()
        {
            try
            {
                object v = Registry.GetValue(@"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString", null);
                if (v != null)
                {
                    string s = Regex.Replace(Convert.ToString(v), @"\s+", " ").Trim();
                    if (s.Length > 0) return s;
                }
            }
            catch { }
            return "Неизвестно";
        }

        public static string GetGpuNames()
        {
            try
            {
                List<string> names = new List<string>();
                using (RegistryKey baseKey = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"))
                {
                    if (baseKey != null)
                    {
                        foreach (string sub in baseKey.GetSubKeyNames())
                        {
                            try
                            {
                                using (RegistryKey k = baseKey.OpenSubKey(sub))
                                {
                                    if (k == null) continue;
                                    string d = k.GetValue("DriverDesc") as string;
                                    if (!string.IsNullOrWhiteSpace(d) && !names.Contains(d)) names.Add(d);
                                }
                            }
                            catch { }
                        }
                    }
                }
                if (names.Count > 0) return string.Join(" / ", names.ToArray());
            }
            catch { }
            return "Неизвестно";
        }

        public static MemoryInfo GetMemoryInfo()
        {
            double total = 0, used = 0;
            try
            {
                double[] arr = Native.GetMemoryGB();
                if (arr != null && arr.Length >= 2)
                {
                    total = arr[0];
                    used = arr[1];
                }
            }
            catch { }
            if (total <= 0)
            {
                try
                {
                    using (ManagementObjectSearcher searcher = new ManagementObjectSearcher("SELECT TotalVisibleMemorySize, FreePhysicalMemory FROM Win32_OperatingSystem"))
                    {
                        searcher.Options.Timeout = TimeSpan.FromSeconds(4);
                        searcher.Options.ReturnImmediately = true;
                        foreach (ManagementObject mo in searcher.Get())
                        {
                            try
                            {
                                double tv = Convert.ToDouble(mo["TotalVisibleMemorySize"]);
                                double fp = Convert.ToDouble(mo["FreePhysicalMemory"]);
                                total = tv / 1048576.0;
                                used = (tv - fp) / 1048576.0;
                            }
                            catch { }
                            break;
                        }
                    }
                }
                catch { }
            }
            int pct = 0;
            if (total > 0) pct = (int)Math.Round(used / total * 100);
            return new MemoryInfo
            {
                Total = Math.Round(total, 1),
                Used = Math.Round(used, 1),
                Pct = pct
            };
        }

        public static UptimeInfo GetUptimeInfo()
        {
            long sec = 0;
            try { sec = Native.GetUptimeSeconds(); } catch { }
            if (sec <= 0)
            {
                try
                {
                    using (ManagementObjectSearcher searcher = new ManagementObjectSearcher("SELECT LastBootUpTime FROM Win32_OperatingSystem"))
                    {
                        searcher.Options.Timeout = TimeSpan.FromSeconds(4);
                        searcher.Options.ReturnImmediately = true;
                        foreach (ManagementObject mo in searcher.Get())
                        {
                            try
                            {
                                string raw = Convert.ToString(mo["LastBootUpTime"]);
                                DateTime boot = ManagementDateTimeConverter.ToDateTime(raw);
                                TimeSpan up = DateTime.Now - boot;
                                sec = (long)up.TotalSeconds;
                            }
                            catch { }
                            break;
                        }
                    }
                }
                catch { sec = 0; }
            }
            TimeSpan t = TimeSpan.FromSeconds(sec);
            string text;
            if (t.Days > 0) text = t.Days + " д " + t.Hours + " ч";
            else if (t.Hours > 0) text = t.Hours + " ч " + t.Minutes + " мин";
            else text = t.Minutes + " мин";
            return new UptimeInfo { Seconds = sec, Text = text, Days = t.Days };
        }

        public static string GetNetworkSummary()
        {
            try
            {
                NetworkInterface[] all = NetworkInterface.GetAllNetworkInterfaces();
                NetworkInterface bestNic = null;
                string bestIp = "";
                double bestSpeed = 0;
                int bestScore = int.MinValue;
                Regex virtualRegex = new Regex(
                    "Virtual|Hyper-V|VMware|VirtualBox|TAP-|TAP |TUN|VPN|Loopback|Pseudo|WAN Miniport|Bluetooth|Npcap|Kaspersky|ZeroTier|Tailscale|Hamachi",
                    RegexOptions.IgnoreCase);
                foreach (NetworkInterface nic in all)
                {
                    try
                    {
                        if (nic.OperationalStatus != OperationalStatus.Up) continue;
                        NetworkInterfaceType type = nic.NetworkInterfaceType;
                        if (type == NetworkInterfaceType.Loopback || type == NetworkInterfaceType.Tunnel) continue;
                        IPInterfaceProperties props = nic.GetIPProperties();
                        string ip = "";
                        foreach (UnicastIPAddressInformation ua in props.UnicastAddresses)
                        {
                            try
                            {
                                if (ua.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                                string s = ua.Address.ToString();
                                if (s.StartsWith("169.254.") || s.StartsWith("127.")) continue;
                                ip = s;
                                break;
                            }
                            catch { }
                        }
                        if (ip.Length == 0) continue;
                        bool hasGw = false;
                        foreach (GatewayIPAddressInformation gw in props.GatewayAddresses)
                        {
                            try
                            {
                                if (gw.Address.AddressFamily == AddressFamily.InterNetwork && !gw.Address.Equals(IPAddress.Any))
                                {
                                    hasGw = true;
                                    break;
                                }
                            }
                            catch { }
                        }
                        bool hasDns = false;
                        foreach (IPAddress dns in props.DnsAddresses)
                        {
                            try
                            {
                                if (dns.AddressFamily == AddressFamily.InterNetwork) { hasDns = true; break; }
                            }
                            catch { }
                        }
                        string desc = "";
                        try { desc = nic.Description ?? ""; } catch { }
                        bool isVirtual = virtualRegex.IsMatch(desc);
                        int score = 0;
                        if (hasGw) score += 100;
                        if (hasDns) score += 10;
                        if (type == NetworkInterfaceType.Ethernet || type == NetworkInterfaceType.Wireless80211) score += 20;
                        if (isVirtual) score -= 80;
                        double speed = 0;
                        try { speed = (double)nic.Speed; } catch { }
                        if (speed > 0 && speed < 1e15) score += (int)Math.Min(5.0, speed / 1e9);
                        if (score > bestScore)
                        {
                            bestScore = score;
                            bestNic = nic;
                            bestIp = ip;
                            bestSpeed = speed;
                        }
                    }
                    catch { }
                }
                if (bestNic != null)
                {
                    int mbps = 0;
                    if (bestSpeed > 0 && bestSpeed < 1e15) mbps = (int)Math.Round(bestSpeed / 1000000.0);
                    string name = "";
                    try { name = bestNic.Name ?? ""; } catch { }
                    if (string.IsNullOrWhiteSpace(name)) { try { name = bestNic.Description ?? ""; } catch { } }
                    if (string.IsNullOrWhiteSpace(name)) name = "Сеть";
                    if (bestNic.NetworkInterfaceType == NetworkInterfaceType.Wireless80211) name = "Wi-Fi";
                    else if (bestNic.NetworkInterfaceType == NetworkInterfaceType.Ethernet) name = "Ethernet";
                    string sp = mbps > 0 ? " • " + mbps + " Мбит/с" : "";
                    return name + " • " + bestIp + sp;
                }
            }
            catch { }
            return "Нет активных подключений";
        }

        public static List<string> GetTopProcesses()
        {
            List<string> rows = new List<string>();
            try
            {
                Process[] list = Process.GetProcesses();
                List<KeyValuePair<Process, long>> pairs = new List<KeyValuePair<Process, long>>();
                foreach (Process p in list)
                {
                    try { pairs.Add(new KeyValuePair<Process, long>(p, p.WorkingSet64)); }
                    catch { try { p.Dispose(); } catch { } }
                }
                pairs.Sort(delegate (KeyValuePair<Process, long> a, KeyValuePair<Process, long> b) { return b.Value.CompareTo(a.Value); });
                for (int i = 0; i < pairs.Count && i < 5; i++)
                {
                    Process p = pairs[i].Key;
                    try
                    {
                        long mb = (long)Math.Round(pairs[i].Value / MB);
                        rows.Add(p.ProcessName + " — " + mb + " МБ");
                    }
                    catch { }
                }
                foreach (KeyValuePair<Process, long> kv in pairs)
                {
                    try { kv.Key.Dispose(); } catch { }
                }
            }
            catch { }
            return rows;
        }

        private static int ToInt(object value, int fallback)
        {
            try
            {
                if (value == null || value == DBNull.Value) return fallback;
                return Convert.ToInt32(value, CultureInfo.InvariantCulture);
            }
            catch { return fallback; }
        }

        private static string ToStr(object value)
        {
            try { return value == null || value == DBNull.Value ? "" : Convert.ToString(value); }
            catch { return ""; }
        }

        public static SystemDiskInfo GetSystemDiskInfo()
        {
            SystemDiskInfo res = new SystemDiskInfo { Model = "", Media = "" };
            string sys = GetSystemDriveRoot();
            string driveId = "";
            try
            {
                bool hasLogical = false;
                using (ManagementObjectSearcher s1 = new ManagementObjectSearcher("SELECT DeviceID, Size FROM Win32_LogicalDisk WHERE DeviceID='" + sys.Replace("'", "\\'") + "'"))
                {
                    s1.Options.Timeout = TimeSpan.FromSeconds(4);
                    s1.Options.ReturnImmediately = true;
                    foreach (ManagementObject ld in s1.Get()) { hasLogical = true; break; }
                }
                if (hasLogical)
                {
                    string partId = "";
                    try
                    {
                        using (ManagementObjectSearcher s2 = new ManagementObjectSearcher("SELECT Antecedent, Dependent FROM Win32_LogicalDiskToPartition"))
                        {
                            s2.Options.Timeout = TimeSpan.FromSeconds(4);
                            s2.Options.ReturnImmediately = true;
                            foreach (ManagementObject rel in s2.Get())
                            {
                                try
                                {
                                    ManagementObject dep = rel["Dependent"] as ManagementObject;
                                    if (dep != null && ToStr(dep["DeviceID"]) == sys)
                                    {
                                        ManagementObject ant = rel["Antecedent"] as ManagementObject;
                                        if (ant != null) partId = ToStr(ant["DeviceID"]);
                                        break;
                                    }
                                }
                                catch { }
                            }
                        }
                    }
                    catch { }
                    if (partId.Length > 0)
                    {
                        try
                        {
                            using (ManagementObjectSearcher s3 = new ManagementObjectSearcher("SELECT Antecedent, Dependent FROM Win32_DiskDriveToDiskPartition"))
                            {
                                s3.Options.Timeout = TimeSpan.FromSeconds(4);
                                s3.Options.ReturnImmediately = true;
                                foreach (ManagementObject rel2 in s3.Get())
                                {
                                    try
                                    {
                                        ManagementObject dep = rel2["Dependent"] as ManagementObject;
                                        if (dep != null && ToStr(dep["DeviceID"]) == partId)
                                        {
                                            ManagementObject ant = rel2["Antecedent"] as ManagementObject;
                                            if (ant != null) driveId = ToStr(ant["DeviceID"]);
                                            break;
                                        }
                                    }
                                    catch { }
                                }
                            }
                        }
                        catch { }
                    }
                    if (driveId.Length > 0)
                    {
                        using (ManagementObjectSearcher s4 = new ManagementObjectSearcher("SELECT Model, MediaType FROM Win32_DiskDrive WHERE DeviceID='" + driveId.Replace("'", "\\'") + "'"))
                        {
                            s4.Options.Timeout = TimeSpan.FromSeconds(4);
                            s4.Options.ReturnImmediately = true;
                            foreach (ManagementObject dd in s4.Get())
                            {
                                res.Model = ToStr(dd["Model"]);
                                res.Media = ToStr(dd["MediaType"]);
                                break;
                            }
                        }
                    }
                }
            }
            catch { }
            if (res.Model.Length == 0 && res.Media.Length == 0)
            {
                try
                {
                    using (ManagementObjectSearcher searcher = new ManagementObjectSearcher("SELECT Model, MediaType, Size FROM Win32_DiskDrive"))
                    {
                        searcher.Options.Timeout = TimeSpan.FromSeconds(4);
                        searcher.Options.ReturnImmediately = true;
                        long bestSize = -1;
                        foreach (ManagementObject dd in searcher.Get())
                        {
                            long size = -1;
                            try { if (dd["Size"] != null && dd["Size"] != DBNull.Value) size = Convert.ToInt64(dd["Size"]); } catch { }
                            if (size > bestSize)
                            {
                                bestSize = size;
                                res.Model = ToStr(dd["Model"]);
                                res.Media = ToStr(dd["MediaType"]);
                            }
                        }
                    }
                }
                catch { }
            }
            return res;
        }

        private static bool? TryGetDefender()
        {
            bool? defender = null;
            try
            {
                ManagementScope scope = new ManagementScope(@"root\Microsoft\Windows\Defender");
                scope.Connect();
                using (ManagementObjectSearcher searcher = new ManagementObjectSearcher(scope, new ObjectQuery("SELECT RealTimeProtectionEnabled FROM MSFT_MpComputerStatus")))
                {
                    searcher.Options.Timeout = TimeSpan.FromSeconds(4);
                    searcher.Options.ReturnImmediately = true;
                    foreach (ManagementObject mo in searcher.Get())
                    {
                        try
                        {
                            object v = mo["RealTimeProtectionEnabled"];
                            if (v != null && v != DBNull.Value) defender = Convert.ToBoolean(v);
                        }
                        catch { }
                        break;
                    }
                }
            }
            catch { }
            if (defender != true)
            {
                try
                {
                    ManagementScope scope = new ManagementScope(@"root\SecurityCenter2");
                    scope.Connect();
                    using (ManagementObjectSearcher searcher = new ManagementObjectSearcher(scope, new ObjectQuery("SELECT productState, displayName FROM AntiVirusProduct")))
                    {
                        searcher.Options.Timeout = TimeSpan.FromSeconds(3);
                        searcher.Options.ReturnImmediately = true;
                        foreach (ManagementObject av in searcher.Get())
                        {
                            try
                            {
                                int state = ToInt(av["productState"], 0);
                                if ((state & 0x1000) == 0) continue;
                                string dn = ToStr(av["displayName"]);
                                if (defender == false && Regex.IsMatch(dn, "Windows Defender|Microsoft Defender", RegexOptions.IgnoreCase)) continue;
                                defender = true;
                                break;
                            }
                            catch { }
                        }
                    }
                }
                catch { }
            }
            return defender;
        }

        private static bool? TryGetFirewall()
        {
            try
            {
                Type t = Type.GetTypeFromProgID("HNetCfg.FwPolicy2");
                if (t == null) return null;
                object pol = Activator.CreateInstance(t);
                if (pol == null) return null;
                object curObj = t.InvokeMember("CurrentProfileTypes", BindingFlags.GetProperty, null, pol, null);
                int current = Convert.ToInt32(curObj, CultureInfo.InvariantCulture);
                if (current <= 0) return null;
                bool any = false;
                foreach (int bit in new int[] { 1, 2, 4 })
                {
                    if ((current & bit) == 0) continue;
                    any = true;
                    object enObj = t.InvokeMember("FirewallEnabled", BindingFlags.GetProperty, null, pol, new object[] { bit });
                    if (!Convert.ToBoolean(enObj, CultureInfo.InvariantCulture)) return false;
                }
                return any ? (bool?)true : null;
            }
            catch { return null; }
        }

        private static bool IsPendingReboot()
        {
            bool pending = false;
            try
            {
                string[] keys = new string[]
                {
                    @"SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending",
                    @"SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootInProgress",
                    @"SOFTWARE\Microsoft\Windows\WindowsUpdate\Auto Update\RebootRequired",
                    @"SOFTWARE\Microsoft\Windows\WindowsUpdate\Auto Update\PostRebootReporting"
                };
                foreach (string k in keys)
                {
                    if (pending) break;
                    using (RegistryKey rk = Registry.LocalMachine.OpenSubKey(k))
                    {
                        if (rk != null) pending = true;
                    }
                }
                if (!pending)
                {
                    try
                    {
                        using (RegistryKey sm = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\Session Manager"))
                        {
                            if (sm != null)
                            {
                                object pfro = sm.GetValue("PendingFileRenameOperations");
                                string[] arr = pfro as string[];
                                if (arr != null)
                                {
                                    foreach (string x in arr)
                                    {
                                        if (!string.IsNullOrEmpty(x)) { pending = true; break; }
                                    }
                                }
                                else if (pfro != null && pfro != DBNull.Value)
                                {
                                    pending = true;
                                }
                            }
                        }
                    }
                    catch { }
                }
                if (!pending)
                {
                    try
                    {
                        using (RegistryKey au = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update"))
                        {
                            if (au != null)
                            {
                                object uev = au.GetValue("UpdateExeVolatile");
                                if (uev != null && uev != DBNull.Value)
                                {
                                    int n;
                                    if (int.TryParse(Convert.ToString(uev), out n) && n != 0) pending = true;
                                }
                            }
                        }
                    }
                    catch { }
                }
            }
            catch { }
            return pending;
        }

        public static HealthStaticInfo GetHealthStaticInfo()
        {
            lock (StaticLock)
            {
                if (_staticCache != null && (DateTime.Now - _staticAt).TotalMinutes < 10) return _staticCache;
            }
            OsInfo os = GetOsInfo();
            string cpuName = GetCpuName();
            int cpuCores = 0, cpuThreads = 0, cpuSpeed = 0;
            try
            {
                using (ManagementObjectSearcher searcher = new ManagementObjectSearcher("SELECT NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed FROM Win32_Processor"))
                {
                    searcher.Options.Timeout = TimeSpan.FromSeconds(4);
                    searcher.Options.ReturnImmediately = true;
                    foreach (ManagementObject mo in searcher.Get())
                    {
                        try { cpuCores += ToInt(mo["NumberOfCores"], 0); } catch { }
                        try { cpuThreads += ToInt(mo["NumberOfLogicalProcessors"], 0); } catch { }
                        try
                        {
                            int sp = ToInt(mo["MaxClockSpeed"], 0);
                            if (sp > cpuSpeed) cpuSpeed = sp;
                        }
                        catch { }
                    }
                }
            }
            catch { }
            if (cpuThreads <= 0)
            {
                try { cpuThreads = Environment.ProcessorCount; } catch { cpuThreads = 0; }
            }
            if (cpuCores <= 0 && cpuThreads > 0)
            {
                cpuCores = (int)Math.Max(1, Math.Ceiling(cpuThreads / 2.0));
            }
            string gpuNames = GetGpuNames();
            SystemDiskInfo diskInfo = GetSystemDiskInfo();
            string lastUpdate = "";
            try
            {
                string bestId = "";
                string firstId = "";
                DateTime bestDate = DateTime.MinValue;
                bool haveDate = false;
                using (ManagementObjectSearcher searcher = new ManagementObjectSearcher("SELECT HotFixID, InstalledOn FROM Win32_QuickFixEngineering"))
                {
                    searcher.Options.Timeout = TimeSpan.FromSeconds(4);
                    searcher.Options.ReturnImmediately = true;
                    foreach (ManagementObject mo in searcher.Get())
                    {
                        string id = ToStr(mo["HotFixID"]);
                        if (firstId.Length == 0 && id.Length > 0) firstId = id;
                        object instObj = mo["InstalledOn"];
                        DateTime dt = DateTime.MinValue;
                        bool has = false;
                        try
                        {
                            if (instObj is DateTime)
                            {
                                dt = (DateTime)instObj;
                                has = true;
                            }
                            else if (instObj != null && instObj != DBNull.Value)
                            {
                                string raw = Convert.ToString(instObj, CultureInfo.InvariantCulture);
                                if (DateTime.TryParse(raw, CultureInfo.InvariantCulture, DateTimeStyles.None, out dt))
                                    has = true;
                                else if (DateTime.TryParse(raw, CultureInfo.CurrentCulture, DateTimeStyles.None, out dt))
                                    has = true;
                            }
                        }
                        catch { dt = DateTime.MinValue; has = false; }
                        if (has && (!haveDate || dt > bestDate || (dt == bestDate && string.CompareOrdinal(id, bestId) > 0)))
                        {
                            haveDate = true;
                            bestDate = dt;
                            bestId = id;
                        }
                    }
                }
                lastUpdate = haveDate ? bestId : firstId;
            }
            catch { }
            HealthStaticInfo info = new HealthStaticInfo
            {
                OsName = os.Name,
                OsBuild = os.Build,
                CpuName = cpuName,
                CpuCores = cpuCores,
                CpuThreads = cpuThreads,
                CpuSpeedMhz = cpuSpeed,
                GpuNames = gpuNames,
                DiskModel = diskInfo.Model,
                DiskMedia = diskInfo.Media,
                LastUpdate = lastUpdate
            };
            lock (StaticLock)
            {
                _staticCache = info;
                _staticAt = DateTime.Now;
            }
            return info;
        }

        public static HealthData GetHealthData()
        {
            string sysDrive = GetSystemDriveRoot();
            string sysLetter = sysDrive.TrimEnd(':');
            DriveStats disk = GetDriveStats();
            MemoryInfo mem = GetMemoryInfo();
            int? cpuLoad = null;
            try
            {
                double c = Native.GetCpuLoad();
                if (c >= 0) cpuLoad = (int)Math.Round(c);
            }
            catch { }
            HealthStaticInfo info = null;
            try { info = GetHealthStaticInfo(); } catch { }
            if (info == null)
            {
                info = new HealthStaticInfo
                {
                    OsName = "Windows",
                    OsBuild = "",
                    CpuName = "Неизвестно",
                    CpuCores = 0,
                    CpuThreads = 0,
                    CpuSpeedMhz = 0,
                    GpuNames = "Неизвестно",
                    DiskModel = "",
                    DiskMedia = "",
                    LastUpdate = ""
                };
            }
            UptimeInfo uptime = GetUptimeInfo();
            if (cpuLoad == null)
            {
                try
                {
                    using (ManagementObjectSearcher searcher = new ManagementObjectSearcher("SELECT LoadPercentage FROM Win32_Processor"))
                    {
                        searcher.Options.Timeout = TimeSpan.FromSeconds(4);
                        searcher.Options.ReturnImmediately = true;
                        int sum = 0, n = 0;
                        foreach (ManagementObject mo in searcher.Get())
                        {
                            try
                            {
                                object lp = mo["LoadPercentage"];
                                if (lp != null && lp != DBNull.Value)
                                {
                                    sum += Convert.ToInt32(lp);
                                    n++;
                                }
                            }
                            catch { }
                        }
                        if (n > 0) cpuLoad = (int)Math.Round((double)sum / n);
                    }
                }
                catch { }
            }
            bool? defender = TryGetDefender();
            bool? firewall = TryGetFirewall();
            bool pendingReboot = IsPendingReboot();
            bool winOld = false;
            try { winOld = Directory.Exists(sysDrive + "\\Windows.old"); } catch { }

            int diskFreePct = 0;
            if (disk.Total > 0) diskFreePct = (int)Math.Round((double)disk.Free / disk.Total * 100);
            int diskScore = 0;
            if (diskFreePct >= 20) diskScore = 25;
            else if (diskFreePct >= 10) diskScore = 15;
            else if (diskFreePct >= 5) diskScore = 5;
            int ramScore = 4;
            if (mem.Pct <= 70) ramScore = 20;
            else if (mem.Pct <= 85) ramScore = 12;
            int cpuScore = 10;
            if (cpuLoad != null)
            {
                if (cpuLoad <= 50) cpuScore = 15;
                else if (cpuLoad <= 80) cpuScore = 9;
                else cpuScore = 3;
            }
            int stabScore = 10;
            if (pendingReboot) stabScore -= 5;
            if (winOld) stabScore -= 5;
            if (stabScore < 0) stabScore = 0;
            double earned = 0, possible = 0;
            if (disk.Total > 0) { earned += diskScore; possible += 25; }
            if (mem.Total > 0) { earned += ramScore; possible += 20; }
            if (cpuLoad != null) { earned += cpuScore; possible += 15; }
            if (defender != null) { if (defender == true) earned += 20; possible += 20; }
            if (firewall != null) { if (firewall == true) earned += 10; possible += 10; }
            earned += stabScore;
            possible += 10;
            int score = 0;
            if (possible > 0) score = (int)Math.Round(earned / possible * 100.0);
            if (score > 100) score = 100;
            if (score < 0) score = 0;
            string status = "Есть проблемы";
            if (score >= 85) status = "Отлично";
            else if (score >= 70) status = "Хорошо";
            else if (score >= 50) status = "Требует внимания";

            List<string> recs = new List<string>();
            if (disk.Total > 0 && diskFreePct < 15) recs.Add("Мало свободного места на диске " + sysLetter + ": (свободно " + diskFreePct + "%) — очистите временные файлы.");
            if (mem.Total > 0 && mem.Pct >= 85) recs.Add("Высокая загрузка памяти (" + mem.Pct + "%) — закройте лишние приложения или освободите RAM.");
            if (cpuLoad != null && cpuLoad >= 80) recs.Add("Процессор загружен на " + cpuLoad + "% — проверьте топ процессов.");
            if (defender == false) recs.Add("Защита в реальном времени отключена — включите её в Безопасности Windows.");
            if (firewall == false) recs.Add("Брандмауэр Windows отключён — проверьте защиту сети.");
            if (pendingReboot) recs.Add("Требуется перезагрузка для завершения установки обновлений.");
            if (winOld) recs.Add("Найдена папка Windows.old — удалите её через «Очистку диска» (cleanmgr).");
            if (uptime.Days >= 10) recs.Add("Компьютер не перезагружался " + uptime.Days + " дн. — рекомендуется перезагрузка.");
            if (recs.Count == 0) recs.Add("Критических проблем не найдено — система работает хорошо.");

            List<string> top = GetTopProcesses();
            string net = GetNetworkSummary();
            return new HealthData
            {
                Score = score,
                Status = status,
                Recommendations = recs,
                DiskTotal = disk.Total,
                DiskFree = disk.Free,
                DiskFreePct = diskFreePct,
                DiskModel = info.DiskModel,
                DiskMedia = info.DiskMedia,
                RamTotal = mem.Total,
                RamUsed = mem.Used,
                RamPct = mem.Pct,
                CpuName = info.CpuName,
                CpuCores = info.CpuCores,
                CpuThreads = info.CpuThreads,
                CpuSpeedMhz = info.CpuSpeedMhz,
                CpuLoad = cpuLoad,
                GpuNames = info.GpuNames,
                OsName = info.OsName,
                OsBuild = info.OsBuild,
                LastUpdate = info.LastUpdate,
                UptimeSeconds = uptime.Seconds,
                UptimeText = uptime.Text,
                UptimeDays = uptime.Days,
                Defender = defender,
                Firewall = firewall,
                PendingReboot = pendingReboot,
                WindowsOld = winOld,
                Network = net,
                TopProcesses = top
            };
        }
    }
}
