
# ===== part1.ps1 =====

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


# ===== part2.ps1 =====

$script:HistoryPath = Join-Path $env:LOCALAPPDATA 'MultiClean\history.jsonl'
$script:HistoryMaxEntries = 200
$script:LastOwnershipError = ''
$script:UserTempPath = if ($env:TEMP) { $env:TEMP } else { Join-Path $env:LOCALAPPDATA 'Temp' }

$script:CleanupDefs = @(
    @{ Key = 'TempUser'; Title = 'Временные файлы пользователя'; Hint = 'Temp старше 12 часов'; Admin = $false; Default = $true; Danger = $false; Kind = 'old'; Hours = 12; Paths = @($script:UserTempPath) },
    @{ Key = 'ShaderCache'; Title = 'Кэш шейдеров DirectX / NVIDIA'; Hint = 'пересоздаётся автоматически'; Admin = $false; Default = $true; Danger = $false; Kind = 'all'; Paths = @((Join-Path $env:LOCALAPPDATA 'D3DSCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache')) },
    @{ Key = 'BrowserCaches'; Title = 'Кэш браузеров'; Hint = 'Chrome, Edge, Яндекс Браузер, Brave, Firefox (закройте браузеры)'; Admin = $false; Default = $false; Danger = $false; Kind = 'browsercache'; Paths = @() },
    @{ Key = 'WerReports'; Title = 'Отчёты об ошибках и дампы пользователя'; Hint = 'CrashDumps и WER пользователя'; Admin = $false; Default = $false; Danger = $false; Kind = 'all'; Paths = @((Join-Path $env:LOCALAPPDATA 'CrashDumps'), (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportQueue'), (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportArchive')) },
    @{ Key = 'WerReportsSystem'; Title = 'Системные отчёты об ошибках Windows'; Hint = 'WER в ProgramData, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\ProgramData\Microsoft\Windows\WER\ReportQueue', 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive') },
    @{ Key = 'ThumbCache'; Title = 'Кэш эскизов Проводника'; Hint = 'старше 7 дней; занятые файлы пропускаются'; Admin = $false; Default = $false; Danger = $false; Kind = 'cachefiles'; Days = 7; Paths = @((Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer')) },
    @{ Key = 'RecycleBin'; Title = 'Корзина'; Hint = 'БЕЗВОЗВРАТНО удаляет всё содержимое корзины'; Admin = $false; Default = $false; Danger = $true; Kind = 'recycle'; Paths = @() },
    @{ Key = 'TempWindows'; Title = 'Temp Windows'; Hint = 'старше 7 дней, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'old'; Hours = 168; Paths = @('C:\Windows\Temp') },
    @{ Key = 'WuCache'; Title = 'Кэш загрузок Windows Update'; Hint = 'нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\SoftwareDistribution\Download') },
    @{ Key = 'DeliveryOpt'; Title = 'Кэш Доставки оптимизации'; Hint = 'нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache') },
    @{ Key = 'Prefetch'; Title = 'Файлы Prefetch'; Hint = 'старше 7 дней, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'old'; Hours = 168; Paths = @('C:\Windows\Prefetch') },
    @{ Key = 'Minidump'; Title = 'Мини-дампы ошибок'; Hint = 'C:\Windows\Minidump, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\Minidump') }
)

function Convert-ToUtcTime {
    param([datetime]$Value)
    if ($Value.Kind -eq [System.DateTimeKind]::Utc) { return $Value }
    return $Value.ToUniversalTime()
}

function Test-PathIsReparse {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    try {
        $attr = [System.IO.File]::GetAttributes($Path)
        return (($attr -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
    } catch { return $false }
}

function Test-AccessDeniedException {
    param($Exception)
    if ($null -eq $Exception) { return $false }
    $probe = $Exception
    for ($i = 0; $i -lt 8 -and $null -ne $probe; $i++) {
        if ($probe -is [System.UnauthorizedAccessException]) { return $true }
        try {
            $hr = [int]$probe.HResult
            if ($hr -eq -2147024891 -or $hr -eq 5) { return $true }
        } catch {}
        $probe = $probe.InnerException
    }
    return $false
}

function Test-AccessDeniedMessage {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    return ($Text -match '(?i)(отказано в доступе|доступ запрещ[её]н|не разрешена|санкционированн|access to the path is denied|access is denied|access denied|\bdenied\b|unauthorized|privilege|привилег|запрещ)')
}

function Test-AccessDeniedError {
    param($Exception, [string]$Text = '')
    if (Test-AccessDeniedException $Exception) { return $true }
    $allMsg = [string]$Text
    $probe = $Exception
    for ($i = 0; $i -lt 8 -and $null -ne $probe; $i++) {
        try { $allMsg += ' ' + [string]$probe.Message } catch {}
        $probe = $probe.InnerException
    }
    return (Test-AccessDeniedMessage $allMsg)
}

function Find-TreeReparse {
    param([string]$Path)
    $result = [pscustomobject]@{
        Complete = $true
        HasReparse = $false
        ReparsePath = ''
        AccessDenied = $false
        InaccessiblePath = ''
        Bytes = [int64]0
        FileCount = 0
        Exists = $false
    }
    if ([string]::IsNullOrWhiteSpace($Path)) { $result.Complete = $false; return $result }
    $root = $null
    try { $root = New-Object System.IO.DirectoryInfo -ArgumentList $Path } catch { $result.Complete = $false; return $result }
    try {
        if (-not $root.Exists) { return $result }
        $result.Exists = $true
        if (($root.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            $result.HasReparse = $true
            $result.ReparsePath = $root.FullName
            return $result
        }
    } catch {
        $result.Complete = $false
        if (Test-AccessDeniedException $_.Exception) { $result.AccessDenied = $true }
        try { $result.InaccessiblePath = $root.FullName } catch {}
        return $result
    }
    $stack = New-Object System.Collections.Stack
    $stack.Push($root)
    $files = 0
    $bytes = [int64]0
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $entries = $null
        try { $entries = $dir.GetFileSystemInfos() } catch {
            $result.Complete = $false
            if (Test-AccessDeniedException $_.Exception) { $result.AccessDenied = $true }
            if (-not $result.InaccessiblePath) { try { $result.InaccessiblePath = $dir.FullName } catch {} }
            continue
        }
        foreach ($e in $entries) {
            try {
                $at = $e.Attributes
                if (($at -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                    $result.HasReparse = $true
                    $result.ReparsePath = $e.FullName
                    $result.Bytes = $bytes
                    $result.FileCount = $files
                    return $result
                }
                if (($at -band [System.IO.FileAttributes]::Directory) -ne 0) {
                    $stack.Push($e)
                } else {
                    $files++
                    try { $bytes += [int64]$e.Length } catch {}
                }
            } catch {
                $result.Complete = $false
                if (Test-AccessDeniedException $_.Exception) { $result.AccessDenied = $true }
                if (-not $result.InaccessiblePath) { try { $result.InaccessiblePath = $e.FullName } catch {} }
            }
        }
    }
    $result.Bytes = $bytes
    $result.FileCount = $files
    return $result
}

function Test-DirectoryListable {
    param([string]$Path)
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $true }
        $en = [System.IO.Directory]::EnumerateFileSystemEntries($Path).GetEnumerator()
        try { [void]$en.MoveNext() } finally { try { $en.Dispose() } catch {} }
        return $true
    } catch { return $false }
}

function Get-OldTreeData {
    param([string]$Path, [datetime]$CutoffUtc)
    $cut = Convert-ToUtcTime $CutoffUtc
    $fileList = New-Object 'System.Collections.Generic.List[object]'
    $dirList = New-Object 'System.Collections.Generic.List[object]'
    $bytes = [int64]0
    $count = 0
    $accessDenied = $false
    $inaccessible = ''
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $false; InaccessiblePath = '' }
    }
    $root = $null
    try { $root = New-Object System.IO.DirectoryInfo -ArgumentList $Path } catch {
        return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $true; InaccessiblePath = $Path }
    }
    try {
        if (-not $root.Exists) {
            return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $false; InaccessiblePath = '' }
        }
        if (($root.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $false; InaccessiblePath = '' }
        }
    } catch {
        return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $true; InaccessiblePath = $Path }
    }
    $stack = New-Object System.Collections.Stack
    $stack.Push($root)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $fs = $null
        try { $fs = $dir.GetFiles() } catch {
            $accessDenied = $true
            if (-not $inaccessible) { try { $inaccessible = $dir.FullName } catch {} }
        }
        if ($fs) {
            foreach ($f in $fs) {
                try {
                    if (($f.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                    if ($f.LastWriteTimeUtc -lt $cut) {
                        $fileList.Add($f)
                        $bytes += [int64]$f.Length
                        $count++
                    }
                } catch {}
            }
        }
        $subs = $null
        try { $subs = $dir.GetDirectories() } catch {
            $accessDenied = $true
            if (-not $inaccessible) { try { $inaccessible = $dir.FullName } catch {} }
        }
        if ($subs) {
            foreach ($d in $subs) {
                try {
                    if (($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                    $dirList.Add($d)
                    $stack.Push($d)
                } catch {}
            }
        }
    }
    return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]$bytes; Count = $count; AccessDenied = $accessDenied; InaccessiblePath = $inaccessible }
}

function Get-RecycleInfo {
    $cnt = 0
    $bytes = [int64]0
    $err = ''
    try {
        $sh = New-Object -ComObject Shell.Application
        $ns = $sh.Namespace(10)
        if ($null -eq $ns) { throw 'Оболочка Windows не вернула содержимое корзины.' }
        $items = $ns.Items()
        if ($null -eq $items) { throw 'Не удалось получить список элементов корзины.' }
        $cnt = [int]$items.Count
        foreach ($it in $items) { try { $bytes += [int64]$it.Size } catch {} }
    } catch {
        $err = [string]$_.Exception.Message
        if (-not $err) { $err = 'Не удалось получить сведения о корзине.' }
        $cnt = 0
        $bytes = [int64]0
    }
    return [pscustomobject]@{ Count = $cnt; Bytes = $bytes; Error = $err }
}

function Remove-ItemCounted($Item) {
    $result = [pscustomobject]@{
        Ok = $false
        Bytes = [int64]0
        Message = ''
        AccessDenied = $false
        Count = 0
        TotalCount = 0
    }
    if ($null -eq $Item -or -not $Item.FullName) {
        $result.Message = 'Некорректный элемент.'
        return $result
    }
    $path = [string]$Item.FullName
    $isContainer = $false
    try { $isContainer = [bool]$Item.PSIsContainer } catch {}
    $attr = $null
    try { $attr = [int]$Item.Attributes } catch {}
    if ($null -eq $attr) {
        try { $attr = [int][System.IO.File]::GetAttributes($path) } catch {}
    }
    if ($null -eq $attr) {
        $result.Message = 'Не удалось прочитать атрибуты элемента (нет доступа).'
        $result.AccessDenied = $true
        return $result
    }
    if (($attr -band [int][System.IO.FileAttributes]::Directory) -ne 0) { $isContainer = $true }
    if (($attr -band [int][System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        $result.Message = 'Пропущено: символическая ссылка или точка подключения.'
        return $result
    }
    $initialSize = [int64]0
    $initialCount = 0
    if ($isContainer) {
        $tree = Find-TreeReparse -Path $path
        if ($tree.HasReparse) {
            $result.Message = 'Пропущено: внутри папки есть символическая ссылка или точка подключения (' + $tree.ReparsePath + ').'
            return $result
        }
        if (-not $tree.Complete) {
            $result.Message = 'Не удалось проверить папку на наличие символических ссылок (нет доступа).'
            $result.AccessDenied = [bool]$tree.AccessDenied
            if (-not $tree.AccessDenied) { $result.Message = 'Не удалось проверить папку на наличие символических ссылок.' }
            return $result
        }
        $initialSize = [int64]$tree.Bytes
        $initialCount = [int]$tree.FileCount
        $result.TotalCount = $initialCount
    } else {
        $initialCount = 1
        $result.TotalCount = 1
        try {
            $fi = New-Object System.IO.FileInfo -ArgumentList $path
            if ($fi.Exists) { $initialSize = [int64]$fi.Length }
        } catch {}
        if (($attr -band [int][System.IO.FileAttributes]::ReadOnly) -ne 0) {
            try {
                $newAttr = [System.IO.FileAttributes]($attr -band (-bnot [int][System.IO.FileAttributes]::ReadOnly))
                [System.IO.File]::SetAttributes($path, $newAttr)
            } catch {}
        }
    }
    try {
        Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop
        $result.Ok = $true
        $result.Bytes = $initialSize
        $result.Count = $initialCount
        return $result
    } catch {
        $ex = $_.Exception
        $msg = [string]$ex.Message
        $denied = Test-AccessDeniedError -Exception $ex -Text $msg
        if (-not (Test-Path -LiteralPath $path)) {
            $result.Ok = $true
            $result.Bytes = $initialSize
            $result.Count = $initialCount
            return $result
        }
        $remaining = [int64]-1
        if ($isContainer) {
            $afterTree = Find-TreeReparse -Path $path
            if ($afterTree.Complete -and -not $afterTree.HasReparse) { $remaining = [int64]$afterTree.Bytes }
        } else {
            try {
                $fi2 = New-Object System.IO.FileInfo -ArgumentList $path
                if ($fi2.Exists) { $remaining = [int64]$fi2.Length }
            } catch {}
        }
        $freed = [int64]0
        if ($remaining -ge 0) {
            $freed = $initialSize - $remaining
            if ($freed -lt 0) { $freed = 0 }
        }
        $result.Ok = $false
        $result.Bytes = $freed
        $result.Message = $msg
        $result.AccessDenied = $denied
        return $result
    }
}

function Get-FriendlyCleanError {
    param([string]$RawError)
    if (-not $RawError) { return '' }
    if (Test-AccessDeniedMessage $RawError) {
        return 'Файлы защищены системой или правами доступа. Перезагрузите компьютер и повторите очистку.'
    }
    if ($RawError -match '(?i)(символическая ссылка|точка подключения|reparse|Пропущено:)') {
        return 'Некоторые элементы пропущены: внутри папок найдены символические ссылки или точки подключения — для безопасности они не удаляются.'
    }
    if ($RawError -match '(?i)(используется|used by another process|being used|is being used|cannot access the file|process cannot access|занят|locked|блокирован)') {
        return 'Файлы используются другой программой (например, браузером или антивирусом). Закройте её и повторите очистку.'
    }
    return 'Не удалось удалить часть файлов. Перезагрузите компьютер и повторите очистку.'
}

function Invoke-TakeOwnershipTool {
    param([string]$Path, [bool]$Recurse, [string]$TakeownPath, [string]$IcaclsPath, [bool]$HasTakeown, [bool]$HasIcacls)
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $anyOk = $false
    $lastCode = $null
    try {
        if ($HasTakeown) {
            try {
                $args1 = @('/F', $Path, '/A')
                if ($Recurse) { $args1 += @('/R', '/D', 'Y') }
                $out1 = & $TakeownPath @args1 2>&1
                $code1 = $LASTEXITCODE
                $lastCode = $code1
                if ($code1 -eq 0) { $anyOk = $true }
            } catch { $lastCode = -1 }
        }
        if ($HasIcacls) {
            try {
                $args2 = @($Path, '/grant', '*S-1-5-32-544:F')
                if ($Recurse) { $args2 += '/T' }
                $args2 += @('/C', '/Q')
                $out2 = & $IcaclsPath @args2 2>&1
                $code2 = $LASTEXITCODE
                $lastCode = $code2
                if ($code2 -eq 0) { $anyOk = $true }
            } catch { $lastCode = -1 }
        }
        if (-not $anyOk -and $null -ne $lastCode) {
            $script:LastOwnershipError = 'takeown/icacls завершились с кодом ' + $lastCode + '.'
        }
        return $anyOk
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Invoke-TakeOwnership {
    param([string]$Path)
    $script:LastOwnershipError = ''
    if (-not $script:IsAdmin) { $script:LastOwnershipError = 'Нужны права администратора.'; return $false }
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if (Test-PathIsReparse $Path) {
        $script:LastOwnershipError = 'Пропущено: путь является символической ссылкой или точкой подключения.'
        return $false
    }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $takeown = Join-Path $env:WINDIR 'System32\takeown.exe'
        $icacls = Join-Path $env:WINDIR 'System32\icacls.exe'
        $hasTakeown = Test-Path -LiteralPath $takeown
        $hasIcacls = Test-Path -LiteralPath $icacls
        if (-not $hasTakeown -and -not $hasIcacls) {
            $script:LastOwnershipError = 'Утилиты takeown/icacls не найдены.'
            return $false
        }
        $isDir = $false
        try { $isDir = [System.IO.Directory]::Exists($Path) } catch {}
        if ($isDir) {
            $tree = Find-TreeReparse -Path $Path
            $guard = 0
            while ((-not $tree.Complete) -and $tree.AccessDenied -and (-not $tree.HasReparse) -and $tree.InaccessiblePath -and $guard -lt 5) {
                $guard++
                $sub = [string]$tree.InaccessiblePath
                if ([string]::IsNullOrWhiteSpace($sub)) { break }
                if (Test-PathIsReparse $sub) {
                    $script:LastOwnershipError = 'Пропущено: внутри папки есть символическая ссылка или точка подключения.'
                    return $false
                }
                $null = Invoke-TakeOwnershipTool -Path $sub -Recurse:$false -TakeownPath $takeown -IcaclsPath $icacls -HasTakeown $hasTakeown -HasIcacls $hasIcacls
                $next = Find-TreeReparse -Path $Path
                if ($next.InaccessiblePath -eq $tree.InaccessiblePath -and $next.Complete -eq $tree.Complete) {
                    $tree = $next
                    break
                }
                $tree = $next
            }
            if ($tree.HasReparse) {
                $script:LastOwnershipError = 'Пропущено: внутри папки обнаружена символическая ссылка или точка подключения (' + $tree.ReparsePath + ').'
                return $false
            }
            if (-not $tree.Complete) {
                $script:LastOwnershipError = 'Не удалось полностью проверить папку на символические ссылки — смена владельца отменена.'
                return $false
            }
        }
        $ok = Invoke-TakeOwnershipTool -Path $Path -Recurse:$isDir -TakeownPath $takeown -IcaclsPath $icacls -HasTakeown $hasTakeown -HasIcacls $hasIcacls
        if (-not $ok) {
            if (-not $script:LastOwnershipError) { $script:LastOwnershipError = 'Не удалось изменить владельца или права доступа.' }
            return $false
        }
        return $true
    } catch {
        $script:LastOwnershipError = [string]$_.Exception.Message
        return $false
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Remove-ProtectedItem {
    param($Item)
    $first = Remove-ItemCounted $Item
    if ($first.Ok) { return $first }
    if (-not $first.AccessDenied) { return $first }
    if (-not $script:IsAdmin) {
        $first.Message = ($first.Message + ' (нужны права администратора)').Trim()
        return $first
    }
    try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    $script:LastOwnershipError = ''
    $owned = Invoke-TakeOwnership -Path ([string]$Item.FullName)
    if (-not $owned) {
        if ($script:LastOwnershipError) { $first.Message = ($first.Message + ' ' + $script:LastOwnershipError).Trim() }
        else { $first.Message = ($first.Message + ' Не удалось изменить владельца или права доступа.').Trim() }
        return $first
    }
    $second = Remove-ItemCounted $Item
    $totalBytes = [int64]$first.Bytes + [int64]$second.Bytes
    $totalCount = 0
    if ($first.TotalCount -gt 0) { $totalCount = [int]$first.TotalCount }
    elseif ($second.TotalCount -gt 0) { $totalCount = [int]$second.TotalCount }
    if ($second.Ok) {
        return [pscustomobject]@{ Ok = $true; Bytes = $totalBytes; Message = ''; AccessDenied = $false; Count = $totalCount; TotalCount = $totalCount }
    }
    $path = [string]$Item.FullName
    $isContainer = $false
    try { $isContainer = [System.IO.Directory]::Exists($path) } catch {}
    if (-not $isContainer) {
        try { if (($Item.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0) { $isContainer = $true } } catch {}
    }
    if ($isContainer -and (Test-Path -LiteralPath $path)) {
        $treeNow = Find-TreeReparse -Path $path
        if ($treeNow.HasReparse) {
            $second.Message = 'После смены владельца внутри папки обнаружена символическая ссылка или точка подключения — рекурсивное удаление отменено.'
            $second.AccessDenied = $false
        } elseif ($treeNow.Complete) {
            $remBefore = [int64]$treeNow.Bytes
            $deletedByDotNet = $false
            try {
                [System.IO.Directory]::Delete($path, $true)
                $deletedByDotNet = -not (Test-Path -LiteralPath $path)
            } catch {
                $deletedByDotNet = -not (Test-Path -LiteralPath $path)
                if (-not $deletedByDotNet) {
                    $afterTree = Find-TreeReparse -Path $path
                    if ($afterTree.Complete -and -not $afterTree.HasReparse) {
                        $delta = $remBefore - [int64]$afterTree.Bytes
                        if ($delta -gt 0) { $second.Bytes = [int64]$second.Bytes + $delta }
                    }
                }
            }
            if ($deletedByDotNet) {
                $finalBytes = $totalBytes + $remBefore
                return [pscustomobject]@{ Ok = $true; Bytes = $finalBytes; Message = ''; AccessDenied = $false; Count = $totalCount; TotalCount = $totalCount }
            }
        }
    }
    $finalBytes2 = [int64]$first.Bytes + [int64]$second.Bytes
    return [pscustomobject]@{
        Ok = $false
        Bytes = $finalBytes2
        Message = ('Не удалось удалить после смены владельца: ' + $second.Message).Trim()
        AccessDenied = [bool]$second.AccessDenied
        Count = 0
        TotalCount = $totalCount
    }
}

function Get-CategoryTargets {
    param($Def)
    $targets = New-Object 'System.Collections.Generic.List[object]'
    $kind = [string]$Def.Kind
    if ($kind -eq 'browsercache') {
        $roots = @(
            (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data'),
            (Join-Path $env:LOCALAPPDATA 'Yandex\YandexBrowser\User Data'),
            (Join-Path $env:LOCALAPPDATA 'BraveSoftware\Brave-Browser\User Data')
        )
        $cacheSubs = @('Cache', 'Code Cache', 'GPUCache', 'GrShaderCache', 'GrShaderCache\GPUCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache', 'Service Worker\CacheStorage', 'Service Worker\ScriptCache')
        foreach ($root in $roots) {
            if (-not $root) { continue }
            try { if (-not (Test-Path -LiteralPath $root)) { continue } } catch { continue }
            if (Test-PathIsReparse $root) { continue }
            $profiles = @()
            try {
                $profiles = @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue | Where-Object {
                    (-not (Test-PathIsReparse -Path ([string]$_.FullName))) -and ($_.Name -eq 'Default' -or $_.Name -like 'Profile *')
                })
            } catch { $profiles = @() }
            foreach ($pr in $profiles) {
                if (Test-PathIsReparse ([string]$pr.FullName)) { continue }
                foreach ($sub in $cacheSubs) {
                    $p = Join-Path $pr.FullName $sub
                    if (Test-PathIsReparse $p) { continue }
                    try {
                        if (Test-Path -LiteralPath $p -PathType Container) {
                            $targets.Add([pscustomobject]@{ Mode = 'all'; Path = [string]$p; Cutoff = $null })
                        }
                    } catch {}
                }
            }
        }
        try {
            $ffRoot = Join-Path $env:LOCALAPPDATA 'Mozilla\Firefox\Profiles'
            if ((Test-Path -LiteralPath $ffRoot) -and -not (Test-PathIsReparse $ffRoot)) {
                foreach ($pr in @(Get-ChildItem -LiteralPath $ffRoot -Directory -Force -ErrorAction SilentlyContinue)) {
                    if (Test-PathIsReparse ([string]$pr.FullName)) { continue }
                    $p = Join-Path $pr.FullName 'cache2'
                    if (Test-PathIsReparse $p) { continue }
                    try {
                        if (Test-Path -LiteralPath $p -PathType Container) {
                            $targets.Add([pscustomobject]@{ Mode = 'all'; Path = [string]$p; Cutoff = $null })
                        }
                    } catch {}
                }
            }
        } catch {}
        return $targets.ToArray()
    }
    if ($kind -eq 'old') {
        $cut = (Get-Date).AddHours(-[double]$Def.Hours).ToUniversalTime()
        foreach ($p in @($Def.Paths)) {
            if (-not $p) { continue }
            $sp = [string]$p
            if (Test-PathIsReparse $sp) { continue }
            $targets.Add([pscustomobject]@{ Mode = 'old'; Path = $sp; Cutoff = $cut })
        }
        return $targets.ToArray()
    }
    if ($kind -eq 'cachefiles') {
        $cut = (Get-Date).AddDays(-[double]$Def.Days).ToUniversalTime()
        foreach ($p in @($Def.Paths)) {
            if (-not $p) { continue }
            $sp = [string]$p
            if (Test-PathIsReparse $sp) { continue }
            $targets.Add([pscustomobject]@{ Mode = 'cachefiles'; Path = $sp; Cutoff = $cut })
        }
        return $targets.ToArray()
    }
    if ($kind -eq 'all') {
        foreach ($p in @($Def.Paths)) {
            if (-not $p) { continue }
            $sp = [string]$p
            if (Test-PathIsReparse $sp) { continue }
            $targets.Add([pscustomobject]@{ Mode = 'all'; Path = $sp; Cutoff = $null })
        }
        return $targets.ToArray()
    }
    return @()
}

function Measure-Category {
    param($Def)
    $accessDenied = $false
    $unknown = $false
    $errText = ''
    if ($Def.Kind -eq 'recycle') {
        $ri = Get-RecycleInfo
        if ($ri.Error) {
            $unknown = $true
            $errText = [string]$ri.Error
        }
        return [pscustomobject]@{ Bytes = [int64]$ri.Bytes; Count = [int]$ri.Count; AccessDenied = $false; Unknown = $unknown; Error = $errText }
    }
    $bytes = [int64]0
    $count = 0
    foreach ($t in (Get-CategoryTargets $Def)) {
        if (-not $t -or -not $t.Path) { continue }
        if (Test-PathIsReparse ([string]$t.Path)) { $unknown = $true; continue }
        try {
            if ($t.Mode -eq 'old') {
                $cut = Convert-ToUtcTime ([datetime]$t.Cutoff)
                $usedNative = $false
                try {
                    $st = [MultiCleanNative]::ScanOldFiles([string]$t.Path, $cut)
                    if ($null -ne $st) {
                        $bytes += [int64]$st.Bytes
                        $count += [int]$st.Count
                        $usedNative = $true
                    }
                } catch { $usedNative = $false }
                if (-not $usedNative) {
                    $tree = Get-OldTreeData -Path ([string]$t.Path) -CutoffUtc $cut
                    $bytes += [int64]$tree.Bytes
                    $count += [int]$tree.Count
                    if ($tree.AccessDenied) { $accessDenied = $true; $unknown = $true }
                }
                if (-not (Test-DirectoryListable ([string]$t.Path))) { $accessDenied = $true; $unknown = $true }
            } elseif ($t.Mode -eq 'all') {
                try {
                    $st = [MultiCleanNative]::ScanDirectory([string]$t.Path)
                    if ($null -ne $st) {
                        $bytes += [int64]$st.Bytes
                        $count += [int]$st.Count
                    }
                } catch {
                    if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
                    $unknown = $true
                }
                if (-not (Test-DirectoryListable ([string]$t.Path))) { $accessDenied = $true; $unknown = $true }
            } elseif ($t.Mode -eq 'cachefiles') {
                try {
                    if (Test-Path -LiteralPath $t.Path) {
                        $files = @(Get-ChildItem -LiteralPath $t.Path -File -Force -ErrorAction Stop | Where-Object {
                            ($_.Name -match '^(thumbcache|iconcache)_.*\.db$') -and ($_.LastWriteTimeUtc -lt $t.Cutoff) -and (($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0)
                        })
                        foreach ($f in $files) { $bytes += [int64]$f.Length; $count++ }
                    }
                } catch {
                    if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
                    $unknown = $true
                }
            }
        } catch {
            if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
            $unknown = $true
        }
    }
    return [pscustomobject]@{ Bytes = $bytes; Count = $count; AccessDenied = $accessDenied; Unknown = $unknown }
}

function Clear-Target {
    param($Target)
    $freed = [int64]0
    $ok = 0
    $fail = 0
    $errors = @()
    $accessDenied = $false
    if ($null -eq $Target -or -not $Target.Path) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Errors = @(); AccessDenied = $false }
    }
    $path = [string]$Target.Path
    if (-not (Test-Path -LiteralPath $path)) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Errors = @(); AccessDenied = $false }
    }
    if (Test-PathIsReparse $path) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Errors = @(); AccessDenied = $false; Skipped = 1 }
    }
    if ($Target.Mode -eq 'old') {
        $cut = Convert-ToUtcTime ([datetime]$Target.Cutoff)
        $tree = Get-OldTreeData -Path $path -CutoffUtc $cut
        if ($tree.AccessDenied) {
            $accessDenied = $true
            $fail++
            if ($errors.Count -lt 3) {
                $where = $path
                if ($tree.InaccessiblePath) { $where = $path + ' (' + $tree.InaccessiblePath + ')' }
                $errors += ('Нет доступа к части папки: ' + $where)
            }
        }
        foreach ($f in $tree.Files) {
            $r = Remove-ProtectedItem $f
            $freed += [int64]$r.Bytes
            if ($r.Ok) {
                $c = [int]$r.Count
                if ($c -le 0) { $c = 1 }
                $ok += $c
            } else {
                $fail++
                if ($r.AccessDenied) { $accessDenied = $true }
                if ($errors.Count -lt 3 -and $r.Message) { $errors += ($f.FullName + ': ' + $r.Message) }
            }
            try { [System.Windows.Forms.Application]::DoEvents() } catch {}
        }
        for ($i = $tree.Dirs.Count - 1; $i -ge 0; $i--) {
            try {
                $d = $tree.Dirs[$i]
                if ($d -and $d.FullName) {
                    $dp = [string]$d.FullName
                    if (-not (Test-PathIsReparse $dp)) {
                        if ([System.IO.Directory]::Exists($dp)) { [System.IO.Directory]::Delete($dp, $false) }
                    }
                }
            } catch {}
        }
        return @{ Ok = $ok; Fail = $fail; Bytes = $freed; Errors = @($errors); AccessDenied = $accessDenied }
    }
    $items = @()
    if ($Target.Mode -eq 'all') {
        try {
            $items = @(Get-ChildItem -LiteralPath $path -Force -ErrorAction Stop)
        } catch {
            if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
            $errors += ($path + ': ' + [string]$_.Exception.Message)
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Errors = @($errors); AccessDenied = $accessDenied }
        }
    } elseif ($Target.Mode -eq 'cachefiles') {
        $cut = Convert-ToUtcTime ([datetime]$Target.Cutoff)
        try {
            $items = @(Get-ChildItem -LiteralPath $path -File -Force -ErrorAction Stop | Where-Object {
                ($_.Name -match '^(thumbcache|iconcache)_.*\.db$') -and ($_.LastWriteTimeUtc -lt $cut) -and (($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0)
            })
        } catch {
            if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
            $errors += ($path + ': ' + [string]$_.Exception.Message)
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Errors = @($errors); AccessDenied = $accessDenied }
        }
    }
    foreach ($i in $items) {
        $r = Remove-ProtectedItem $i
        $freed += [int64]$r.Bytes
        if ($r.Ok) {
            $c = [int]$r.Count
            if ($c -le 0) { $c = 1 }
            $ok += $c
        } else {
            $fail++
            if ($r.AccessDenied) { $accessDenied = $true }
            if ($errors.Count -lt 3 -and $r.Message) { $errors += ($i.FullName + ': ' + $r.Message) }
        }
        try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed; Errors = @($errors); AccessDenied = $accessDenied }
}

function Clear-Category {
    param($Def)
    if ($Def.Kind -eq 'recycle') {
        $before = Get-RecycleInfo
        if ($before.Error) {
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Empty = $false; Error = [string]$before.Error }
        }
        if ($before.Count -eq 0) {
            return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Empty = $true }
        }
        $cmd = Get-Command -Name 'Clear-RecycleBin' -ErrorAction SilentlyContinue
        if (-not $cmd) {
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Empty = $false; Error = 'Очистка корзины недоступна: командлет Clear-RecycleBin не найден в системе.' }
        }
        $clearOk = $false
        $clearErr = ''
        try {
            Clear-RecycleBin -Force -Confirm:$false -ErrorAction Stop
            $clearOk = $true
        } catch {
            $clearErr = [string]$_.Exception.Message
            if (-not $clearErr) { $clearErr = 'Не удалось очистить корзину.' }
        }
        Start-Sleep -Milliseconds 100
        $after = Get-RecycleInfo
        if ($after.Error) {
            if ($clearOk) {
                return @{ Ok = [int]$before.Count; Fail = 0; Bytes = [int64]$before.Bytes; Empty = $false }
            }
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Empty = $false; Error = $clearErr }
        }
        $removedCount = [int]$before.Count - [int]$after.Count
        if ($removedCount -lt 0) { $removedCount = 0 }
        $removedBytes = [int64]$before.Bytes - [int64]$after.Bytes
        if ($removedBytes -lt 0) { $removedBytes = [int64]0 }
        if ($clearOk -and $after.Count -eq 0) {
            return @{ Ok = [int]$before.Count; Fail = 0; Bytes = [int64]$before.Bytes; Empty = $false }
        }
        if ($clearOk) {
            return @{ Ok = $removedCount; Fail = [int]$after.Count; Bytes = $removedBytes; Empty = $false; Error = 'Часть элементов корзины не удалось удалить (возможно, они используются другой программой).' }
        }
        return @{ Ok = $removedCount; Fail = 1; Bytes = $removedBytes; Empty = $false; Error = $clearErr }
    }
    $ok = 0
    $fail = 0
    $freed = [int64]0
    $errors = @()
    $accessDenied = $false
    foreach ($t in (Get-CategoryTargets $Def)) {
        $r = Clear-Target $t
        $ok += [int]$r.Ok
        $fail += [int]$r.Fail
        $freed += [int64]$r.Bytes
        if ($r.ContainsKey('AccessDenied') -and $r.AccessDenied) { $accessDenied = $true }
        if ($r.Errors) {
            foreach ($e in $r.Errors) {
                if ($errors.Count -lt 3) { $errors += [string]$e }
            }
        }
    }
    $res = @{ Ok = $ok; Fail = $fail; Bytes = $freed; Empty = $false }
    if ($accessDenied) { $res.AccessDenied = $true }
    if ($errors.Count -gt 0) { $res.Error = ($errors -join '; ') }
    return $res
}

function Clear-OldInDir {
    param([string]$Path, [datetime]$Cutoff)
    $freed = [int64]0
    $ok = 0
    $fail = 0
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0 }
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0 }
    }
    if (Test-PathIsReparse $Path) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0 }
    }
    $cut = Convert-ToUtcTime $Cutoff
    $tree = Get-OldTreeData -Path $Path -CutoffUtc $cut
    foreach ($f in $tree.Files) {
        $r = Remove-ProtectedItem $f
        $freed += [int64]$r.Bytes
        if ($r.Ok) {
            $c = [int]$r.Count
            if ($c -le 0) { $c = 1 }
            $ok += $c
        } else { $fail++ }
        try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    }
    for ($i = $tree.Dirs.Count - 1; $i -ge 0; $i--) {
        try {
            $d = $tree.Dirs[$i]
            if ($d -and $d.FullName) {
                $dp = [string]$d.FullName
                if (-not (Test-PathIsReparse $dp)) {
                    if ([System.IO.Directory]::Exists($dp)) { [System.IO.Directory]::Delete($dp, $false) }
                }
            }
        } catch {}
    }
    $res = @{ Ok = $ok; Fail = $fail; Bytes = $freed }
    if ($tree.AccessDenied) { $res.AccessDenied = $true }
    return $res
}

function Get-WindowsOldBytes {
    try {
        if (Test-PathIsReparse 'C:\Windows.old') { return [int64]0 }
        if (Test-Path -LiteralPath 'C:\Windows.old') { return [int64]([MultiCleanNative]::ScanDirectory('C:\Windows.old').Bytes) }
    } catch {}
    return [int64]0
}

function Enter-HistoryMutex {
    try {
        $m = New-Object System.Threading.Mutex -ArgumentList $false, 'Local\MultiCleanHistory'
        $acquired = $false
        try { $acquired = $m.WaitOne(2000) }
        catch [System.Threading.AbandonedMutexException] { $acquired = $true }
        if ($acquired) { return $m }
        try { $m.Dispose() } catch {}
        return $null
    } catch { return $null }
}

function Exit-HistoryMutex {
    param($Mutex)
    if ($null -ne $Mutex) {
        try { $Mutex.ReleaseMutex() } catch {}
        try { $Mutex.Dispose() } catch {}
    }
}

function Read-HistoryLines {
    $result = New-Object 'System.Collections.Generic.List[string]'
    try {
        if (Test-Path -LiteralPath $script:HistoryPath) {
            $raw = [System.IO.File]::ReadAllLines($script:HistoryPath, [System.Text.Encoding]::UTF8)
            foreach ($line in $raw) {
                if ($null -ne $line -and $line.Trim() -ne '') { $result.Add($line) }
            }
        }
    } catch {}
    $arr = [string[]]$result.ToArray()
    return $arr
}

function Write-HistoryLines {
    param([string[]]$Lines)
    $dir = Split-Path -Path $script:HistoryPath -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $utf8 = New-Object System.Text.UTF8Encoding -ArgumentList $false
    if ($null -eq $Lines) { $Lines = [string[]]@() }
    $tmp = $script:HistoryPath + '.tmp.' + $PID
    try {
        [System.IO.File]::WriteAllLines($tmp, $Lines, $utf8)
        if (Test-Path -LiteralPath $script:HistoryPath) {
            try { [System.IO.File]::Replace($tmp, $script:HistoryPath, $null) }
            catch {
                [System.IO.File]::Copy($tmp, $script:HistoryPath, $true)
                try { [System.IO.File]::Delete($tmp) } catch {}
            }
        } else {
            [System.IO.File]::Move($tmp, $script:HistoryPath)
        }
    } catch {
        try { if (Test-Path -LiteralPath $tmp) { [System.IO.File]::Delete($tmp) } } catch {}
        throw
    }
}

function Add-HistoryEntry {
    param([string]$Action, [int64]$Freed, [int]$Ok, [int]$Fail, [string]$Details = '')
    $m = Enter-HistoryMutex
    try {
        $now = Get-Date
        $entry = [ordered]@{
            time = $now.ToString('yyyy-MM-dd HH:mm:ss')
            timeUtc = $now.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            timeWithOffset = $now.ToString('yyyy-MM-ddTHH:mm:sszzz')
            action = $Action
            freed = $Freed
            ok = $Ok
            fail = $Fail
            details = $Details
        }
        $json = $entry | ConvertTo-Json -Compress
        $lines = @(Read-HistoryLines)
        $lines += [string]$json
        if ($lines.Count -gt $script:HistoryMaxEntries) {
            $start = $lines.Count - $script:HistoryMaxEntries
            $lines = @($lines[$start..($lines.Count - 1)])
        }
        Write-HistoryLines -Lines ([string[]]$lines)
    } catch {} finally { Exit-HistoryMutex $m }
}

function Get-HistoryEntries {
    $parsed = New-Object 'System.Collections.Generic.List[object]'
    $m = Enter-HistoryMutex
    try {
        $lines = @(Read-HistoryLines)
        foreach ($line in $lines) {
            if ($null -eq $line -or $line.Trim() -eq '') { continue }
            try {
                $obj = $line | ConvertFrom-Json
                if ($null -ne $obj) { $parsed.Add($obj) }
            } catch {}
        }
    } catch {} finally { Exit-HistoryMutex $m }
    $arr = $parsed.ToArray()
    if ($arr.Count -gt $script:HistoryMaxEntries) {
        $start = $arr.Count - $script:HistoryMaxEntries
        $arr = @($arr[$start..($arr.Count - 1)])
    }
    return $arr
}

function Clear-HistoryFile {
    $m = Enter-HistoryMutex
    try {
        if (Test-Path -LiteralPath $script:HistoryPath) { Remove-Item -LiteralPath $script:HistoryPath -Force -ErrorAction Stop }
    } catch {} finally { Exit-HistoryMutex $m }
}

function Get-PowerPlans {
    $list = @()
    try {
        $out = & powercfg /list 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $out) { return @() }
        foreach ($line in @($out)) {
            $s = [string]$line
            if ($s -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
                $guid = $Matches[1].ToLowerInvariant()
                $name = ''
                if ($s -match '\(([^()]*)\)') { $name = $Matches[1].Trim() }
                $active = ($s.TrimEnd() -match '\*\s*$')
                $list += [pscustomobject]@{ Guid = $guid; Name = $name; Active = $active }
            }
        }
    } catch {}
    return @($list)
}

function Get-ActivePowerPlan {
    try {
        $out = & powercfg /getactivescheme 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            $s = ($out | Out-String).Trim()
            if ($s -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s*(?:\((.*)\))?') {
                $guid = $Matches[1]
                $name = ''
                if ($Matches.ContainsKey(2) -and $Matches[2]) { $name = $Matches[2].Trim().TrimEnd('*').Trim() }
                return [pscustomobject]@{ Guid = $guid; Name = $name; Raw = $s }
            }
        }
    } catch {}
    return [pscustomobject]@{ Guid = ''; Name = 'Неизвестно'; Raw = '' }
}

$script:PowerPlanBalanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$script:PowerPlanHigh = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'

function Set-PowerPlan {
    param([string]$Guid)
    if ([string]::IsNullOrWhiteSpace($Guid)) {
        return @{ Ok = $false; Message = 'Не указан идентификатор схемы питания.' }
    }
    $g = $Guid.Trim().Trim([char[]]'{}').ToLowerInvariant()
    $plans = @(Get-PowerPlans)
    if ($plans.Count -gt 0) {
        $found = $null
        foreach ($p in $plans) {
            if ($p.Guid -eq $g) { $found = $p; break }
        }
        if ($null -eq $found) {
            $msg = 'Схема питания с указанным идентификатором не найдена в системе.'
            if ($g -eq $script:PowerPlanHigh) { $msg = 'Схема питания «Высокая производительность» не найдена в системе. Возможно, она скрыта или недоступна на этом компьютере.' }
            elseif ($g -eq $script:PowerPlanBalanced) { $msg = 'Схема питания «Сбалансированная» не найдена в системе.' }
            return @{ Ok = $false; Message = $msg; NotFound = $true }
        }
    }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & powercfg /setactive $g 2>&1
        $code = $LASTEXITCODE
        $text = (($out | Out-String).Trim())
        if ($code -ne 0) {
            if (-not $text) { $text = 'powercfg завершился с кодом ' + $code + '.' }
            return @{ Ok = $false; Message = $text }
        }
        $active = Get-ActivePowerPlan
        if ($active.Guid -and ($active.Guid.ToLowerInvariant() -ne $g)) {
            return @{ Ok = $false; Message = 'План питания не изменился: активной осталась другая схема.' }
        }
        return @{ Ok = $true; Message = '' }
    } catch {
        return @{ Ok = $false; Message = [string]$_.Exception.Message }
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Invoke-RamTrim {
    $before = Get-MemoryInfo
    [int]$trimmed = 0
    [long]$reportedFreed = 0
    $trimOk = $false
    try {
        $reportedFreed = [MultiCleanNative]::TrimWorkingSets([ref]$trimmed)
        $trimOk = $true
    } catch {}
    Start-Sleep -Milliseconds 250
    $after = Get-MemoryInfo
    $freed = [int64]$reportedFreed
    if ($freed -lt 0) { $freed = 0 }
    if (-not $trimOk) {
        $freedByMem = [int64](($before.Used - $after.Used) * 1GB)
        if ($freedByMem -lt 0) { $freedByMem = 0 }
        $freed = $freedByMem
    }
    return [pscustomobject]@{ Trimmed = $trimmed; FreedBytes = [int64]$freed; Before = $before.Used; After = $after.Used }
}


# ===== part2b.ps1 =====

if ($SelfTest) {
    $h = Get-HealthData
    Write-Output ("Health: score=" + $h.Score + " status=" + $h.Status)
    Write-Output ("OS=" + $h.OsName + " build=" + $h.OsBuild + " | CPU=" + $h.CpuName + " (" + $h.CpuCores + "c/" + $h.CpuThreads + "t) load=" + $h.CpuLoad + "% | RAM=" + $h.RamUsed + "/" + $h.RamTotal + " GB (" + $h.RamPct + "%)")
    Write-Output ("Disk free=" + [math]::Round($h.DiskFree / 1GB, 2) + " GB (" + $h.DiskFreePct + "%) model=" + $h.DiskModel + " | GPU=" + $h.GpuNames)
    Write-Output ("Defender=" + $h.Defender + " Firewall=" + $h.Firewall + " PendingReboot=" + $h.PendingReboot + " WindowsOld=" + $h.WindowsOld + " Net=" + $h.Network)
    Write-Output ("Uptime=" + $h.UptimeText + " | LastUpdate=" + $h.LastUpdate)
    $bDef = $script:CleanupDefs | Where-Object { $_.Key -eq 'BrowserCaches' } | Select-Object -First 1
    $bSize = [int64]0
    if ($bDef) { $bSize = [int64](Measure-Category $bDef).Bytes }
    Write-Output ("BrowserCache=" + (Format-Bytes $bSize))
    $sb = Join-Path $env:TEMP ("MultiCleanSelfTest_" + $PID)
    New-Item -ItemType Directory -Path $sb -Force | Out-Null
    $oldFile = Join-Path $sb 'old.tmp'
    $newFile = Join-Path $sb 'new.tmp'
    Set-Content -LiteralPath $oldFile -Value 'old'
    Set-Content -LiteralPath $newFile -Value 'new'
    (Get-Item -LiteralPath $oldFile).LastWriteTime = (Get-Date).AddDays(-2)
    $r = Clear-OldInDir $sb (Get-Date).AddHours(-12)
    $pass = ($r.Ok -eq 1) -and (-not (Test-Path -LiteralPath $oldFile)) -and (Test-Path -LiteralPath $newFile)
    Remove-Item -LiteralPath $sb -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output ("SELFTEST_CLEAN Ok=$($r.Ok) Fail=$($r.Fail) Bytes=$($r.Bytes) Pass=$pass")
    exit 0
}


# ===== part3.ps1 =====

if (-not ('MultiCleanDrawing' -as [type])) {
    $refs = @([System.Drawing.Drawing2D.GraphicsPath].Assembly.Location, [System.Windows.Forms.Form].Assembly.Location)
    if ($refs[0] -eq '') { $refs[0] = 'System.Drawing' }
    if ($refs[1] -eq '') { $refs[1] = 'System.Windows.Forms' }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

public static class MultiCleanDrawing
{
    public static GraphicsPath RoundedRect(Rectangle bounds, int radius)
    {
        GraphicsPath path = new GraphicsPath();
        if (radius <= 0 || bounds.Width <= 0 || bounds.Height <= 0)
        {
            path.AddRectangle(bounds);
            return path;
        }
        int d = radius * 2;
        if (d > bounds.Width) d = bounds.Width;
        if (d > bounds.Height) d = bounds.Height;
        path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
        path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
        path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
        path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    public static Region RoundedRegion(int width, int height, int radius)
    {
        using (GraphicsPath p = RoundedRect(new Rectangle(0, 0, width, height), radius))
        {
            return new Region(p);
        }
    }
}

public class RoundButton : Button
{
    private bool _hover;
    private bool _down;
    private bool _active;

    public int CornerRadius { get; set; }
    public Color HoverColor { get; set; }
    public Color PressColor { get; set; }
    public Color DisabledFill { get; set; }
    public Color DisabledText { get; set; }
    public Color BorderColor { get; set; }
    public Color DisabledBorderColor { get; set; }
    public Color FocusColor { get; set; }
    public int BorderThickness { get; set; }
    public ContentAlignment CaptionAlign { get; set; }
    public bool Active { get { return _active; } set { _active = value; Invalidate(); } }

    public RoundButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        CornerRadius = 12;
        BorderThickness = 0;
        HoverColor = Color.Empty;
        PressColor = Color.Empty;
        DisabledFill = Color.Empty;
        DisabledText = Color.Empty;
        BorderColor = Color.Empty;
        DisabledBorderColor = Color.FromArgb(90, 107, 128);
        FocusColor = Color.FromArgb(125, 211, 252);
        CaptionAlign = ContentAlignment.MiddleCenter;
        Cursor = Cursors.Hand;
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; _down = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs mevent) { if (mevent.Button == MouseButtons.Left) { _down = true; Invalidate(); } base.OnMouseDown(mevent); }
    protected override void OnMouseUp(MouseEventArgs mevent) { _down = false; Invalidate(); base.OnMouseUp(mevent); }
    protected override void OnEnabledChanged(EventArgs e) { _hover = false; _down = false; Cursor = Enabled ? Cursors.Hand : Cursors.Default; Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

    protected override void OnPaint(PaintEventArgs pevent)
    {
        Graphics g = pevent.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        Color parentBg = Parent != null ? Parent.BackColor : BackColor;
        g.Clear(parentBg);

        Rectangle rect = new Rectangle(1, 1, Math.Max(1, Width - 3), Math.Max(1, Height - 3));
        Color fill = BackColor;
        if (!Enabled) { if (!DisabledFill.IsEmpty) fill = DisabledFill; }
        else if (_down && !PressColor.IsEmpty) fill = PressColor;
        else if (_hover && !HoverColor.IsEmpty) fill = HoverColor;

        using (GraphicsPath path = MultiCleanDrawing.RoundedRect(rect, CornerRadius))
        {
            using (SolidBrush brush = new SolidBrush(fill)) { g.FillPath(brush, path); }
            if (BorderThickness > 0)
            {
                Color bc = Enabled ? BorderColor : DisabledBorderColor;
                if (bc.IsEmpty) bc = BorderColor;
                if (!bc.IsEmpty)
                {
                    using (Pen pen = new Pen(bc, BorderThickness)) { g.DrawPath(pen, path); }
                }
            }
            if (Focused && ShowFocusCues && Enabled)
            {
                Rectangle fr = new Rectangle(rect.X + 3, rect.Y + 3, Math.Max(1, rect.Width - 6), Math.Max(1, rect.Height - 6));
                Color fc = FocusColor.IsEmpty ? ForeColor : FocusColor;
                using (GraphicsPath fp = MultiCleanDrawing.RoundedRect(fr, Math.Max(1, CornerRadius - 3)))
                using (Pen pen = new Pen(Color.FromArgb(230, fc), 1f))
                {
                    pen.DashStyle = DashStyle.Dot;
                    g.DrawPath(pen, fp);
                }
            }
        }

        Color fg = Enabled ? ForeColor : (!DisabledText.IsEmpty ? DisabledText : ForeColor);
        Rectangle textRect;
        TextFormatFlags flags = TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;
        if (CaptionAlign == ContentAlignment.MiddleLeft)
        {
            flags |= TextFormatFlags.Left;
            textRect = new Rectangle(14, 0, Math.Max(1, Width - 28), Height);
        }
        else if (CaptionAlign == ContentAlignment.MiddleRight)
        {
            flags |= TextFormatFlags.Right;
            textRect = new Rectangle(10, 0, Math.Max(1, Width - 20), Height);
        }
        else
        {
            flags |= TextFormatFlags.HorizontalCenter;
            textRect = new Rectangle(8, 0, Math.Max(1, Width - 16), Height);
        }
        TextRenderer.DrawText(g, Text, Font, textRect, fg, flags);
    }
}

public class ThemedCheckBox : CheckBox
{
    private bool _hover;

    public Color TextColor { get; set; }
    public Color DisabledTextColor { get; set; }
    public Color BoxColor { get; set; }
    public Color BoxBorderColor { get; set; }
    public Color HoverBoxBorderColor { get; set; }
    public Color DisabledBoxColor { get; set; }
    public Color DisabledBoxBorderColor { get; set; }
    public Color CheckedColor { get; set; }
    public Color CheckColor { get; set; }
    public Color DisabledCheckFill { get; set; }
    public Color DisabledCheckBorder { get; set; }
    public Color DisabledCheckColor { get; set; }
    public Color FocusColor { get; set; }

    public ThemedCheckBox()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        FlatStyle = FlatStyle.Flat;
        Cursor = Cursors.Hand;
        AutoCheck = true;
        TextColor = SystemColors.ControlText;
        DisabledTextColor = SystemColors.GrayText;
        BoxColor = SystemColors.Window;
        BoxBorderColor = Color.FromArgb(116, 144, 180);
        HoverBoxBorderColor = Color.FromArgb(37, 99, 235);
        DisabledBoxColor = Color.FromArgb(238, 242, 248);
        DisabledBoxBorderColor = Color.FromArgb(180, 194, 214);
        CheckedColor = Color.FromArgb(37, 99, 235);
        CheckColor = Color.White;
        DisabledCheckFill = Color.FromArgb(184, 198, 218);
        DisabledCheckBorder = Color.FromArgb(138, 157, 184);
        DisabledCheckColor = Color.FromArgb(66, 82, 107);
        FocusColor = Color.FromArgb(37, 99, 235);
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnEnabledChanged(EventArgs e) { _hover = false; Cursor = Enabled ? Cursors.Hand : Cursors.Default; Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnCheckedChanged(EventArgs e) { Invalidate(); base.OnCheckedChanged(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

    protected override void OnPaint(PaintEventArgs pevent)
    {
        Graphics g = pevent.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.Clear(BackColor);

        int box = 18;
        int bx = 2;
        int by = Math.Max(0, (Height - box) / 2);
        Rectangle boxRect = new Rectangle(bx, by, box, box);
        bool on = Checked;

        Color fill = on ? (Enabled ? CheckedColor : DisabledCheckFill) : (Enabled ? BoxColor : DisabledBoxColor);
        Color border = on ? (Enabled ? CheckedColor : DisabledCheckBorder) : (!Enabled ? DisabledBoxBorderColor : (_hover ? HoverBoxBorderColor : BoxBorderColor));

        using (GraphicsPath path = MultiCleanDrawing.RoundedRect(boxRect, 5))
        {
            using (SolidBrush b = new SolidBrush(fill)) { g.FillPath(b, path); }
            using (Pen pen = new Pen(border, 1.5f)) { g.DrawPath(pen, path); }
            if (on)
            {
                Color cc = Enabled ? CheckColor : DisabledCheckColor;
                using (Pen cp = new Pen(cc, 2.2f))
                {
                    cp.StartCap = LineCap.Round;
                    cp.EndCap = LineCap.Round;
                    cp.LineJoin = LineJoin.Round;
                    Point[] pts = new Point[] {
                        new Point(bx + 4, by + 9),
                        new Point(bx + 8, by + 13),
                        new Point(bx + 14, by + 5)
                    };
                    g.DrawLines(cp, pts);
                }
            }
        }

        Color fg = Enabled ? (TextColor.IsEmpty ? ForeColor : TextColor) : (DisabledTextColor.IsEmpty ? ForeColor : DisabledTextColor);
        int textX = bx + box + 10;
        Rectangle textRect = new Rectangle(textX, 0, Math.Max(1, Width - textX - 2), Height);
        TextRenderer.DrawText(g, Text, Font, textRect, fg,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);

        if (Focused && ShowFocusCues && Enabled)
        {
            Rectangle focusRect = new Rectangle(1, 2, Math.Max(1, Width - 3), Math.Max(1, Height - 5));
            Color fc = FocusColor.IsEmpty ? CheckedColor : FocusColor;
            using (Pen fp = new Pen(fc, 1f))
            {
                fp.DashStyle = DashStyle.Dot;
                g.DrawRectangle(fp, focusRect);
            }
        }
    }
}

public class MeterBar : Control
{
    private double _value = 0;

    public double Value
    {
        get { return _value; }
        set { _value = Math.Max(0, Math.Min(100, value)); Invalidate(); }
    }
    public Color BarColor { get; set; }
    public Color TrackColor { get; set; }

    public MeterBar()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BarColor = Color.DodgerBlue;
        TrackColor = Color.Gray;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        Color parentBg = Parent != null ? Parent.BackColor : BackColor;
        g.Clear(parentBg);
        int h = 8;
        int y = (Height - h) / 2;
        int w = Math.Max(1, Width - 1);
        Rectangle track = new Rectangle(0, y, w, h);
        using (GraphicsPath tp = MultiCleanDrawing.RoundedRect(track, 4))
        using (SolidBrush tb = new SolidBrush(TrackColor))
        {
            g.FillPath(tb, tp);
        }
        double pct = _value / 100.0;
        int fw = (int)Math.Round(w * pct);
        if (fw < 2 && _value > 0) fw = 2;
        if (fw > w) fw = w;
        if (fw > 0)
        {
            Rectangle fill = new Rectangle(0, y, fw, h);
            using (GraphicsPath fp = MultiCleanDrawing.RoundedRect(fill, 4))
            using (SolidBrush fb = new SolidBrush(BarColor))
            {
                g.FillPath(fb, fp);
            }
        }
    }
}

public class ScoreGauge : Control
{
    private int _value = 0;
    private string _caption = "";
    private Font _valFont;
    private Font _capFont;

    public int Value
    {
        get { return _value; }
        set { _value = Math.Max(0, Math.Min(100, value)); Invalidate(); }
    }
    public string Caption
    {
        get { return _caption; }
        set { _caption = value ?? ""; Invalidate(); }
    }
    public Color TrackColor { get; set; }
    public Color TextColor { get; set; }
    public Color MutedColor { get; set; }
    public Color GreenColor { get; set; }
    public Color YellowColor { get; set; }
    public Color RedColor { get; set; }
    public Color AccentColor { get; set; }
    public Color AccentCaptionColor { get; set; }
    public Color RedCaptionColor { get; set; }

    public ScoreGauge()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        TrackColor = Color.DarkSlateGray;
        TextColor = Color.White;
        MutedColor = Color.Gray;
        GreenColor = Color.LimeGreen;
        YellowColor = Color.Goldenrod;
        RedColor = Color.IndianRed;
        AccentColor = Color.DodgerBlue;
        AccentCaptionColor = Color.FromArgb(96, 165, 250);
        RedCaptionColor = Color.FromArgb(248, 113, 113);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            if (_valFont != null) { _valFont.Dispose(); _valFont = null; }
            if (_capFont != null) { _capFont.Dispose(); _capFont = null; }
        }
        base.Dispose(disposing);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        Color parentBg = Parent != null ? Parent.BackColor : BackColor;
        g.Clear(parentBg);

        int w = Width;
        int size = Math.Min(w - 44, Height - 50);
        if (size < 64) size = 64;
        int cx = w / 2;
        int rectY = 22;
        Rectangle arcRect = new Rectangle(cx - size / 2, rectY, size, size);
        using (Pen trackPen = new Pen(TrackColor, 11f))
        {
            trackPen.StartCap = LineCap.Round;
            trackPen.EndCap = LineCap.Round;
            g.DrawArc(trackPen, arcRect, 150f, 240f);
        }
        Color col = Value >= 85 ? GreenColor : (Value >= 70 ? AccentColor : (Value >= 50 ? YellowColor : RedColor));
        Color capCol = col;
        if (Value >= 70 && Value < 85) { if (!AccentCaptionColor.IsEmpty) capCol = AccentCaptionColor; }
        else if (Value < 50) { if (!RedCaptionColor.IsEmpty) capCol = RedCaptionColor; }
        float sweep = 240f * (float)Value / 100f;
        if (sweep > 0.5f)
        {
            using (Pen p = new Pen(col, 11f))
            {
                p.StartCap = LineCap.Round;
                p.EndCap = LineCap.Round;
                g.DrawArc(p, arcRect, 150f, sweep);
            }
        }
        if (_valFont == null) _valFont = new Font("Segoe UI", 24, FontStyle.Bold);
        using (SolidBrush brVal = new SolidBrush(TextColor))
        using (StringFormat sf = new StringFormat())
        {
            sf.Alignment = StringAlignment.Center;
            sf.LineAlignment = StringAlignment.Center;
            Rectangle valRect = new Rectangle(0, rectY + size / 2 - 26, w, 52);
            g.DrawString(Value.ToString(), _valFont, brVal, valRect, sf);
        }
        if (!string.IsNullOrEmpty(Caption))
        {
            if (_capFont == null) _capFont = new Font("Segoe UI Semibold", 10, FontStyle.Bold);
            using (SolidBrush brCap = new SolidBrush(capCol))
            using (StringFormat sf2 = new StringFormat())
            {
                sf2.Alignment = StringAlignment.Center;
                sf2.LineAlignment = StringAlignment.Center;
                Rectangle capRect = new Rectangle(0, rectY + size - 8, w, 26);
                g.DrawString(Caption, _capFont, brCap, capRect, sf2);
            }
        }
    }
}

public class SparkChart : Control
{
    private List<double> _cpu = new List<double>();
    private List<double> _ram = new List<double>();
    private const int MaxSamples = 60;
    private Font _legendFont;
    private Font _smallFont;
    private Font _emptyFont;

    public Color BgColor { get; set; }
    public Color GridColor { get; set; }
    public Color TextColor { get; set; }
    public Color MutedColor { get; set; }
    public Color CpuColor { get; set; }
    public Color RamColor { get; set; }

    public SparkChart()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BgColor = Color.FromArgb(27, 36, 51);
        GridColor = Color.FromArgb(43, 55, 74);
        TextColor = Color.White;
        MutedColor = Color.Gray;
        CpuColor = Color.DodgerBlue;
        RamColor = Color.LimeGreen;
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            if (_legendFont != null) { _legendFont.Dispose(); _legendFont = null; }
            if (_smallFont != null) { _smallFont.Dispose(); _smallFont = null; }
            if (_emptyFont != null) { _emptyFont.Dispose(); _emptyFont = null; }
        }
        base.Dispose(disposing);
    }

    public void AddSample(double cpu, double ram)
    {
        if (double.IsNaN(cpu) || cpu < 0) cpu = 0;
        if (cpu > 100) cpu = 100;
        if (double.IsNaN(ram) || ram < 0) ram = 0;
        if (ram > 100) ram = 100;
        _cpu.Add(cpu);
        _ram.Add(ram);
        while (_cpu.Count > MaxSamples) _cpu.RemoveAt(0);
        while (_ram.Count > MaxSamples) _ram.RemoveAt(0);
        Invalidate();
    }

    public void ClearSamples()
    {
        _cpu.Clear();
        _ram.Clear();
        Invalidate();
    }

    private void DrawSeries(Graphics g, List<double> data, Color color, Rectangle plot)
    {
        if (data.Count == 0) return;
        PointF[] pts = new PointF[data.Count];
        int offset = MaxSamples - data.Count;
        for (int i = 0; i < data.Count; i++)
        {
            float x = plot.Left + (float)(offset + i) * plot.Width / (float)(MaxSamples - 1);
            float y = plot.Bottom - (float)(data[i] / 100.0) * plot.Height;
            pts[i] = new PointF(x, y);
        }
        using (Pen p = new Pen(color, 2.2f))
        {
            p.StartCap = LineCap.Round;
            p.EndCap = LineCap.Round;
            p.LineJoin = LineJoin.Round;
            if (pts.Length > 1) g.DrawLines(p, pts);
        }
        using (SolidBrush b = new SolidBrush(color))
        {
            PointF last = pts[pts.Length - 1];
            g.FillEllipse(b, last.X - 3.5f, last.Y - 3.5f, 7f, 7f);
        }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(BgColor);

        if (_legendFont == null) _legendFont = new Font("Segoe UI Semibold", 9, FontStyle.Bold);
        if (_smallFont == null) _smallFont = new Font("Segoe UI", 8);
        if (_emptyFont == null) _emptyFont = new Font("Segoe UI", 9);

        int plotLeft = 38;
        int plotTop = 28;
        int plotRight = 10;
        int plotBottom = 10;
        Rectangle plot = new Rectangle(plotLeft, plotTop, Math.Max(20, Width - plotLeft - plotRight), Math.Max(20, Height - plotTop - plotBottom));

        double lastCpu = _cpu.Count > 0 ? _cpu[_cpu.Count - 1] : 0;
        double lastRam = _ram.Count > 0 ? _ram[_ram.Count - 1] : 0;
        string cpuText = _cpu.Count > 0 ? ("CPU  " + ((int)Math.Round(lastCpu)) + "%") : "CPU  —";
        string ramText = _ram.Count > 0 ? ("RAM  " + ((int)Math.Round(lastRam)) + "%") : "RAM  —";
        using (SolidBrush bCpu = new SolidBrush(CpuColor)) { g.DrawString(cpuText, _legendFont, bCpu, plot.Left, 4); }
        float cpuW = g.MeasureString(cpuText, _legendFont).Width;
        using (SolidBrush bRam = new SolidBrush(RamColor)) { g.DrawString(ramText, _legendFont, bRam, plot.Left + cpuW + 18, 4); }
        using (SolidBrush bMuted = new SolidBrush(MutedColor))
        using (StringFormat sfRight = new StringFormat())
        {
            sfRight.Alignment = StringAlignment.Far;
            sfRight.LineAlignment = StringAlignment.Center;
            g.DrawString("60 с", _smallFont, bMuted, new RectangleF(plot.Right - 60, 6, 60, 16), sfRight);
        }

        using (Pen gridPen = new Pen(GridColor, 1f))
        using (SolidBrush bMuted = new SolidBrush(MutedColor))
        {
            int[] marks = new int[] { 0, 50, 100 };
            for (int i = 0; i < marks.Length; i++)
            {
                int val = marks[i];
                int y = plot.Bottom - (int)Math.Round(plot.Height * (val / 100.0));
                gridPen.DashStyle = (val == 0) ? DashStyle.Solid : DashStyle.Dot;
                g.DrawLine(gridPen, plot.Left, y, plot.Right, y);
                using (StringFormat sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Far;
                    sf.LineAlignment = StringAlignment.Center;
                    g.DrawString(val + "%", _smallFont, bMuted, new RectangleF(0, y - 8, plotLeft - 5, 16), sf);
                }
            }
        }

        DrawSeries(g, _cpu, CpuColor, plot);
        DrawSeries(g, _ram, RamColor, plot);

        if (_cpu.Count == 0 && _ram.Count == 0)
        {
            using (SolidBrush bMuted = new SolidBrush(MutedColor))
            using (StringFormat sfC = new StringFormat())
            {
                sfC.Alignment = StringAlignment.Center;
                sfC.LineAlignment = StringAlignment.Center;
                g.DrawString("Сбор данных…", _emptyFont, bMuted, plot, sfC);
            }
        }
    }
}
'@ -ReferencedAssemblies $refs
}

$script:Themes = @{
    Dark = [ordered]@{
        Bg = '#0d1117'; Sidebar = '#101722'; Panel = '#161d29'; Card = '#1b2433'; CardAlt = '#151e2c'; Row = '#111823'; Border = '#2b374a'
        Text = '#e6edf3'; Muted = '#93a4b8'; Accent = '#3b82f6'; AccentHover = '#4b8ff7'; AccentText = '#ffffff'
        Green = '#22c55e'; Yellow = '#eab308'; Red = '#ef4444'; Blue = '#60a5fa'
        InputBg = '#0a0f17'; LogText = '#c9d1d9'
        LogOk = '#6ee7b7'; LogWarn = '#fcd34d'; LogErr = '#f87171'; LogHead = '#7dd3fc'; LogInfo = '#c9d1d9'
        FocusColor = '#ffffff'; DisabledBorderColor = '#5f7594'
        DisabledCheckFill = '#31465d'; DisabledCheckBorder = '#4d6684'; DisabledCheckColor = '#c4d4e6'
        ButtonBg = '#1f2a3c'; ButtonHover = '#2b3a52'; ButtonBorder = '#34445c'; ButtonFg = '#e2e8f0'
        PrimaryBg = '#2563eb'; PrimaryHover = '#1d4ed8'; PrimaryBorder = '#4f8ef7'; PrimaryFg = '#ffffff'
        DangerBg = '#3a1f24'; DangerBorder = '#7f3440'; DangerFg = '#fca5a5'
        NavActiveBg = '#22314a'; NavActiveFg = '#e6edf3'; NavHoverBg = '#182333'; NavFg = '#a9bdd6'; NavBorder = '#2b374a'
        CheckBg = '#0f1724'; CheckBorder = '#5f7a9c'; CheckHover = '#93c5fd'; CheckDisabledBlock = '#141e2e'; CheckDisabledBorder = '#4b607a'; CheckDisabledText = '#a9bdd6'; CheckedColor = '#3b82f6'; CheckColor = '#ffffff'
        DisabledFill = '#182235'; DisabledText = '#b0c0d6'
        GaugeTrack = '#2b374a'
    }
    Light = [ordered]@{
        Bg = '#f1f5fb'; Sidebar = '#ffffff'; Panel = '#ffffff'; Card = '#ffffff'; CardAlt = '#f6f9fe'; Row = '#f7faff'; Border = '#d6e0ed'
        Text = '#142033'; Muted = '#5c6b82'; Accent = '#2563eb'; AccentHover = '#1d4ed8'; AccentText = '#ffffff'
        Green = '#15803d'; Yellow = '#b45309'; Red = '#dc2626'; Blue = '#2563eb'
        InputBg = '#ffffff'; LogText = '#1f2937'
        LogOk = '#047857'; LogWarn = '#b45309'; LogErr = '#b91c1c'; LogHead = '#1d4ed8'; LogInfo = '#1f2937'
        FocusColor = '#142033'; DisabledBorderColor = '#b3c1d4'
        DisabledCheckFill = '#b8c6da'; DisabledCheckBorder = '#8a9db8'; DisabledCheckColor = '#42526b'
        ButtonBg = '#e8eef7'; ButtonHover = '#dbe6f5'; ButtonBorder = '#c3d2e6'; ButtonFg = '#142033'
        PrimaryBg = '#2563eb'; PrimaryHover = '#1d4ed8'; PrimaryBorder = '#1d4ed8'; PrimaryFg = '#ffffff'
        DangerBg = '#fdecec'; DangerBorder = '#f0a6a6'; DangerFg = '#b91c1c'
        NavActiveBg = '#e1edff'; NavActiveFg = '#1d4ed8'; NavHoverBg = '#eef4fd'; NavFg = '#42526b'; NavBorder = '#d6e0ed'
        CheckBg = '#ffffff'; CheckBorder = '#7490b4'; CheckHover = '#2563eb'; CheckDisabledBlock = '#eef2f8'; CheckDisabledBorder = '#b4c2d6'; CheckDisabledText = '#52647e'; CheckedColor = '#2563eb'; CheckColor = '#ffffff'
        DisabledFill = '#dfe6f1'; DisabledText = '#60718a'
        GaugeTrack = '#dbe4f0'
    }
}

$script:SettingsPath = Join-Path $env:LOCALAPPDATA 'MultiClean\settings.json'
$script:DarkTheme = $true
try {
    if (Test-Path -LiteralPath $script:SettingsPath) {
        $s = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($s.theme -eq 'light') { $script:DarkTheme = $false }
    }
} catch {}
$script:Palette = $script:Themes['Dark']
if (-not $script:DarkTheme) { $script:Palette = $script:Themes['Light'] }

function Get-HexColor([string]$hex) { return [System.Drawing.ColorTranslator]::FromHtml($hex) }
function Get-ThemeColor([string]$Role) {
    if ($script:Palette.Contains($Role)) { return Get-HexColor ([string]$script:Palette[$Role]) }
    return Get-HexColor ([string]$script:Palette['Text'])
}

function Get-ShiftedColor([string]$Hex, [int]$Delta) {
    $c = Get-HexColor $Hex
    $r = [Math]::Min(255, [Math]::Max(0, $c.R + $Delta))
    $g = [Math]::Min(255, [Math]::Max(0, $c.G + $Delta))
    $b = [Math]::Min(255, [Math]::Max(0, $c.B + $Delta))
    return [System.Drawing.Color]::FromArgb(255, $r, $g, $b)
}

function Apply-ButtonTheme {
    param($Btn, [string]$Style)
    if (-not ($Btn -is [RoundButton])) { return }
    $p = $script:Palette
    $Btn.BorderThickness = 1
    $Btn.DisabledBorderColor = Get-HexColor $p.DisabledBorderColor
    $Btn.FocusColor = Get-HexColor $p.FocusColor
    switch ($Style) {
        'Primary' {
            $Btn.BackColor = Get-HexColor $p.PrimaryBg
            $Btn.ForeColor = Get-HexColor $p.PrimaryFg
            $Btn.HoverColor = Get-HexColor $p.PrimaryHover
            $Btn.PressColor = Get-ShiftedColor $p.PrimaryBg -25
            $Btn.BorderColor = Get-HexColor $p.PrimaryBorder
            $Btn.DisabledFill = Get-HexColor $p.DisabledFill
            $Btn.DisabledText = Get-HexColor $p.DisabledText
            $Btn.FocusColor = Get-HexColor $p.PrimaryFg
        }
        'Danger' {
            $Btn.BackColor = Get-HexColor $p.DangerBg
            $Btn.ForeColor = Get-HexColor $p.DangerFg
            $Btn.HoverColor = Get-ShiftedColor $p.DangerBg 24
            $Btn.PressColor = Get-ShiftedColor $p.DangerBg -12
            $Btn.BorderColor = Get-HexColor $p.DangerBorder
            $Btn.DisabledFill = Get-HexColor $p.DisabledFill
            $Btn.DisabledText = Get-HexColor $p.DisabledText
        }
        'Nav' {
            if ($Btn.Active) {
                $Btn.BackColor = Get-HexColor $p.NavActiveBg
                $Btn.ForeColor = Get-HexColor $p.NavActiveFg
                $Btn.HoverColor = Get-HexColor $p.NavActiveBg
                $Btn.PressColor = Get-HexColor $p.NavActiveBg
            } else {
                $Btn.BackColor = Get-HexColor $p.Sidebar
                $Btn.ForeColor = Get-HexColor $p.NavFg
                $Btn.HoverColor = Get-HexColor $p.NavHoverBg
                $Btn.PressColor = Get-HexColor $p.NavHoverBg
            }
            $Btn.BorderThickness = 0
            $Btn.DisabledFill = Get-HexColor $p.Sidebar
            $Btn.DisabledText = Get-HexColor $p.DisabledText
        }
        default {
            $Btn.BackColor = Get-HexColor $p.ButtonBg
            $Btn.ForeColor = Get-HexColor $p.ButtonFg
            $Btn.HoverColor = Get-HexColor $p.ButtonHover
            $Btn.PressColor = Get-ShiftedColor $p.ButtonBg -14
            $Btn.BorderColor = Get-HexColor $p.ButtonBorder
            $Btn.DisabledFill = Get-HexColor $p.DisabledFill
            $Btn.DisabledText = Get-HexColor $p.DisabledText
        }
    }
    $Btn.Invalidate()
}

function New-Label {
    param([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, $Font, [string]$Role = 'Text', [string]$Align = 'TopLeft', $Parent = $null)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.Location = New-Object System.Drawing.Point($X, $Y)
    $l.Size = New-Object System.Drawing.Size($W, $H)
    $l.Font = $Font
    $l.ForeColor = Get-ThemeColor $Role
    $l.BackColor = [System.Drawing.Color]::Transparent
    $l.Tag = "Label:$Role"
    $l.TextAlign = [System.Drawing.ContentAlignment]$Align
    $l.AutoEllipsis = $false
    $l.UseMnemonic = $false
    if ($null -eq $Parent) { $script:Form.Controls.Add($l) } else { $Parent.Controls.Add($l) }
    return $l
}

function New-Button {
    param([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, [string]$Style = 'Secondary', [int]$Radius = 12, [float]$FontSize = 9.5, [string]$Align = 'MiddleCenter', $Parent = $null)
    $b = New-Object RoundButton
    $b.Text = $Text
    $b.Location = New-Object System.Drawing.Point($X, $Y)
    $b.Size = New-Object System.Drawing.Size($W, $H)
    $b.Font = New-Object System.Drawing.Font('Segoe UI Semibold', $FontSize)
    $b.CornerRadius = $Radius
    $b.CaptionAlign = [System.Drawing.ContentAlignment]$Align
    $b.Tag = @{ Kind = 'Btn'; Style = $Style }
    Apply-ButtonTheme $b $Style
    if ($null -eq $Parent) { $script:Form.Controls.Add($b) } else { $Parent.Controls.Add($b) }
    return $b
}

function New-CardPanel {
    param([int]$X, [int]$Y, [int]$W, [int]$H, [string]$Role = 'Card', [int]$Radius = 14, $Parent = $null)
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.BackColor = Get-ThemeColor $Role
    $p.Tag = "Panel:$Role"
    if ($Radius -gt 0) {
        $p.Region = [MultiCleanDrawing]::RoundedRegion($W, $H, $Radius)
        $p.Add_Resize({
            param($s, $e)
            if ($s.Width -gt 0 -and $s.Height -gt 0) {
                $s.Region = [MultiCleanDrawing]::RoundedRegion($s.Width, $s.Height, $Radius)
            }
        }.GetNewClosure())
    }
    if ($null -eq $Parent) { $script:Form.Controls.Add($p) } else { $Parent.Controls.Add($p) }
    return $p
}

function New-MeterBar {
    param([int]$X, [int]$Y, [int]$W, [int]$H, [string]$ColorKey, $Parent = $null)
    $m = New-Object MeterBar
    $m.Location = New-Object System.Drawing.Point($X, $Y)
    $m.Size = New-Object System.Drawing.Size($W, $H)
    $m.BarColor = Get-ThemeColor $ColorKey
    $m.TrackColor = Get-HexColor $script:Palette.Border
    $m.BackColor = Get-ThemeColor 'Card'
    $m.Tag = @{ Kind = 'Meter'; ColorKey = $ColorKey }
    if ($null -eq $Parent) { $script:Form.Controls.Add($m) } else { $Parent.Controls.Add($m) }
    return $m
}

function Apply-ThemeToControl {
    param($Ctrl)
    if ($null -eq $Ctrl) { return }
    $tag = $Ctrl.Tag
    try {
        if ($tag -is [string]) {
            if ($tag -like 'Panel:*') {
                $role = $tag.Substring(6)
                $Ctrl.BackColor = Get-ThemeColor $role
            } elseif ($tag -like 'Label:*') {
                $role = $tag.Substring(6)
                $Ctrl.ForeColor = Get-ThemeColor $role
                $Ctrl.BackColor = [System.Drawing.Color]::Transparent
            } elseif ($tag -eq 'Check' -and $Ctrl -is [ThemedCheckBox]) {
                $p = $script:Palette
                $Ctrl.BackColor = Get-HexColor $p.Row
                $Ctrl.ForeColor = Get-HexColor $p.Text
                $Ctrl.TextColor = Get-HexColor $p.Text
                $Ctrl.DisabledTextColor = Get-HexColor $p.CheckDisabledText
                $Ctrl.BoxColor = Get-HexColor $p.CheckBg
                $Ctrl.BoxBorderColor = Get-HexColor $p.CheckBorder
                $Ctrl.HoverBoxBorderColor = Get-HexColor $p.CheckHover
                $Ctrl.DisabledBoxColor = Get-HexColor $p.CheckDisabledBlock
                $Ctrl.DisabledBoxBorderColor = Get-HexColor $p.CheckDisabledBorder
                $Ctrl.CheckedColor = Get-HexColor $p.CheckedColor
                $Ctrl.CheckColor = Get-HexColor $p.CheckColor
                $Ctrl.FocusColor = Get-HexColor $p.Accent
                $Ctrl.DisabledCheckFill = Get-HexColor $p.DisabledCheckFill
                $Ctrl.DisabledCheckBorder = Get-HexColor $p.DisabledCheckBorder
                $Ctrl.DisabledCheckColor = Get-HexColor $p.DisabledCheckColor
                $Ctrl.Invalidate()
            } elseif ($tag -eq 'Log') {
                $Ctrl.BackColor = Get-HexColor $script:Palette.InputBg
                $Ctrl.ForeColor = Get-HexColor $script:Palette.LogText
            } elseif ($tag -eq 'CardText') {
                $Ctrl.BackColor = Get-HexColor $script:Palette.Card
                $Ctrl.ForeColor = Get-HexColor $script:Palette.Text
            } elseif ($tag -eq 'Gauge' -and $Ctrl -is [ScoreGauge]) {
                $p = $script:Palette
                $Ctrl.TrackColor = Get-HexColor $p.GaugeTrack
                $Ctrl.TextColor = Get-HexColor $p.Text
                $Ctrl.MutedColor = Get-HexColor $p.Muted
                $Ctrl.GreenColor = Get-HexColor $p.Green
                $Ctrl.YellowColor = Get-HexColor $p.Yellow
                $Ctrl.RedColor = Get-HexColor $p.Red
                $Ctrl.AccentColor = Get-HexColor $p.Accent
                if ($script:DarkTheme) {
                    $Ctrl.AccentCaptionColor = Get-HexColor $p.Blue
                    $Ctrl.RedCaptionColor = Get-ShiftedColor $p.Red 32
                } else {
                    $Ctrl.AccentCaptionColor = Get-HexColor $p.Accent
                    $Ctrl.RedCaptionColor = Get-HexColor $p.Red
                }
                $Ctrl.BackColor = Get-HexColor $p.Card
                $Ctrl.Invalidate()
            } elseif ($tag -eq 'Chart' -and $Ctrl -is [SparkChart]) {
                $p = $script:Palette
                $Ctrl.BackColor = Get-HexColor $p.Card
                $Ctrl.BgColor = Get-HexColor $p.Card
                $Ctrl.GridColor = Get-HexColor $p.Border
                $Ctrl.TextColor = Get-HexColor $p.Text
                $Ctrl.MutedColor = Get-HexColor $p.Muted
                $Ctrl.CpuColor = Get-HexColor $p.Blue
                $Ctrl.RamColor = Get-HexColor $p.Green
                $Ctrl.Invalidate()
            }
        } elseif ($tag -is [System.Collections.IDictionary]) {
            if ($tag.Contains('Kind')) {
                $kind = [string]$tag['Kind']
                if ($kind -eq 'Btn' -and $Ctrl -is [RoundButton]) {
                    Apply-ButtonTheme $Ctrl ([string]$tag['Style'])
                } elseif ($kind -eq 'Meter' -and $Ctrl -is [MeterBar]) {
                    $Ctrl.BackColor = Get-HexColor $script:Palette.Card
                    $Ctrl.BarColor = Get-ThemeColor ([string]$tag['ColorKey'])
                    $Ctrl.TrackColor = Get-HexColor $script:Palette.Border
                    $Ctrl.Invalidate()
                }
            }
        }
    } catch {}
    foreach ($child in @($Ctrl.Controls)) { Apply-ThemeToControl $child }
}

function Apply-Theme {
    if ($script:DarkTheme) { $script:Palette = $script:Themes['Dark'] } else { $script:Palette = $script:Themes['Light'] }
    if ($script:Form) {
        $script:Form.BackColor = Get-HexColor $script:Palette.Bg
        $script:Form.ForeColor = Get-HexColor $script:Palette.Text
        Apply-ThemeToControl $script:Form
    }
    if ($script:BtnTheme) {
        if ($script:DarkTheme) { $script:BtnTheme.Text = 'Светлая тема' } else { $script:BtnTheme.Text = 'Тёмная тема' }
    }
    if ($script:Badge) {
        if ($script:IsAdmin) {
            $script:Badge.ForeColor = Get-HexColor $script:Palette.Green
            $script:Badge.Tag = 'Label:Green'
        } else {
            $script:Badge.ForeColor = Get-HexColor $script:Palette.Yellow
            $script:Badge.Tag = 'Label:Yellow'
        }
    }
}

function Save-Settings {
    try {
        $dir = Split-Path -Path $script:SettingsPath -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $theme = 'dark'
        if (-not $script:DarkTheme) { $theme = 'light' }
        [IO.File]::WriteAllText($script:SettingsPath, (@{ theme = $theme } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
    } catch {}
}


# ===== part4.ps1 =====

$script:ScriptPath = $PSCommandPath
$script:Busy = $false
$script:Pages = @{}
$script:NavButtons = @{}
$script:OptChecks = @{}
$script:OptSizes = @{}
$script:LastSizes = @{}
$script:ActivePage = 'overview'
$script:StatValues = @{}
$script:StatSubs = @{}
$script:StatBars = @{}
$script:LastHealth = $null
$script:LastHealthAt = $null
$script:LogEntries = @()
$script:OverviewTimer = $null

try {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    $script:IsAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { $script:IsAdmin = $false }

$script:FontTitle = New-Object System.Drawing.Font('Segoe UI Semibold', 16, [System.Drawing.FontStyle]::Bold)
$script:FontPage = New-Object System.Drawing.Font('Segoe UI Semibold', 15, [System.Drawing.FontStyle]::Bold)
$script:FontSection = New-Object System.Drawing.Font('Segoe UI Semibold', 10, [System.Drawing.FontStyle]::Bold)
$script:FontCardValue = New-Object System.Drawing.Font('Segoe UI Semibold', 13, [System.Drawing.FontStyle]::Bold)
$script:FontSummary = New-Object System.Drawing.Font('Segoe UI Semibold', 10.5, [System.Drawing.FontStyle]::Bold)
$script:FontBase = New-Object System.Drawing.Font('Segoe UI', 9.5)
$script:FontSmall = New-Object System.Drawing.Font('Segoe UI', 8.5)
$script:FontTiny = New-Object System.Drawing.Font('Segoe UI', 8)
$script:FontNav = New-Object System.Drawing.Font('Segoe UI Semibold', 10)
$script:FontLog = New-Object System.Drawing.Font('Consolas', 9)

$script:Form = New-Object System.Windows.Forms.Form
$script:Form.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
$script:Form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
$script:Form.Text = 'MultiClean 2.0.2 — здоровье и очистка Windows'
$script:Form.ClientSize = New-Object System.Drawing.Size(1200, 740)
$script:Form.StartPosition = 'CenterScreen'
$script:Form.FormBorderStyle = 'FixedSingle'
$script:Form.MaximizeBox = $false
$script:Form.BackColor = Get-HexColor $script:Palette.Bg
$script:Form.ForeColor = Get-HexColor $script:Palette.Text
$script:Form.Font = $script:FontBase
$script:Form.KeyPreview = $true
try {
    $iconFile = Join-Path $env:LOCALAPPDATA 'MultiClean\runtime\icon.ico'
    if (Test-Path -LiteralPath $iconFile) { $script:Form.Icon = New-Object System.Drawing.Icon($iconFile) }
} catch {}

$script:Sidebar = New-Object System.Windows.Forms.Panel
$script:Sidebar.Location = New-Object System.Drawing.Point(0, 0)
$script:Sidebar.Size = New-Object System.Drawing.Size(206, 740)
$script:Sidebar.BackColor = Get-ThemeColor 'Sidebar'
$script:Sidebar.Tag = 'Panel:Sidebar'
$script:Form.Controls.Add($script:Sidebar)

$lblLogo = New-Label -Text 'MultiClean' -X 18 -Y 19 -W 178 -H 34 -Font $script:FontTitle -Role 'Text' -Parent $script:Sidebar
$lblSub = New-Label -Text 'Здоровье и очистка Windows' -X 20 -Y 53 -W 176 -H 18 -Font $script:FontSmall -Role 'Muted' -Parent $script:Sidebar
$lblNav = New-Label -Text 'РАЗДЕЛЫ' -X 22 -Y 92 -W 160 -H 16 -Font $script:FontTiny -Role 'Muted' -Parent $script:Sidebar

$navDefs = @(
    @{ Key = 'overview'; Text = 'Обзор системы' },
    @{ Key = 'cleanup'; Text = 'Очистка' },
    @{ Key = 'optimize'; Text = 'Оптимизация' },
    @{ Key = 'history'; Text = 'История' }
)
$navY = 116
foreach ($nd in $navDefs) {
    $nb = New-Button -Text $nd.Text -X 14 -Y $navY -W 178 -H 42 -Style 'Nav' -Radius 10 -FontSize 10 -Align 'MiddleLeft' -Parent $script:Sidebar
    $nb.Tag = @{ Kind = 'Btn'; Style = 'Nav'; Page = $nd.Key }
    $script:NavButtons[$nd.Key] = $nb
    $navY += 48
}

$script:BtnTheme = New-Button -Text 'Светлая тема' -X 14 -Y 648 -W 178 -H 40 -Style 'Secondary' -Radius 12 -FontSize 9 -Parent $script:Sidebar
$lblVersion = New-Label -Text 'MultiClean v2.0.2' -X 18 -Y 702 -W 170 -H 18 -Font $script:FontTiny -Role 'Muted' -Parent $script:Sidebar

$script:LblPageTitle = New-Label -Text 'Обзор системы' -X 224 -Y 15 -W 470 -H 32 -Font $script:FontPage -Role 'Text'
$script:LblPageSub = New-Label -Text 'Оценка здоровья, железо, сеть и рекомендации' -X 225 -Y 48 -W 500 -H 18 -Font $script:FontSmall -Role 'Muted'
$script:Badge = New-Label -Text '● Обычные права' -X 694 -Y 27 -W 216 -H 22 -Font $script:FontSmall -Role 'Muted' -Align 'MiddleRight'
$script:BtnAdmin = New-Button -Text 'Запустить от администратора' -X 934 -Y 19 -W 248 -H 36 -Style 'Secondary' -Radius 17 -FontSize 9

$script:PageHost = New-Object System.Windows.Forms.Panel
$script:PageHost.Location = New-Object System.Drawing.Point(224, 80)
$script:PageHost.Size = New-Object System.Drawing.Size(958, 646)
$script:PageHost.BackColor = Get-ThemeColor 'Bg'
$script:PageHost.Tag = 'Panel:Bg'
$script:Form.Controls.Add($script:PageHost)

function New-PagePanel {
    param([string]$Key)
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point(0, 0)
    $p.Size = New-Object System.Drawing.Size(958, 646)
    $p.BackColor = Get-ThemeColor 'Bg'
    $p.Tag = 'Panel:Bg'
    $p.Visible = $false
    $script:PageHost.Controls.Add($p)
    $script:Pages[$Key] = $p
    return $p
}

$script:PageDefs = @{
    overview = @{ Title = 'Обзор системы'; Subtitle = 'Оценка здоровья, железо, сеть и рекомендации' }
    cleanup = @{ Title = 'Очистка'; Subtitle = 'Безопасное удаление временных файлов и кэшей' }
    optimize = @{ Title = 'Оптимизация'; Subtitle = 'Игровой режим, план питания и освобождение памяти' }
    history = @{ Title = 'История'; Subtitle = 'Результаты очисток, игрового режима и освобождения памяти' }
}

# ================= ОБЗОР =================
$overview = New-PagePanel 'overview'

$statDefs = @(
    @{ Key = 'Disk'; Title = 'ДИСК C:'; ColorKey = 'Blue'; Meter = $true },
    @{ Key = 'Ram'; Title = 'ПАМЯТЬ'; ColorKey = 'Green'; Meter = $true },
    @{ Key = 'Cpu'; Title = 'ПРОЦЕССОР'; ColorKey = 'Yellow'; Meter = $true },
    @{ Key = 'Uptime'; Title = 'АПТАЙМ'; ColorKey = 'Muted'; Meter = $false }
)
for ($i = 0; $i -lt $statDefs.Count; $i++) {
    $sd = $statDefs[$i]
    $sx = $i * 238
    $sc = New-CardPanel -X $sx -Y 0 -W 226 -H 88 -Role 'Card' -Radius 14 -Parent $overview
    $null = New-Label -Text $sd.Title -X 14 -Y 10 -W 190 -H 16 -Font $script:FontSmall -Role 'Muted' -Parent $sc
    $sv = New-Label -Text '—' -X 14 -Y 25 -W 200 -H 28 -Font $script:FontCardValue -Role 'Text' -Parent $sc
    $ss = New-Label -Text '' -X 14 -Y 53 -W 206 -H 16 -Font $script:FontTiny -Role 'Muted' -Parent $sc
    $script:StatValues[$sd.Key] = $sv
    $script:StatSubs[$sd.Key] = $ss
    if ($sd.Meter) {
        $script:StatBars[$sd.Key] = New-MeterBar -X 14 -Y 73 -W 198 -H 8 -ColorKey $sd.ColorKey -Parent $sc
    }
}

$cardScore = New-CardPanel -X 0 -Y 100 -W 226 -H 188 -Role 'Card' -Radius 14 -Parent $overview
$null = New-Label -Text 'Оценка состояния' -X 14 -Y 12 -W 200 -H 20 -Font $script:FontSection -Role 'Text' -Parent $cardScore
$script:Gauge = New-Object ScoreGauge
$script:Gauge.Location = New-Object System.Drawing.Point(12, 36)
$script:Gauge.Size = New-Object System.Drawing.Size(202, 144)
$script:Gauge.Tag = 'Gauge'
$script:Gauge.BackColor = Get-ThemeColor 'Card'
$cardScore.Controls.Add($script:Gauge)

$cardChart = New-CardPanel -X 238 -Y 100 -W 720 -H 188 -Role 'Card' -Radius 14 -Parent $overview
$null = New-Label -Text 'Динамика CPU и памяти' -X 16 -Y 12 -W 300 -H 20 -Font $script:FontSection -Role 'Text' -Parent $cardChart
$script:Chart = New-Object SparkChart
$script:Chart.Location = New-Object System.Drawing.Point(12, 36)
$script:Chart.Size = New-Object System.Drawing.Size(696, 142)
$script:Chart.Tag = 'Chart'
$script:Chart.BackColor = Get-ThemeColor 'Card'
$cardChart.Controls.Add($script:Chart)

$cardDetails = New-CardPanel -X 0 -Y 300 -W 462 -H 342 -Role 'Card' -Radius 14 -Parent $overview
$null = New-Label -Text 'Состояние системы' -X 16 -Y 12 -W 300 -H 20 -Font $script:FontSection -Role 'Text' -Parent $cardDetails
$script:DetailsBox = New-Object System.Windows.Forms.RichTextBox
$script:DetailsBox.Location = New-Object System.Drawing.Point(16, 42)
$script:DetailsBox.Size = New-Object System.Drawing.Size(430, 286)
$script:DetailsBox.BorderStyle = 'None'
$script:DetailsBox.ReadOnly = $true
$script:DetailsBox.BackColor = Get-ThemeColor 'Card'
$script:DetailsBox.ForeColor = Get-ThemeColor 'Text'
$script:DetailsBox.Tag = 'CardText'
$script:DetailsBox.Font = $script:FontBase
$script:DetailsBox.DetectUrls = $false
$script:DetailsBox.WordWrap = $true
$script:DetailsBox.ScrollBars = 'Vertical'
$script:DetailsBox.TabStop = $false
$script:DetailsBox.Text = 'Анализ системы выполняется…'
$cardDetails.Controls.Add($script:DetailsBox)

$cardRecs = New-CardPanel -X 474 -Y 300 -W 484 -H 342 -Role 'Card' -Radius 14 -Parent $overview
$null = New-Label -Text 'Рекомендации' -X 16 -Y 12 -W 300 -H 20 -Font $script:FontSection -Role 'Text' -Parent $cardRecs
$script:RecsBox = New-Object System.Windows.Forms.RichTextBox
$script:RecsBox.Location = New-Object System.Drawing.Point(16, 42)
$script:RecsBox.Size = New-Object System.Drawing.Size(452, 234)
$script:RecsBox.BorderStyle = 'None'
$script:RecsBox.ReadOnly = $true
$script:RecsBox.BackColor = Get-ThemeColor 'Card'
$script:RecsBox.ForeColor = Get-ThemeColor 'Text'
$script:RecsBox.Tag = 'CardText'
$script:RecsBox.Font = $script:FontBase
$script:RecsBox.DetectUrls = $false
$script:RecsBox.WordWrap = $true
$script:RecsBox.ScrollBars = 'Vertical'
$script:RecsBox.TabStop = $false
$script:RecsBox.Text = 'Анализ системы выполняется…'
$cardRecs.Controls.Add($script:RecsBox)
$script:BtnRefreshOverview = New-Button -Text 'Обновить анализ' -X 16 -Y 288 -W 166 -H 36 -Style 'Primary' -Radius 10 -FontSize 9 -Parent $cardRecs
$script:LblOverviewUpdated = New-Label -Text '' -X 188 -Y 296 -W 280 -H 20 -Font $script:FontSmall -Role 'Muted' -Align 'MiddleRight' -Parent $cardRecs

# ================= ОЧИСТКА =================
$cleanup = New-PagePanel 'cleanup'
$script:LblCleanSummary = New-Label -Text 'Отметьте категории для очистки. Ничего не удаляется без подтверждения.' -X 0 -Y 0 -W 958 -H 20 -Font $script:FontSmall -Role 'Muted' -Parent $cleanup

$script:CleanListPanel = New-Object System.Windows.Forms.Panel
$script:CleanListPanel.Location = New-Object System.Drawing.Point(0, 28)
$script:CleanListPanel.Size = New-Object System.Drawing.Size(958, 360)
$script:CleanListPanel.BackColor = Get-ThemeColor 'Bg'
$script:CleanListPanel.Tag = 'Panel:Bg'
$script:CleanListPanel.AutoScroll = $true
$cleanup.Controls.Add($script:CleanListPanel)

$rowY = 0
foreach ($def in $script:CleanupDefs) {
    $row = New-CardPanel -X 0 -Y $rowY -W 930 -H 40 -Role 'Row' -Radius 10 -Parent $script:CleanListPanel
    $cb = New-Object ThemedCheckBox
    $cb.Text = "$($def.Title)   ·   $($def.Hint)"
    $cb.Location = New-Object System.Drawing.Point(14, 8)
    $cb.Size = New-Object System.Drawing.Size(676, 24)
    $cb.Font = $script:FontBase
    $cb.Tag = 'Check'
    $cb.Checked = [bool]$def.Default
    if ($def.Admin -and -not $script:IsAdmin) { $cb.Enabled = $false }
    $row.Controls.Add($cb)
    $sizeRole = 'Blue'
    if ($def.Danger) { $sizeRole = 'Red' }
    $sz = New-Label -Text '…' -X 698 -Y 10 -W 216 -H 20 -Font $script:FontSection -Role $sizeRole -Align 'MiddleRight' -Parent $row
    $script:OptChecks[$def.Key] = $cb
    $script:OptSizes[$def.Key] = $sz
    $cb.Add_CheckedChanged({ try { Update-CleanSummary } catch {} })
    $rowY += 44
}

$script:BtnScan = New-Button -Text 'Сканировать' -X 0 -Y 400 -W 146 -H 40 -Style 'Secondary' -Parent $cleanup
$script:BtnClean = New-Button -Text 'Очистить выбранное' -X 158 -Y 400 -W 208 -H 40 -Style 'Primary' -Parent $cleanup
$script:BtnOpenTemp = New-Button -Text 'Открыть Temp' -X 378 -Y 400 -W 146 -H 40 -Style 'Secondary' -Parent $cleanup
$script:LblCleanUpdated = New-Label -Text '' -X 678 -Y 410 -W 280 -H 20 -Font $script:FontSmall -Role 'Muted' -Align 'MiddleRight' -Parent $cleanup
$script:LblCleanStatus = New-Label -Text 'Готово к сканированию.' -X 0 -Y 448 -W 958 -H 20 -Font $script:FontSmall -Role 'Muted' -Parent $cleanup
$null = New-Label -Text 'Журнал' -X 0 -Y 474 -W 200 -H 20 -Font $script:FontSection -Role 'Text' -Parent $cleanup

$script:TxtLog = New-Object System.Windows.Forms.RichTextBox
$script:TxtLog.Location = New-Object System.Drawing.Point(0, 498)
$script:TxtLog.Size = New-Object System.Drawing.Size(958, 144)
$script:TxtLog.BackColor = Get-ThemeColor 'InputBg'
$script:TxtLog.ForeColor = Get-ThemeColor 'LogText'
$script:TxtLog.Tag = 'Log'
$script:TxtLog.BorderStyle = 'FixedSingle'
$script:TxtLog.ReadOnly = $true
$script:TxtLog.Font = $script:FontLog
$script:TxtLog.DetectUrls = $false
$script:TxtLog.WordWrap = $true
$script:TxtLog.ScrollBars = 'Vertical'
$cleanup.Controls.Add($script:TxtLog)

# ================= ОПТИМИЗАЦИЯ =================
$optimize = New-PagePanel 'optimize'

$cardGame = New-CardPanel -X 0 -Y 0 -W 958 -H 168 -Role 'Card' -Radius 14 -Parent $optimize
$null = New-Label -Text 'Игровой режим' -X 18 -Y 14 -W 400 -H 22 -Font $script:FontSection -Role 'Text' -Parent $cardGame
$null = New-Label -Text 'Временно переключает план питания на высокую производительность и освобождает оперативную память. Возврат — кнопкой «Обычный режим» (перезагрузка план питания не сбрасывает).' -X 18 -Y 40 -W 920 -H 34 -Font $script:FontSmall -Role 'Muted' -Parent $cardGame
$script:PowerPlanLabel = New-Label -Text 'Текущий план питания: …' -X 18 -Y 82 -W 760 -H 20 -Font $script:FontBase -Role 'Text' -Parent $cardGame
$script:BtnGameOn = New-Button -Text 'Включить игровой режим' -X 18 -Y 112 -W 224 -H 40 -Style 'Primary' -Parent $cardGame
$script:BtnGameOff = New-Button -Text 'Обычный режим' -X 254 -Y 112 -W 174 -H 40 -Style 'Secondary' -Parent $cardGame
$script:LblGameStatus = New-Label -Text '' -X 446 -Y 122 -W 494 -H 20 -Font $script:FontSmall -Role 'Muted' -Parent $cardGame

$cardRam = New-CardPanel -X 0 -Y 180 -W 958 -H 152 -Role 'Card' -Radius 14 -Parent $optimize
$null = New-Label -Text 'Освобождение оперативной памяти' -X 18 -Y 12 -W 400 -H 22 -Font $script:FontSection -Role 'Text' -Parent $cardRam
$null = New-Label -Text 'Мягко выгружает рабочие наборы фоновых процессов из RAM (EmptyWorkingSet). Не закрывает программы и не удаляет данные.' -X 18 -Y 38 -W 920 -H 30 -Font $script:FontSmall -Role 'Muted' -Parent $cardRam
$script:RamInfoLabel = New-Label -Text 'Используется …' -X 18 -Y 70 -W 600 -H 20 -Font $script:FontBase -Role 'Text' -Parent $cardRam
$script:BtnRamTrim = New-Button -Text 'Освободить RAM' -X 18 -Y 96 -W 200 -H 38 -Style 'Secondary' -Parent $cardRam
$script:LblRamStatus = New-Label -Text '' -X 232 -Y 106 -W 708 -H 20 -Font $script:FontSmall -Role 'Muted' -Parent $cardRam

$cardInfo = New-CardPanel -X 0 -Y 344 -W 958 -H 298 -Role 'Card' -Radius 14 -Parent $optimize
$null = New-Label -Text 'Полезно знать' -X 18 -Y 14 -W 400 -H 22 -Font $script:FontSection -Role 'Text' -Parent $cardInfo
$script:InfoBox = New-Object System.Windows.Forms.RichTextBox
$script:InfoBox.Location = New-Object System.Drawing.Point(18, 44)
$script:InfoBox.Size = New-Object System.Drawing.Size(922, 236)
$script:InfoBox.BorderStyle = 'None'
$script:InfoBox.ReadOnly = $true
$script:InfoBox.BackColor = Get-ThemeColor 'Card'
$script:InfoBox.ForeColor = Get-ThemeColor 'Text'
$script:InfoBox.Tag = 'CardText'
$script:InfoBox.Font = $script:FontBase
$script:InfoBox.DetectUrls = $false
$script:InfoBox.WordWrap = $true
$script:InfoBox.ScrollBars = 'Vertical'
$script:InfoBox.TabStop = $false
$script:InfoBox.Text = @"
• Анализ на вкладке «Обзор» выполняется только для чтения и не меняет систему.
• Перед очисткой MultiClean спрашивает подтверждение и ведёт журнал действий.
• Документы и личные файлы вне системных кэшей не затрагиваются.
• Пункты с пометкой «нужны права администратора» доступны после перезапуска с правами.
• Игровой режим меняет план питания и выгружает рабочие наборы памяти; кнопка «Обычный режим» вернёт сбалансированный план.
• История очисток хранится локально: %LOCALAPPDATA%\MultiClean\history.jsonl
"@
$cardInfo.Controls.Add($script:InfoBox)

# ================= ИСТОРИЯ =================
$history = New-PagePanel 'history'
$cardHistSum = New-CardPanel -X 0 -Y 0 -W 958 -H 104 -Role 'Card' -Radius 14 -Parent $history
$null = New-Label -Text 'История очисток' -X 18 -Y 12 -W 400 -H 22 -Font $script:FontSection -Role 'Text' -Parent $cardHistSum
$script:HistorySummary = New-Label -Text 'Всего освобождено: 0 Б • операций: 0' -X 18 -Y 46 -W 700 -H 24 -Font $script:FontSummary -Role 'Text' -Parent $cardHistSum
$script:BtnClearHistory = New-Button -Text 'Очистить историю' -X 760 -Y 52 -W 180 -H 36 -Style 'Secondary' -Radius 10 -FontSize 9 -Parent $cardHistSum

$cardHistList = New-CardPanel -X 0 -Y 116 -W 958 -H 526 -Role 'Card' -Radius 14 -Parent $history
$script:HistoryBox = New-Object System.Windows.Forms.RichTextBox
$script:HistoryBox.Location = New-Object System.Drawing.Point(16, 16)
$script:HistoryBox.Size = New-Object System.Drawing.Size(926, 494)
$script:HistoryBox.BorderStyle = 'None'
$script:HistoryBox.ReadOnly = $true
$script:HistoryBox.BackColor = Get-ThemeColor 'Card'
$script:HistoryBox.ForeColor = Get-ThemeColor 'Text'
$script:HistoryBox.Tag = 'CardText'
$script:HistoryBox.Font = $script:FontBase
$script:HistoryBox.DetectUrls = $false
$script:HistoryBox.WordWrap = $true
$script:HistoryBox.ScrollBars = 'Vertical'
$script:HistoryBox.TabStop = $false
$cardHistList.Controls.Add($script:HistoryBox)

Apply-Theme


# ===== part5.ps1 =====

function Get-LogColor {
    param([string]$Kind)
    try {
        $keyMap = @{ ok = 'LogOk'; warn = 'LogWarn'; err = 'LogErr'; head = 'LogHead'; info = 'LogInfo' }
        if ($script:Palette -and $keyMap.ContainsKey($Kind) -and $script:Palette.Contains([string]$keyMap[$Kind])) {
            return Get-HexColor ([string]$script:Palette[$keyMap[$Kind]])
        }
    } catch {}
    $isLight = $false
    try { $isLight = -not $script:DarkTheme } catch {}
    switch ($Kind) {
        'ok'   { if ($isLight) { return [System.Drawing.Color]::FromArgb(21, 128, 61) } else { return [System.Drawing.Color]::FromArgb(110, 231, 183) } }
        'warn' { if ($isLight) { return [System.Drawing.Color]::FromArgb(180, 83, 9) } else { return [System.Drawing.Color]::FromArgb(252, 211, 77) } }
        'err'  { if ($isLight) { return [System.Drawing.Color]::FromArgb(185, 28, 28) } else { return [System.Drawing.Color]::FromArgb(248, 113, 113) } }
        'head' { if ($isLight) { return [System.Drawing.Color]::FromArgb(29, 78, 216) } else { return [System.Drawing.Color]::FromArgb(125, 211, 252) } }
        default {
            if ($script:TxtLog) { return $script:TxtLog.ForeColor }
            try { if ($script:Palette -and $script:Palette.Contains('LogText')) { return Get-HexColor ([string]$script:Palette.LogText) } } catch {}
            return [System.Drawing.Color]::FromArgb(201, 209, 217)
        }
    }
}

function Write-Log {
    param([string]$Message, [string]$Kind = 'info')
    if (-not $script:TxtLog) { return }
    $line = ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message)
    if ($null -eq $script:LogEntries) { $script:LogEntries = @() }
    $script:LogEntries += [pscustomobject]@{ Text = $line; Kind = $Kind }
    $col = Get-LogColor $Kind
    $script:TxtLog.SelectionStart = $script:TxtLog.TextLength
    $script:TxtLog.SelectionLength = 0
    $script:TxtLog.SelectionColor = $col
    $script:TxtLog.AppendText($line + "`r`n")
    $script:TxtLog.ScrollToCaret()
}

function Render-Log {
    if (-not $script:TxtLog) { return }
    try {
        $script:TxtLog.Clear()
        foreach ($e in @($script:LogEntries)) {
            if ($null -eq $e) { continue }
            $col = Get-LogColor ([string]$e.Kind)
            $script:TxtLog.SelectionStart = $script:TxtLog.TextLength
            $script:TxtLog.SelectionLength = 0
            $script:TxtLog.SelectionColor = $col
            $script:TxtLog.AppendText(([string]$e.Text) + "`r`n")
        }
        $script:TxtLog.ScrollToCaret()
    } catch {}
}

function Update-Badge {
    try {
        if ($script:IsAdmin) {
            $script:Badge.Text = '● Администратор'
            $script:Badge.ForeColor = Get-ThemeColor 'Green'
            if ($script:BtnAdmin) { $script:BtnAdmin.Visible = $false }
        } else {
            $script:Badge.Text = '● Обычные права'
            $script:Badge.ForeColor = Get-ThemeColor 'Yellow'
        }
    } catch {}
}

function Set-Page {
    param([string]$Key)
    if (-not $script:Pages.ContainsKey($Key)) { return }
    $script:ActivePage = $Key
    foreach ($k in $script:Pages.Keys) {
        $script:Pages[$k].Visible = ($k -eq $Key)
    }
    foreach ($k in $script:NavButtons.Keys) {
        $nb = $script:NavButtons[$k]
        $nb.Active = ($k -eq $Key)
        Apply-ButtonTheme $nb 'Nav'
    }
    $def = $script:PageDefs[$Key]
    $script:LblPageTitle.Text = $def.Title
    $script:LblPageSub.Text = $def.Subtitle
    if ($Key -eq 'overview') {
        try {
            if (-not $script:Busy) { $null = Refresh-HealthIfStale }
            Update-Overview
        } catch {}
    }
    elseif ($Key -eq 'history') { try { Update-HistoryView } catch {} }
    elseif ($Key -eq 'optimize') { try { Update-GameView } catch {} }
}

function Refresh-HealthIfStale {
    $stale = $true
    if ($null -ne $script:LastHealth -and $null -ne $script:LastHealthAt) {
        try { if (((Get-Date) - $script:LastHealthAt).TotalSeconds -le 120) { $stale = $false } } catch { $stale = $true }
    }
    if (-not $stale) { return $false }
    try {
        $script:LastHealth = Get-HealthData
        $script:LastHealthAt = Get-Date
        return $true
    } catch { return $false }
}

function Update-Overview {
    $h = $script:LastHealth
    if ($null -eq $h) { return }
    $usedPct = 0
    if ($h.DiskTotal -gt 0) { $usedPct = [int][math]::Round(($h.DiskTotal - $h.DiskFree) / $h.DiskTotal * 100) }
    $script:StatValues['Disk'].Text = ('{0:N1} ГБ' -f ($h.DiskFree / 1GB))
    $script:StatSubs['Disk'].Text = ('свободно из {0:N0} ГБ • занято {1}%' -f ($h.DiskTotal / 1GB), $usedPct)
    $script:StatBars['Disk'].Value = $usedPct

    $script:StatValues['Ram'].Text = ('{0:N1} ГБ' -f $h.RamUsed)
    $script:StatSubs['Ram'].Text = ('используется из {0:N1} ГБ • {1}%' -f $h.RamTotal, $h.RamPct)
    $script:StatBars['Ram'].Value = $h.RamPct

    if ($null -ne $h.CpuLoad) { $script:StatValues['Cpu'].Text = "$($h.CpuLoad)%" } else { $script:StatValues['Cpu'].Text = '—' }
    $script:StatSubs['Cpu'].Text = 'текущая загрузка процессора'
    if ($null -ne $h.CpuLoad) { $script:StatBars['Cpu'].Value = $h.CpuLoad } else { $script:StatBars['Cpu'].Value = 0 }

    $script:StatValues['Uptime'].Text = $h.UptimeText
    $script:StatSubs['Uptime'].Text = ('{0} • {1}' -f $h.OsName, $h.OsBuild)

    $script:Gauge.Value = $h.Score
    $script:Gauge.Caption = $h.Status

    $d = @()
    $d += "Компьютер"
    $d += "  Процессор: $($h.CpuName) • $($h.CpuCores) ядер / $($h.CpuThreads) потоков"
    if ($h.CpuSpeedMhz -gt 0) { $d += "  Частота: до $([math]::Round($h.CpuSpeedMhz / 1000.0, 2)) ГГц" }
    $d += "  Видеокарта: $($h.GpuNames)"
    $d += "  Память: $($h.RamUsed) из $($h.RamTotal) ГБ ($($h.RamPct)%)"
    $d += ""
    $d += "Диск и система"
    $d += "  Диск C: $([math]::Round($h.DiskFree / 1GB, 1)) ГБ свободно ($($h.DiskFreePct)%)"
    if ($h.DiskModel) { $d += "  Модель: $($h.DiskModel)" }
    $d += "  ОС: $($h.OsName) • сборка $($h.OsBuild)"
    if ($h.LastUpdate) { $d += "  Последнее обновление: $($h.LastUpdate)" }
    $d += "  Аптайм: $($h.UptimeText)"
    $d += ""
    $d += "Сеть и безопасность"
    $d += "  Сеть: $($h.Network)"
    if ($null -eq $h.Defender) { $d += "  Защита Windows: нет данных" } elseif ($h.Defender) { $d += "  Защита в реальном времени: включена" } else { $d += "  Защита в реальном времени: выключена" }
    if ($null -eq $h.Firewall) { $d += "  Брандмауэр: нет данных" } elseif ($h.Firewall) { $d += "  Брандмауэр: включён" } else { $d += "  Брандмауэр: выключен" }
    $d += ""
    $d += "Крупнейшие процессы (память)"
    foreach ($p in $h.TopProcesses) { $d += "  • $p" }

    $script:DetailsBox.Text = ($d -join "`r`n")
    $script:RecsBox.Text = (($h.Recommendations | ForEach-Object { "• $_" }) -join "`r`n")
    $script:LblOverviewUpdated.Text = 'Обновлено: ' + (Get-Date -Format 'HH:mm:ss')
    Update-RamLabel
}

function Update-RamLabel {
    try {
        $m = Get-MemoryInfo
        $script:RamInfoLabel.Text = ('Используется {0} из {1} ГБ ({2}%)' -f $m.Used, $m.Total, $m.Pct)
    } catch {}
}

function Update-CleanSummary {
    $total = [int64]0
    $selCount = 0
    foreach ($def in $script:CleanupDefs) {
        $cb = $script:OptChecks[$def.Key]
        if (-not $cb -or -not $cb.Checked -or -not $cb.Enabled) { continue }
        if ($def.Admin -and -not $script:IsAdmin) { continue }
        $selCount++
        if ($null -ne $script:LastSizes -and $script:LastSizes.ContainsKey($def.Key) -and $null -ne $script:LastSizes[$def.Key]) {
            $total += [int64]$script:LastSizes[$def.Key]
        }
    }
    $script:LblCleanSummary.Text = ('Отмечено категорий: {0}. Всего можно освободить: {1}. Ничего не удаляется без подтверждения.' -f $selCount, (Format-Bytes $total))
}

function Update-CleanSizes {
    foreach ($def in $script:CleanupDefs) {
        $cur = [string]$script:OptSizes[$def.Key].Text
        if ($cur -eq '…' -or $cur -eq '') { $script:OptSizes[$def.Key].Text = '0 Б' }
    }
    $script:LblCleanUpdated.Text = 'Обновлено: ' + (Get-Date -Format 'HH:mm:ss')
    Update-CleanSummary
}

function Update-HistoryView {
    $entries = @(Get-HistoryEntries)
    $totalFreed = [int64]0
    foreach ($e in $entries) { try { $totalFreed += [int64]$e.freed } catch {} }
    $script:HistorySummary.Text = ('Всего освобождено: {0} • операций: {1}' -f (Format-Bytes $totalFreed), $entries.Count)
    if ($entries.Count -eq 0) {
        $script:HistoryBox.Text = 'Пока нет записей об очистке. Запустите очистку на вкладке «Очистка» — результат появится здесь.'
        return
    }
    $lines = @()
    $i = 0
    foreach ($e in ($entries | Sort-Object { $_.time } -Descending)) {
        if ($i -ge 40) { break }
        $details = ''
        if ($e.details) { $details = ' • ' + $e.details }
        $lines += ('{0}  {1} — освобождено {2}, объектов: {3}{4}' -f $e.time, $e.action, (Format-Bytes ([double]$e.freed)), $e.ok, $details)
        $i++
    }
    $script:HistoryBox.Text = ($lines -join "`r`n")
}

function Update-GameView {
    try {
        $pp = Get-ActivePowerPlan
        $name = [string]$pp.Name
        if (-not $name -or $name -eq 'Неизвестно') {
            if ($pp.Guid) { $name = [string]$pp.Guid } else { $name = 'Неизвестно (не удалось определить)' }
        }
        $script:PowerPlanLabel.Text = "Текущий план питания: $name"
    } catch {
        $script:PowerPlanLabel.Text = 'Текущий план питания: Неизвестно (не удалось определить)'
    }
    Update-RamLabel
}

function Show-ConfirmClean {
    param([string[]]$Keys)
    $map = @{}
    foreach ($def in $script:CleanupDefs) { $map[$def.Key] = $def }
    $titles = @()
    $hasDanger = $false
    $adminNeeded = $false
    $est = [int64]0
    foreach ($k in $Keys) {
        $def = $map[$k]
        $t = $def.Title
        if ($def.Admin -and -not $script:IsAdmin) { $t += ' (нужны права администратора)'; $adminNeeded = $true }
        if ($def.Danger) { $t += ' (БЕЗВОЗВРАТНО)'; $hasDanger = $true }
        $titles += $t
        if ($script:LastSizes.ContainsKey($k)) { $est += [int64]$script:LastSizes[$k] }
    }
    $msg = "Будет очищено:`r`n• " + ($titles -join "`r`n• ")
    if ($hasDanger) { $msg += "`r`n`r`nВнимание: содержимое корзины будет удалено безвозвратно!" }
    if ($adminNeeded -and -not $script:IsAdmin) { $msg += "`r`n`r`nЧасть пунктов требует прав администратора — они будут пропущены." }
    if ($est -gt 0) { $msg += "`r`n`r`nОценка объёма: $(Format-Bytes $est)" }
    $msg += "`r`n`r`nПродолжить?"
    $ans = [System.Windows.Forms.MessageBox]::Show($script:Form, $msg, 'MultiClean — подтверждение', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    return ($ans -eq [System.Windows.Forms.DialogResult]::Yes)
}

function Show-DoneClean {
    param([int64]$Freed, [int]$Ok, [int]$Fail)
    $msg = "Очистка завершена.`r`n`r`nОсвобождено: $(Format-Bytes $Freed)`r`nУдалено объектов: $Ok"
    if ($Fail -gt 0) {
        $msg += "`r`nПропущено: $Fail`r`n`r`nНекоторые файлы не удалось удалить: они защищены системой или используются ею. Перезагрузите компьютер и повторите очистку."
    }
    [System.Windows.Forms.MessageBox]::Show($script:Form, $msg, 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
}

function Set-ButtonsEnabled {
    param([bool]$Enabled)
    foreach ($k in @($script:NavButtons.Keys)) {
        try { $script:NavButtons[$k].Enabled = $Enabled } catch {}
    }
    if ($script:BtnScan) { try { $script:BtnScan.Enabled = $Enabled } catch {} }
    if ($script:BtnClean) { try { $script:BtnClean.Enabled = $Enabled } catch {} }
    if ($script:BtnOpenTemp) { try { $script:BtnOpenTemp.Enabled = $Enabled } catch {} }
    if ($script:BtnRefreshOverview) { $script:BtnRefreshOverview.Enabled = $Enabled }
    if ($script:BtnClearHistory) { $script:BtnClearHistory.Enabled = $Enabled }
    if ($script:BtnGameOn) { try { $script:BtnGameOn.Enabled = $Enabled } catch {} }
    if ($script:BtnGameOff) { try { $script:BtnGameOff.Enabled = $Enabled } catch {} }
    if ($script:BtnRamTrim) { try { $script:BtnRamTrim.Enabled = $Enabled } catch {} }
    if ($script:BtnAdmin) { try { $script:BtnAdmin.Enabled = $Enabled } catch {} }
    if ($script:BtnTheme) { try { $script:BtnTheme.Enabled = $Enabled } catch {} }
}

function Run-Cleanup {
    if ($script:Busy) { return }
    $chosen = @()
    foreach ($def in $script:CleanupDefs) {
        $cb = $script:OptChecks[$def.Key]
        if ($cb -and $cb.Checked -and $cb.Enabled) { $chosen += $def.Key }
    }
    if ($chosen.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Отметьте хотя бы один пункт для очистки.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    if (-not (Show-ConfirmClean -Keys $chosen)) { return }

    $script:Busy = $true
    Set-ButtonsEnabled $false
    $totalFreed = [int64]0
    $totalOk = 0
    $totalFail = 0
    $map = @{}
    foreach ($def in $script:CleanupDefs) { $map[$def.Key] = $def }
    $names = @()
    foreach ($k in $chosen) { $names += $map[$k].Title }
    Write-Log ('━━ Начало очистки: ' + ($names -join ', ')) 'head'
    try {
        try {
            foreach ($k in $chosen) {
                $def = $map[$k]
                $script:LblCleanStatus.Text = "Очищаю: $($def.Title)…"
                [System.Windows.Forms.Application]::DoEvents()
                try {
                    $r = Clear-Category $def
                    $totalOk += [int]$r.Ok; $totalFail += [int]$r.Fail; $totalFreed += [int64]$r.Bytes
                    if ($r.Empty) { Write-Log "$($def.Title): уже пусто." 'info' }
                    elseif ($r.Error) {
                        $friendly = Get-FriendlyCleanError ([string]$r.Error)
                        Write-Log ("{0}: удалено {1}, пропущено {2}, освобождено {3}. {4}" -f $def.Title, $r.Ok, $r.Fail, (Format-Bytes $r.Bytes), $friendly) 'warn'
                    }
                    else {
                        $logKind = 'ok'
                        if ([int]$r.Fail -gt 0 -and [int]$r.Ok -gt 0) { $logKind = 'warn' }
                        elseif ([int]$r.Fail -gt 0 -and [int]$r.Ok -eq 0) { $logKind = 'err' }
                        Write-Log ("{0}: удалено {1}, пропущено {2}, освобождено {3}." -f $def.Title, $r.Ok, $r.Fail, (Format-Bytes $r.Bytes)) $logKind
                    }
                } catch { Write-Log "$($def.Title): ошибка — $($_.Exception.Message)" 'err' }
            }
        } catch { Write-Log ('Очистка прервана: ' + $_.Exception.Message) 'err' }

        foreach ($k in $chosen) {
            $def = $map[$k]
            try {
                $m = Measure-Category $def
                $script:LastSizes[$k] = [int64]$m.Bytes
                if ($def.Kind -eq 'recycle' -and $m.Count -eq 0) { $script:OptSizes[$k].Text = 'пусто' }
                else { $script:OptSizes[$k].Text = Format-Bytes $m.Bytes }
            } catch {}
            [System.Windows.Forms.Application]::DoEvents()
        }
        Add-HistoryEntry -Action 'Очистка' -Freed $totalFreed -Ok $totalOk -Fail $totalFail -Details ($names -join ', ')
        $summary = "Готово! Освобождено: $(Format-Bytes $totalFreed) (объектов: $totalOk, пропущено: $totalFail)"
        Write-Log ('━━ ' + $summary) 'head'
        $script:LblCleanStatus.Text = $summary
        try { Update-CleanSizes; Update-HistoryView } catch {}
        Show-DoneClean -Freed $totalFreed -Ok $totalOk -Fail $totalFail
        $script:LastHealthAt = $null
        $script:Form.BeginInvoke([Action]{
            try { $null = Refresh-HealthIfStale; Update-Overview; Update-RamLabel } catch {}
        }) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-Scan {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblCleanStatus.Text = 'Сканирую категории…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        try {
            foreach ($def in $script:CleanupDefs) {
                $script:OptSizes[$def.Key].Text = '…'
            }
            [System.Windows.Forms.Application]::DoEvents()
            foreach ($def in $script:CleanupDefs) {
                if ($def.Admin -and -not $script:IsAdmin) {
                    $script:OptSizes[$def.Key].Text = 'нужны права администратора'
                    if ($script:LastSizes.ContainsKey($def.Key)) { $script:LastSizes.Remove($def.Key) }
                    [System.Windows.Forms.Application]::DoEvents()
                    continue
                }
                try {
                    $m = Measure-Category $def
                    $script:LastSizes[$def.Key] = [int64]$m.Bytes
                    $script:OptSizes[$def.Key].Text = Format-Bytes $m.Bytes
                } catch {
                    if ($script:LastSizes.ContainsKey($def.Key)) { $script:LastSizes.Remove($def.Key) }
                    $script:OptSizes[$def.Key].Text = 'ошибка'
                }
                [System.Windows.Forms.Application]::DoEvents()
            }
            Write-Log 'Анализ обновлён.' 'ok'
            $script:LblCleanStatus.Text = 'Готово. Отметьте нужные пункты и нажмите «Очистить выбранное».'
            Update-CleanSizes
        } catch {
            Write-Log ('Ошибка сканирования: ' + $_.Exception.Message) 'err'
            $script:LblCleanStatus.Text = 'Ошибка сканирования.'
        }
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-GameMode {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblGameStatus.Text = 'Включаю игровой режим…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $res = Set-PowerPlan -Guid $script:PowerPlanHigh
        if (-not $res.Ok) {
            if (-not $script:IsAdmin) {
                $script:LblGameStatus.Text = 'Не удалось переключить план питания (нужны права администратора).'
            } else {
                $script:LblGameStatus.Text = 'Не удалось переключить план питания: ' + $res.Message
            }
            Write-Log ('Игровой режим: ошибка переключения плана — ' + $res.Message) 'err'
            return
        }
        $trim = Invoke-RamTrim
        $script:LblGameStatus.Text = "Игровой режим включён. Освобождено $(Format-Bytes $trim.FreedBytes) RAM."
        Update-GameView
        Update-HistoryView
        Write-Log ("Игровой режим: план «Высокая производительность», освобождено $(Format-Bytes $trim.FreedBytes) RAM.") 'ok'
        Add-HistoryEntry -Action 'Игровой режим' -Freed $trim.FreedBytes -Ok 1 -Fail 0 -Details 'план питания + RAM'
        $script:LastHealthAt = $null
        $script:Form.BeginInvoke([Action]{
            try { $null = Refresh-HealthIfStale; Update-Overview; Update-RamLabel } catch {}
        }) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-NormalMode {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblGameStatus.Text = 'Возвращаю обычный режим…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $res = Set-PowerPlan -Guid $script:PowerPlanBalanced
        if (-not $res.Ok) {
            if (-not $script:IsAdmin) { $script:LblGameStatus.Text = 'Не удалось вернуть сбалансированный план питания (нужны права администратора).' }
            else { $script:LblGameStatus.Text = 'Не удалось вернуть сбалансированный план питания: ' + $res.Message }
            Write-Log ('Обычный режим: ошибка — ' + $res.Message) 'err'
            return
        }
        $script:LblGameStatus.Text = 'Обычный режим: сбалансированный план питания.'
        Update-GameView
        Update-HistoryView
        Write-Log 'План питания возвращён на «Сбалансированную».' 'ok'
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-RamFree {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblRamStatus.Text = 'Освобождаю память…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $trim = Invoke-RamTrim
        $script:LblRamStatus.Text = ("Освобождено {0} RAM, затронуто процессов: {1}." -f (Format-Bytes $trim.FreedBytes), $trim.Trimmed)
        Update-RamLabel
        Update-HistoryView
        Write-Log ("Освобождение RAM: {0}, процессов: {1}." -f (Format-Bytes $trim.FreedBytes), $trim.Trimmed) 'ok'
        Add-HistoryEntry -Action 'Освобождение RAM' -Freed $trim.FreedBytes -Ok $trim.Trimmed -Fail 0 -Details 'EmptyWorkingSet'
        $script:LastHealthAt = $null
        $script:Form.BeginInvoke([Action]{
            try { $null = Refresh-HealthIfStale; Update-Overview; Update-RamLabel } catch {}
        }) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Start-OverviewTimer {
    if ($script:OverviewTimer) { return }
    $script:OverviewTimer = New-Object System.Windows.Forms.Timer
    $script:OverviewTimer.Interval = 1000
    $script:OverviewTimer.Add_Tick({
        if ($script:Busy) { return }
        try {
            $m = Get-MemoryInfo
            $cpu = $null
            try { $c = [MultiCleanNative]::GetCpuLoad(); if ($c -ge 0) { $cpu = [int][math]::Round($c) } } catch {}
            if ($null -ne $cpu) { $script:Chart.AddSample([double]$cpu, [double]$m.Pct) }
            $script:StatValues['Ram'].Text = ('{0:N1} ГБ' -f $m.Used)
            $script:StatSubs['Ram'].Text = ('используется из {0:N1} ГБ • {1}%' -f $m.Total, $m.Pct)
            $script:StatBars['Ram'].Value = $m.Pct
            if ($null -ne $cpu) {
                $script:StatValues['Cpu'].Text = "$cpu%"
                $script:StatBars['Cpu'].Value = $cpu
            }
        } catch {}
    })
    $script:OverviewTimer.Start()
}

$script:BtnAdmin.Add_Click({
    if ($script:Busy) { return }
    $launcher = [string]$env:MULTICLEAN_LAUNCHER
    $useLauncher = ($launcher -ne '' -and (Test-Path -LiteralPath $launcher))
    if (-not $useLauncher -and -not $script:ScriptPath) {
        try { if ($MyInvocation.MyCommand -and $MyInvocation.MyCommand.Path) { $script:ScriptPath = $MyInvocation.MyCommand.Path } } catch {}
    }
    if (-not $useLauncher -and -not $script:ScriptPath) {
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Не удалось определить путь для перезапуска.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    try {
        if ($useLauncher) {
            Start-Process -FilePath $launcher -Verb RunAs -ErrorAction Stop | Out-Null
        } else {
            $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
            if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }
            Start-Process -FilePath $psExe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$($script:ScriptPath)`"" -Verb RunAs -ErrorAction Stop | Out-Null
        }
        $script:Form.Close()
    } catch {
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Запуск от администратора отменён или не удался.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    }
})

$script:NavButtons['overview'].Add_Click({ if (-not $script:Busy) { Set-Page 'overview' } })
$script:NavButtons['cleanup'].Add_Click({ if (-not $script:Busy) { Set-Page 'cleanup' } })
$script:NavButtons['optimize'].Add_Click({ if (-not $script:Busy) { Set-Page 'optimize' } })
$script:NavButtons['history'].Add_Click({ if (-not $script:Busy) { Set-Page 'history' } })

$script:BtnTheme.Add_Click({
    if ($script:Busy) { return }
    $script:DarkTheme = -not $script:DarkTheme
    Save-Settings
    Apply-Theme
    Update-Badge
    Render-Log
    try { Update-Overview } catch {}
})

$script:BtnRefreshOverview.Add_Click({
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblOverviewUpdated.Text = 'Идёт анализ…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $script:LastHealth = Get-HealthData
        $script:LastHealthAt = Get-Date
        Update-Overview
    } catch { Write-Log ('Ошибка анализа: ' + $_.Exception.Message) 'err' }
    finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
})

$script:BtnScan.Add_Click({ if (-not $script:Busy) { Invoke-Scan } })
$script:BtnClean.Add_Click({ if (-not $script:Busy) { Run-Cleanup } })
$script:BtnOpenTemp.Add_Click({
    if ($script:Busy) { return }
    try { Start-Process 'explorer.exe' -ArgumentList "`"$env:TEMP`"" } catch {}
})
$script:BtnGameOn.Add_Click({ if (-not $script:Busy) { Invoke-GameMode } })
$script:BtnGameOff.Add_Click({ if (-not $script:Busy) { Invoke-NormalMode } })
$script:BtnRamTrim.Add_Click({ if (-not $script:Busy) { Invoke-RamFree } })
$script:BtnClearHistory.Add_Click({
    if ($script:Busy) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show($script:Form, 'Удалить историю очисток? Это действие необратимо.', 'MultiClean — подтверждение', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    try {
        Clear-HistoryFile
        $stillExists = $false
        try { if ($script:HistoryPath) { $stillExists = Test-Path -LiteralPath $script:HistoryPath } } catch {}
        if ($stillExists) {
            Write-Log 'Не удалось удалить файл истории — он занят или защищён.' 'err'
            [System.Windows.Forms.MessageBox]::Show($script:Form, 'Не удалось удалить историю: файл занят или защищён.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } else {
            Write-Log 'История очисток удалена.' 'ok'
        }
        Update-HistoryView
    } catch {
        Write-Log ('Не удалось очистить историю: ' + $_.Exception.Message) 'err'
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Не удалось очистить историю.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
})

$script:Form.Add_FormClosing({
    param($s, $e)
    if ($script:Busy) {
        $e.Cancel = $true
        try { $script:LblCleanStatus.Text = 'Идёт операция, пожалуйста подождите…' } catch {}
        try { $script:Form.Activate() } catch {}
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Идёт операция. Дождитесь её завершения, затем закройте окно.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    try { if ($script:OverviewTimer) { $script:OverviewTimer.Stop(); $script:OverviewTimer.Dispose(); $script:OverviewTimer = $null } } catch {}
})

$script:Form.Add_Shown({
    try { $script:Form.WindowState = 'Normal'; $script:Form.BringToFront(); $script:Form.Activate() } catch {}
    Update-Badge
    if ($script:IsAdmin) {
        Write-Log 'Запущено с правами администратора — доступны все пункты очистки.' 'ok'
    } else {
        Write-Log 'Запущено от имени пользователя. Пункты с пометкой «нужен администратор» отключены — нажмите кнопку вверху, чтобы перезапустить MultiClean с правами.' 'warn'
    }
    Write-Log 'Ничего не удаляется без вашего подтверждения.' 'info'

    $drive = Get-DriveStats
    $mem = Get-MemoryInfo
    $up = Get-UptimeInfo
    $os = Get-OsInfo
    $cpuQuick = $null
    try { $c = [MultiCleanNative]::GetCpuLoad(); if ($c -ge 0) { $cpuQuick = [int][math]::Round($c) } } catch {}
    $quickFreePct = 0
    if ($drive.Total -gt 0) { $quickFreePct = [int][math]::Round($drive.Free / $drive.Total * 100) }
    $quickUsedPct = 100 - $quickFreePct

    $quick = [pscustomobject]@{
        Score = 0; Status = 'Анализ…'; Recommendations = @('Анализ системы выполняется…')
        DiskTotal = $drive.Total; DiskFree = $drive.Free; DiskFreePct = $quickFreePct
        DiskModel = ''; DiskMedia = ''
        RamTotal = $mem.Total; RamUsed = $mem.Used; RamPct = $mem.Pct
        CpuName = ''; CpuCores = 0; CpuThreads = 0; CpuSpeedMhz = 0; CpuLoad = $cpuQuick
        GpuNames = ''; OsName = $os.Name; OsBuild = $os.Build; LastUpdate = ''
        UptimeSeconds = $up.Seconds; UptimeText = $up.Text; UptimeDays = $up.Days
        Defender = $null; Firewall = $null; PendingReboot = $false; WindowsOld = $false
        Network = ''; TopProcesses = @()
    }
    $script:LastHealth = $quick
    $script:LastHealthAt = $null
    try {
        $script:StatValues['Disk'].Text = ('{0:N1} ГБ' -f ($drive.Free / 1GB))
        $script:StatSubs['Disk'].Text = ('свободно из {0:N0} ГБ • занято {1}%' -f ($drive.Total / 1GB), $quickUsedPct)
        $script:StatBars['Disk'].Value = $quickUsedPct
        $script:StatValues['Ram'].Text = ('{0:N1} ГБ' -f $mem.Used)
        $script:StatSubs['Ram'].Text = ('используется из {0:N1} ГБ • {1}%' -f $mem.Total, $mem.Pct)
        $script:StatBars['Ram'].Value = $mem.Pct
        if ($null -ne $cpuQuick) { $script:StatValues['Cpu'].Text = "$cpuQuick%"; $script:StatBars['Cpu'].Value = $cpuQuick }
        else { $script:StatValues['Cpu'].Text = '—'; $script:StatBars['Cpu'].Value = 0 }
        $script:StatSubs['Cpu'].Text = 'текущая загрузка процессора'
        $script:StatValues['Uptime'].Text = $up.Text
        $script:StatSubs['Uptime'].Text = ('{0} • {1}' -f $os.Name, $os.Build)
        $script:Gauge.Value = 0
        $script:Gauge.Caption = 'Анализ…'
        $script:DetailsBox.Text = 'Анализ системы выполняется…'
        $script:RecsBox.Text = 'Анализ системы выполняется…'
        $script:LblOverviewUpdated.Text = 'Идёт анализ…'
        Update-GameView
        Update-HistoryView
    } catch {}

    $script:Form.BeginInvoke([Action]{
        try {
            try {
                $script:LastHealth = Get-HealthData
            } catch { Write-Log ('Ошибка анализа: ' + $_.Exception.Message) 'err' }
            $script:LastHealthAt = Get-Date
            try { Update-Overview } catch {}
            Set-Page 'overview'
            Start-OverviewTimer
            try {
                $m = Get-MemoryInfo
                $cpu0 = $null
                if ($script:LastHealth -and $null -ne $script:LastHealth.CpuLoad) { $cpu0 = [double]$script:LastHealth.CpuLoad }
                if ($null -ne $cpu0) { $script:Chart.AddSample($cpu0, [double]$m.Pct) }
            } catch {}
            Invoke-Scan
        } catch { Write-Log ('Ошибка первичной загрузки: ' + $_.Exception.Message) 'err' }
    }) | Out-Null
})

[void][System.Windows.Forms.Application]::Run($script:Form)
