param([switch]$SelfTest)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if (-not ('MultiCleanNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;

public class MultiCleanDirStat
{
    public long Bytes;
    public int Count;
}

public static class MultiCleanNative
{
    [StructLayout(LayoutKind.Sequential)]
    private struct FILETIME64 { public uint Low; public uint High; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MEMORYSTATUSEX
    {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetSystemTimes(out FILETIME64 idleTime, out FILETIME64 kernelTime, out FILETIME64 userTime);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);
    [DllImport("kernel32.dll")]
    private static extern ulong GetTickCount64();
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr hObject);
    [DllImport("kernel32.dll", EntryPoint = "K32EmptyWorkingSet")] private static extern bool EmptyWorkingSet(IntPtr hProcess);

    private static bool _cpuStarted = false;
    private static ulong _prevIdle = 0;
    private static ulong _prevTotal = 0;
    private static DateTime _prevCpuAt = DateTime.MinValue;

    private static ulong ToU64(FILETIME64 ft) { return ((ulong)ft.High << 32) | ft.Low; }

    private static bool ReadSystemTimes(out ulong idle, out ulong total)
    {
        idle = 0; total = 0;
        FILETIME64 i, k, u;
        if (!GetSystemTimes(out i, out k, out u)) return false;
        idle = ToU64(i);
        total = ToU64(k) + ToU64(u);
        return true;
    }

    public static void InitCpu()
    {
        ulong idle, total;
        if (ReadSystemTimes(out idle, out total))
        {
            _prevIdle = idle; _prevTotal = total; _prevCpuAt = DateTime.UtcNow; _cpuStarted = true;
        }
    }

    public static double GetCpuLoad()
    {
        try
        {
            ulong idle, total;
            if (!ReadSystemTimes(out idle, out total)) return -1;
            DateTime now = DateTime.UtcNow;
            double elapsed = (now - _prevCpuAt).TotalMilliseconds;
            if (!_cpuStarted || total < _prevTotal || idle < _prevIdle || elapsed > 1000.0 || elapsed < 50.0)
            {
                _prevIdle = idle; _prevTotal = total; _prevCpuAt = now; _cpuStarted = true;
                System.Threading.Thread.Sleep(100);
                if (!ReadSystemTimes(out idle, out total)) return -1;
            }
            if (total <= _prevTotal || idle < _prevIdle)
            {
                _prevIdle = idle; _prevTotal = total; _prevCpuAt = DateTime.UtcNow; _cpuStarted = true;
                return -1;
            }
            ulong dIdle = idle - _prevIdle;
            ulong dTotal = total - _prevTotal;
            _prevIdle = idle; _prevTotal = total; _prevCpuAt = DateTime.UtcNow; _cpuStarted = true;
            if (dTotal == 0) return 0;
            double v = (1.0 - ((double)dIdle / (double)dTotal)) * 100.0;
            if (v < 0) v = 0;
            if (v > 100) v = 100;
            return v;
        }
        catch { return -1; }
    }

    public static double[] GetMemoryGB()
    {
        try
        {
            MEMORYSTATUSEX ms = new MEMORYSTATUSEX();
            ms.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
            if (!GlobalMemoryStatusEx(ref ms)) return new double[0];
            return new double[] { ms.ullTotalPhys / 1073741824.0, (ms.ullTotalPhys - ms.ullAvailPhys) / 1073741824.0 };
        }
        catch { return new double[0]; }
    }

    public static long GetUptimeSeconds()
    {
        try { return (long)(GetTickCount64() / 1000UL); }
        catch { return 0; }
    }

    public static long TrimWorkingSets(out int trimmed)
    {
        long freed = 0;
        int count = 0;
        int selfId = -1;
        try { using (Process self = Process.GetCurrentProcess()) { selfId = self.Id; } } catch { }
        Process[] procs = null;
        try { procs = Process.GetProcesses(); } catch { procs = new Process[0]; }
        try
        {
            for (int i = 0; i < procs.Length; i++)
            {
                Process p = procs[i];
                IntPtr h = IntPtr.Zero;
                try
                {
                    if (p.Id <= 4 || p.Id == selfId) continue;
                    long before = p.WorkingSet64;
                    if (before < 8388608L) continue;
                    h = OpenProcess(0x0400 | 0x0100, false, p.Id);
                    if (h == IntPtr.Zero) continue;
                    if (EmptyWorkingSet(h))
                    {
                        p.Refresh();
                        long after = p.WorkingSet64;
                        if (after < before) freed += (before - after);
                        count++;
                    }
                }
                catch { }
                finally { if (h != IntPtr.Zero) CloseHandle(h); }
            }
        }
        finally
        {
            for (int i = 0; i < procs.Length; i++) { try { procs[i].Dispose(); } catch { } }
        }
        trimmed = count;
        return freed;
    }

    public static MultiCleanDirStat ScanDirectory(string path)
    {
        MultiCleanDirStat stat = new MultiCleanDirStat();
        if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return stat;
        Stack<string> stack = new Stack<string>();
        stack.Push(path);
        while (stack.Count > 0)
        {
            string dir = stack.Pop();
            string[] files = null;
            try { files = Directory.GetFiles(dir); } catch { files = null; }
            if (files != null)
            {
                for (int i = 0; i < files.Length; i++)
                {
                    try
                    {
                        FileInfo fi = new FileInfo(files[i]);
                        if ((fi.Attributes & FileAttributes.ReparsePoint) == FileAttributes.ReparsePoint) continue;
                        stat.Bytes += fi.Length;
                        stat.Count++;
                    }
                    catch { }
                }
            }
            string[] subs = null;
            try { subs = Directory.GetDirectories(dir); } catch { subs = null; }
            if (subs != null)
            {
                for (int i = 0; i < subs.Length; i++)
                {
                    try
                    {
                        DirectoryInfo di = new DirectoryInfo(subs[i]);
                        if ((di.Attributes & FileAttributes.ReparsePoint) == FileAttributes.ReparsePoint) continue;
                        stack.Push(di.FullName);
                    }
                    catch { }
                }
            }
        }
        return stat;
    }

    public static MultiCleanDirStat ScanOldFiles(string path, DateTime cutoffUtc)
    {
        MultiCleanDirStat stat = new MultiCleanDirStat();
        if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return stat;
        Stack<string> stack = new Stack<string>();
        stack.Push(path);
        while (stack.Count > 0)
        {
            string dir = stack.Pop();
            FileInfo[] files = null;
            try { files = new DirectoryInfo(dir).GetFiles(); } catch { files = null; }
            if (files != null)
            {
                for (int i = 0; i < files.Length; i++)
                {
                    try
                    {
                        FileInfo fi = files[i];
                        if ((fi.Attributes & FileAttributes.ReparsePoint) == FileAttributes.ReparsePoint) continue;
                        if (fi.LastWriteTimeUtc < cutoffUtc)
                        {
                            stat.Bytes += fi.Length;
                            stat.Count++;
                        }
                    }
                    catch { }
                }
            }
            DirectoryInfo[] subs = null;
            try { subs = new DirectoryInfo(dir).GetDirectories(); } catch { subs = null; }
            if (subs != null)
            {
                for (int i = 0; i < subs.Length; i++)
                {
                    try
                    {
                        DirectoryInfo di = subs[i];
                        if ((di.Attributes & FileAttributes.ReparsePoint) == FileAttributes.ReparsePoint) continue;
                        stack.Push(di.FullName);
                    }
                    catch { }
                }
            }
        }
        return stat;
    }

    public static MultiCleanDirStat ScanTemp(string path, DateTime cutoffUtc)
    {
        MultiCleanDirStat stat = new MultiCleanDirStat();
        if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return stat;
        DirectoryInfo root = new DirectoryInfo(path);
        DirectoryInfo[] dirs = null;
        try { dirs = root.GetDirectories(); } catch { dirs = new DirectoryInfo[0]; }
        for (int i = 0; i < dirs.Length; i++)
        {
            try
            {
                DirectoryInfo d = dirs[i];
                if ((d.Attributes & FileAttributes.ReparsePoint) == FileAttributes.ReparsePoint) continue;
                if (d.LastWriteTimeUtc < cutoffUtc)
                {
                    stat.Count++;
                    MultiCleanDirStat sub = ScanDirectory(d.FullName);
                    stat.Bytes += sub.Bytes;
                }
            }
            catch { }
        }
        FileInfo[] files = null;
        try { files = root.GetFiles(); } catch { files = new FileInfo[0]; }
        for (int i = 0; i < files.Length; i++)
        {
            try
            {
                FileInfo f = files[i];
                if ((f.Attributes & FileAttributes.ReparsePoint) == FileAttributes.ReparsePoint) continue;
                if (f.LastWriteTimeUtc < cutoffUtc)
                {
                    stat.Count++;
                    stat.Bytes += f.Length;
                }
            }
            catch { }
        }
        return stat;
    }
}
'@
}

try { [MultiCleanNative]::InitCpu() } catch {}
try { if (-not $SelfTest) { [void][MultiCleanNative]::SetProcessDPIAware() } } catch {}

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
$ErrorActionPreference = 'Stop'

if (-not $SelfTest) {
    try {
        if (-not $env:WT_SESSION) {
            $h = [MultiCleanNative]::GetConsoleWindow()
            if ($h -ne [IntPtr]::Zero) { [void][MultiCleanNative]::ShowWindow($h, 0) }
        }
    } catch {}
}

function Format-Bytes([double]$b) {
    if ([double]::IsNaN($b) -or [double]::IsInfinity($b) -or $b -lt 0) { $b = 0 }
    if ($b -ge 1GB) { return ('{0:N2} ГБ' -f ($b / 1GB)) }
    if ($b -ge 1MB) {
        if ($b -lt 100MB) { return ('{0:N1} МБ' -f ($b / 1MB)) }
        if ([math]::Round($b / 1MB, 0) -ge 1024) { return ('{0:N2} ГБ' -f ($b / 1GB)) }
        return ('{0:N0} МБ' -f ($b / 1MB))
    }
    if ($b -ge 1KB) {
        if ([math]::Round($b / 1KB, 0) -ge 1024) { return ('{0:N1} МБ' -f ($b / 1MB)) }
        return ('{0:N0} КБ' -f ($b / 1KB))
    }
    if ([math]::Round($b, 0) -ge 1024) { return ('{0:N0} КБ' -f ($b / 1KB)) }
    return ('{0} Б' -f [int][math]::Round($b, 0))
}

function Get-SystemDriveRoot {
    $sys = 'C:'
    try {
        if ($env:SystemDrive -and $env:SystemDrive.Trim()) { $sys = $env:SystemDrive.Trim() }
    } catch {}
    $sys = $sys.TrimEnd('\')
    if ($sys -notmatch '^[A-Za-z]:$') { $sys = $sys.Substring(0, 1) + ':' }
    return $sys
}

function Get-DriveStats {
    $letter = 'C'
    try {
        $sys = Get-SystemDriveRoot
        if ($sys.Length -ge 1) { $letter = $sys.Substring(0, 1) }
    } catch {}
    try {
        $d = New-Object System.IO.DriveInfo($letter)
        return [pscustomobject]@{ Total = [int64]$d.TotalSize; Free = [int64]$d.AvailableFreeSpace }
    } catch {
        try {
            $drv = Get-PSDrive -Name $letter
            return [pscustomobject]@{ Total = [int64]($drv.Used + $drv.Free); Free = [int64]$drv.Free }
        } catch {
            return [pscustomobject]@{ Total = [int64]0; Free = [int64]0 }
        }
    }
}

function Get-OsInfo {
    $name = 'Windows'
    $build = ''
    try {
        $reg = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $prod = [string]$reg.ProductName
        if (-not [string]::IsNullOrWhiteSpace($prod)) { $name = $prod.Trim() }
        $buildNum = 0
        $cbn = [string]$reg.CurrentBuildNumber
        if (-not [string]::IsNullOrWhiteSpace($cbn)) { [void][int]::TryParse($cbn.Trim(), [ref]$buildNum) }
        if ($buildNum -le 0) {
            $cb = [string]$reg.CurrentBuild
            if (-not [string]::IsNullOrWhiteSpace($cb)) { [void][int]::TryParse($cb.Trim(), [ref]$buildNum) }
        }
        if ($buildNum -le 0) {
            try { $buildNum = [Environment]::OSVersion.Version.Build } catch { $buildNum = 0 }
        }
        if ($buildNum -ge 22000 -and $name -match 'Windows 10') { $name = $name -replace 'Windows 10', 'Windows 11' }
        $ubr = 0
        $ubrStr = [string]$reg.UBR
        if (-not [string]::IsNullOrWhiteSpace($ubrStr)) { [void][int]::TryParse($ubrStr.Trim(), [ref]$ubr) }
        if ($buildNum -gt 0) { $build = "$buildNum.$ubr" }
    } catch {}
    if ([string]::IsNullOrWhiteSpace($name)) { $name = 'Windows' }
    return [pscustomobject]@{ Name = $name; Build = $build }
}

function Get-CpuName {
    try {
        $v = [string](Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction Stop).ProcessorNameString
        if (-not [string]::IsNullOrWhiteSpace($v)) {
            $v = ($v -replace '\s+', ' ').Trim()
            if ($v) { return $v }
        }
    } catch {}
    return 'Неизвестно'
}

function Get-GpuNames {
    try {
        $base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        $names = @()
        Get-ChildItem -Path $base -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                $d = (Get-ItemProperty -Path $_.PSPath -ErrorAction Stop).DriverDesc
                if ($d) { $names += [string]$d }
            } catch {}
        }
        $names = @($names | Select-Object -Unique)
        if ($names.Count -gt 0) { return ($names -join ' / ') }
    } catch {}
    return 'Неизвестно'
}

function Get-MemoryInfo {
    $total = 0.0; $used = 0.0
    try {
        $arr = [MultiCleanNative]::GetMemoryGB()
        if ($arr -and $arr.Length -ge 2) { $total = [double]$arr[0]; $used = [double]$arr[1] }
    } catch {}
    if ($total -le 0) {
        try {
            $os = Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 4 -ErrorAction Stop
            $total = [double]$os.TotalVisibleMemorySize / 1MB
            $used = ([double]$os.TotalVisibleMemorySize - [double]$os.FreePhysicalMemory) / 1MB
        } catch {}
    }
    $pct = 0
    if ($total -gt 0) { $pct = [int][math]::Round($used / $total * 100) }
    return [pscustomobject]@{ Total = [math]::Round($total, 1); Used = [math]::Round($used, 1); Pct = $pct }
}

function Get-UptimeInfo {
    $sec = [int64]0
    try { $sec = [MultiCleanNative]::GetUptimeSeconds() } catch {}
    if ($sec -le 0) {
        try {
            $up = (Get-Date) - (Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 4 -ErrorAction Stop).LastBootUpTime
            $sec = [int64]$up.TotalSeconds
        } catch { $sec = 0 }
    }
    $t = [TimeSpan]::FromSeconds([double]$sec)
    if ($t.Days -gt 0) { $text = "$($t.Days) д $($t.Hours) ч" }
    elseif ($t.Hours -gt 0) { $text = "$($t.Hours) ч $($t.Minutes) мин" }
    else { $text = "$($t.Minutes) мин" }
    return [pscustomobject]@{ Seconds = $sec; Text = $text; Days = $t.Days }
}

function Get-NetworkSummary {
    try {
        $all = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
        $bestNic = $null; $bestIp = ''; $bestSpeed = 0.0; $bestScore = [int]::MinValue
        foreach ($nic in @($all)) {
            try {
                if ($nic.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
                $t = $nic.NetworkInterfaceType
                if ($t -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback -or $t -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Tunnel) { continue }
                $props = $nic.GetIPProperties()
                $ip = ''
                foreach ($ua in @($props.UnicastAddresses)) {
                    try {
                        if ($ua.Address.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { continue }
                        $s = $ua.Address.IPAddressToString
                        if ($s -like '169.254.*' -or $s -like '127.*') { continue }
                        $ip = $s; break
                    } catch {}
                }
                if (-not $ip) { continue }
                $hasGw = $false
                foreach ($gw in @($props.GatewayAddresses)) {
                    try {
                        if ($gw.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and -not $gw.Address.Equals([System.Net.IPAddress]::Any)) { $hasGw = $true; break }
                    } catch {}
                }
                $hasDns = $false
                foreach ($dns in @($props.DnsAddresses)) {
                    try { if ($dns.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) { $hasDns = $true; break } } catch {}
                }
                $desc = ''
                try { $desc = [string]$nic.Description } catch {}
                $isVirtual = $desc -match 'Virtual|Hyper-V|VMware|VirtualBox|TAP-|TAP |TUN|VPN|Loopback|Pseudo|WAN Miniport|Bluetooth|Npcap|Kaspersky|ZeroTier|Tailscale|Hamachi'
                $score = 0
                if ($hasGw) { $score += 100 }
                if ($hasDns) { $score += 10 }
                if ($t -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Ethernet -or $t -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Wireless80211) { $score += 20 }
                if ($isVirtual) { $score -= 80 }
                $speed = 0.0
                try { $speed = [double]$nic.Speed } catch {}
                if ($speed -gt 0 -and $speed -lt 1e15) { $score += [int][math]::Min(5.0, $speed / 1e9) }
                if ($score -gt $bestScore) {
                    $bestScore = $score; $bestNic = $nic; $bestIp = $ip; $bestSpeed = $speed
                }
            } catch {}
        }
        if ($null -ne $bestNic) {
            $mbps = 0
            if ($bestSpeed -gt 0 -and $bestSpeed -lt 1e15) { $mbps = [int][math]::Round($bestSpeed / 1000000.0) }
            $name = ''
            try { $name = [string]$bestNic.Name } catch {}
            if ([string]::IsNullOrWhiteSpace($name)) {
                try { $name = [string]$bestNic.Description } catch {}
            }
            if ([string]::IsNullOrWhiteSpace($name)) { $name = 'Сеть' }
            if ($bestNic.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Wireless80211) { $name = 'Wi-Fi' }
            elseif ($bestNic.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Ethernet) { $name = 'Ethernet' }
            $sp = ''
            if ($mbps -gt 0) { $sp = " • $mbps Мбит/с" }
            return "$name • $bestIp$sp"
        }
    } catch {}
    return 'Нет активных подключений'
}

function Get-TopProcesses {
    $rows = @()
    try {
        $list = Get-Process -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending | Select-Object -First 5
        foreach ($p in $list) {
            $mb = [math]::Round($p.WorkingSet64 / 1MB)
            $rows += "$($p.ProcessName) — $mb МБ"
        }
    } catch {}
    return $rows
}

function Get-SystemDiskInfo {
    $res = [pscustomobject]@{ Model = ''; Media = '' }
    $sys = Get-SystemDriveRoot
    $driveId = ''
    try {
        $ld = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$sys'" -OperationTimeoutSec 4 -ErrorAction Stop | Select-Object -First 1
        if ($ld) {
            $partId = ''
            $ldLinks = @()
            try { $ldLinks = @(Get-CimInstance -ClassName Win32_LogicalDiskToPartition -OperationTimeoutSec 4 -ErrorAction Stop) } catch { $ldLinks = @() }
            foreach ($rel in $ldLinks) {
                try {
                    if ([string]$rel.Dependent.DeviceID -eq $sys) { $partId = [string]$rel.Antecedent.DeviceID; break }
                } catch {}
            }
            if ($partId) {
                $drLinks = @()
                try { $drLinks = @(Get-CimInstance -ClassName Win32_DiskDriveToDiskPartition -OperationTimeoutSec 4 -ErrorAction Stop) } catch { $drLinks = @() }
                foreach ($rel2 in $drLinks) {
                    try {
                        if ([string]$rel2.Dependent.DeviceID -eq $partId) { $driveId = [string]$rel2.Antecedent.DeviceID; break }
                    } catch {}
                }
            }
            if ($driveId) {
                $dd = Get-CimInstance -ClassName Win32_DiskDrive -Filter "DeviceID='$driveId'" -OperationTimeoutSec 4 -ErrorAction Stop | Select-Object -First 1
                if ($dd) { $res.Model = [string]$dd.Model; $res.Media = [string]$dd.MediaType }
            }
        }
    } catch {}
    if (-not $res.Model -and -not $res.Media) {
        try {
            $dd = Get-CimInstance -ClassName Win32_DiskDrive -OperationTimeoutSec 4 -ErrorAction Stop | Sort-Object Size -Descending | Select-Object -First 1
            if ($dd) { $res.Model = [string]$dd.Model; $res.Media = [string]$dd.MediaType }
        } catch {}
    }
    return $res
}

$script:HealthStaticCache = $null
$script:HealthStaticAt = [datetime]::MinValue

function Get-HealthStaticInfo {
    $now = Get-Date
    try {
        if ($null -ne $script:HealthStaticCache -and ($now - $script:HealthStaticAt).TotalMinutes -lt 10) {
            return $script:HealthStaticCache
        }
    } catch {}
    $os = Get-OsInfo
    $cpuName = Get-CpuName
    $cpuCores = 0; $cpuThreads = 0; $cpuSpeed = 0
    try {
        $procs = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 4 -ErrorAction Stop)
        foreach ($proc in $procs) {
            if ($null -eq $proc) { continue }
            try { $cpuCores += [int]$proc.NumberOfCores } catch {}
            try { $cpuThreads += [int]$proc.NumberOfLogicalProcessors } catch {}
            try {
                $sp = [int]$proc.MaxClockSpeed
                if ($sp -gt $cpuSpeed) { $cpuSpeed = $sp }
            } catch {}
        }
    } catch {}
    if ($cpuThreads -le 0) {
        try { $cpuThreads = [Environment]::ProcessorCount } catch { $cpuThreads = 0 }
    }
    if ($cpuCores -le 0 -and $cpuThreads -gt 0) {
        $cpuCores = [int][math]::Max(1, [math]::Ceiling($cpuThreads / 2.0))
    }
    $gpuNames = Get-GpuNames
    $diskInfo = Get-SystemDiskInfo
    $lastUpdate = ''
    try {
        $qf = Get-CimInstance -ClassName Win32_QuickFixEngineering -OperationTimeoutSec 4 -ErrorAction Stop | Sort-Object InstalledOn -Descending | Select-Object -First 1
        if ($qf) { $lastUpdate = [string]$qf.HotFixID }
    } catch {}
    $info = [pscustomobject]@{
        OsName = $os.Name; OsBuild = $os.Build
        CpuName = $cpuName; CpuCores = $cpuCores; CpuThreads = $cpuThreads; CpuSpeedMhz = $cpuSpeed
        GpuNames = $gpuNames
        DiskModel = $diskInfo.Model; DiskMedia = $diskInfo.Media
        LastUpdate = $lastUpdate
    }
    $script:HealthStaticCache = $info
    $script:HealthStaticAt = $now
    return $info
}

function Get-HealthData {
    $sysDrive = Get-SystemDriveRoot
    $sysLetter = $sysDrive.TrimEnd(':')
    $disk = Get-DriveStats
    $mem = Get-MemoryInfo
    $cpuLoad = $null
    try {
        $c = [MultiCleanNative]::GetCpuLoad()
        if ($c -ge 0) { $cpuLoad = [int][math]::Round($c) }
    } catch {}
    $static = $null
    try { $static = Get-HealthStaticInfo } catch {}
    if ($null -eq $static) {
        $static = [pscustomobject]@{
            OsName = 'Windows'; OsBuild = ''; CpuName = 'Неизвестно'; CpuCores = 0; CpuThreads = 0; CpuSpeedMhz = 0
            GpuNames = 'Неизвестно'; DiskModel = ''; DiskMedia = ''; LastUpdate = ''
        }
    }
    $uptime = Get-UptimeInfo
    if ($null -eq $cpuLoad) {
        try {
            $liveProcs = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 4 -ErrorAction Stop)
            $loadSum = 0; $loadN = 0
            foreach ($lp in $liveProcs) {
                if ($null -ne $lp.LoadPercentage) { $loadSum += [int]$lp.LoadPercentage; $loadN++ }
            }
            if ($loadN -gt 0) { $cpuLoad = [int][math]::Round($loadSum / $loadN) }
        } catch {}
    }
    $defender = $null
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if ($null -ne $mp.RealTimeProtectionEnabled) { $defender = [bool]$mp.RealTimeProtectionEnabled }
    } catch {}
    if ($defender -ne $true) {
        try {
            $avs = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -OperationTimeoutSec 3 -ErrorAction Stop)
            foreach ($av in $avs) {
                $state = 0
                try { $state = [int]$av.productState } catch { continue }
                if (($state -band 0x1000) -eq 0) { continue }
                $dn = ''
                try { $dn = [string]$av.displayName } catch {}
                if ($defender -eq $false -and $dn -match 'Windows Defender|Microsoft Defender') { continue }
                $defender = $true; break
            }
        } catch {}
    }
    $firewall = $null
    try {
        $fw = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
        if ($fw.Count -gt 0) {
            $activeNames = @()
            try {
                $connProfiles = @(Get-NetConnectionProfile -ErrorAction Stop)
                foreach ($cp in $connProfiles) {
                    $cat = ''
                    try { $cat = [string]$cp.NetworkCategory } catch {}
                    if ($cat -eq 'DomainAuthenticated') { $activeNames += 'Domain' }
                    elseif ($cat -eq 'Private') { $activeNames += 'Private' }
                    elseif ($cat -eq 'Public') { $activeNames += 'Public' }
                }
            } catch {}
            $relevant = @($fw)
            if ($activeNames.Count -gt 0) {
                $matched = @($fw | Where-Object { $activeNames -contains [string]$_.Name })
                if ($matched.Count -gt 0) { $relevant = $matched }
            }
            if ($relevant.Count -gt 0) {
                $enabledCount = @($relevant | Where-Object { [int]$_.Enabled -eq 1 }).Count
                $firewall = ($enabledCount -eq $relevant.Count)
            }
        }
    } catch {}
    $pendingReboot = $false
    try {
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $pendingReboot = $true }
        if (-not $pendingReboot -and (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootInProgress')) { $pendingReboot = $true }
        if (-not $pendingReboot -and (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\WindowsUpdate\Auto Update\RebootRequired')) { $pendingReboot = $true }
        if (-not $pendingReboot -and (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\WindowsUpdate\Auto Update\PostRebootReporting')) { $pendingReboot = $true }
        if (-not $pendingReboot) {
            $pfro = $null
            try { $pfro = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue).PendingFileRenameOperations } catch {}
            if ($null -ne $pfro) {
                foreach ($x in @($pfro)) {
                    if ($null -ne $x -and ([string]$x).Length -gt 0) { $pendingReboot = $true; break }
                }
            }
        }
        if (-not $pendingReboot) {
            $uev = $null
            try { $uev = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update' -Name UpdateExeVolatile -ErrorAction SilentlyContinue).UpdateExeVolatile } catch {}
            if ($null -ne $uev) {
                $uevNum = 0
                if ([int]::TryParse([string]$uev, [ref]$uevNum) -and $uevNum -ne 0) { $pendingReboot = $true }
            }
        }
    } catch {}
    $winOld = $false
    try { $winOld = Test-Path -LiteralPath ($sysDrive + '\Windows.old') } catch {}

    $diskFreePct = 0
    if ($disk.Total -gt 0) { $diskFreePct = [int][math]::Round($disk.Free / $disk.Total * 100) }
    $diskScore = 0
    if ($diskFreePct -ge 20) { $diskScore = 25 } elseif ($diskFreePct -ge 10) { $diskScore = 15 } elseif ($diskFreePct -ge 5) { $diskScore = 5 }
    $ramScore = 4
    if ($mem.Pct -le 70) { $ramScore = 20 } elseif ($mem.Pct -le 85) { $ramScore = 12 }
    $cpuScore = 10
    if ($null -ne $cpuLoad) {
        if ($cpuLoad -le 50) { $cpuScore = 15 } elseif ($cpuLoad -le 80) { $cpuScore = 9 } else { $cpuScore = 3 }
    }
    $stabScore = 10
    if ($pendingReboot) { $stabScore -= 5 }
    if ($winOld) { $stabScore -= 5 }
    if ($stabScore -lt 0) { $stabScore = 0 }
    $earned = 0.0; $possible = 0.0
    if ($disk.Total -gt 0) { $earned += $diskScore; $possible += 25 }
    if ($mem.Total -gt 0) { $earned += $ramScore; $possible += 20 }
    if ($null -ne $cpuLoad) { $earned += $cpuScore; $possible += 15 }
    if ($null -ne $defender) { if ($defender -eq $true) { $earned += 20 }; $possible += 20 }
    if ($null -ne $firewall) { if ($firewall -eq $true) { $earned += 10 }; $possible += 10 }
    $earned += $stabScore; $possible += 10
    $score = 0
    if ($possible -gt 0) { $score = [int][math]::Round($earned / $possible * 100.0) }
    if ($score -gt 100) { $score = 100 }
    if ($score -lt 0) { $score = 0 }
    $status = 'Есть проблемы'
    if ($score -ge 85) { $status = 'Отлично' } elseif ($score -ge 70) { $status = 'Хорошо' } elseif ($score -ge 50) { $status = 'Требует внимания' }

    $recs = @()
    if ($disk.Total -gt 0 -and $diskFreePct -lt 15) { $recs += "Мало свободного места на диске ${sysLetter}: (свободно $diskFreePct%) — очистите временные файлы." }
    if ($mem.Total -gt 0 -and $mem.Pct -ge 85) { $recs += "Высокая загрузка памяти ($($mem.Pct)%) — закройте лишние приложения или освободите RAM." }
    if ($null -ne $cpuLoad -and $cpuLoad -ge 80) { $recs += "Процессор загружен на $cpuLoad% — проверьте топ процессов." }
    if ($defender -eq $false) { $recs += 'Защита в реальном времени отключена — включите её в Безопасности Windows.' }
    if ($firewall -eq $false) { $recs += 'Брандмауэр Windows отключён — проверьте защиту сети.' }
    if ($pendingReboot) { $recs += 'Требуется перезагрузка для завершения установки обновлений.' }
    if ($winOld) { $recs += 'Найдена папка Windows.old — удалите её через «Очистку диска» (cleanmgr).' }
    if ($uptime.Days -ge 10) { $recs += "Компьютер не перезагружался $($uptime.Days) дн. — рекомендуется перезагрузка." }
    if ($recs.Count -eq 0) { $recs += 'Критических проблем не найдено — система работает хорошо.' }

    $top = Get-TopProcesses
    $net = Get-NetworkSummary
    return [pscustomobject]@{
        Score = $score; Status = $status; Recommendations = @($recs)
        DiskTotal = $disk.Total; DiskFree = $disk.Free; DiskFreePct = $diskFreePct; DiskModel = $static.DiskModel; DiskMedia = $static.DiskMedia
        RamTotal = $mem.Total; RamUsed = $mem.Used; RamPct = $mem.Pct
        CpuName = $static.CpuName; CpuCores = $static.CpuCores; CpuThreads = $static.CpuThreads; CpuSpeedMhz = $static.CpuSpeedMhz; CpuLoad = $cpuLoad
        GpuNames = $static.GpuNames; OsName = $static.OsName; OsBuild = $static.OsBuild; LastUpdate = $static.LastUpdate
        UptimeSeconds = $uptime.Seconds; UptimeText = $uptime.Text; UptimeDays = $uptime.Days
        Defender = $defender; Firewall = $firewall; PendingReboot = $pendingReboot; WindowsOld = $winOld
        Network = $net; TopProcesses = @($top)
    }
}

function Get-ItemBytes($item) {
    try {
        if ($null -eq $item) { return [int64]0 }
        $isContainer = $false
        try { if ($item.PSIsContainer) { $isContainer = $true } } catch {}
        if (-not $isContainer -and ($item -is [System.IO.DirectoryInfo])) { $isContainer = $true }
        if ($isContainer) {
            if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return [int64]0 }
            return [int64]([MultiCleanNative]::ScanDirectory($item.FullName).Bytes)
        }
        return [int64]$item.Length
    } catch { return [int64]0 }
}
