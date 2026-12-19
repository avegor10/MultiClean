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
    [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr hObject);
    [DllImport("psapi.dll")] private static extern bool EmptyWorkingSet(IntPtr hProcess);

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
            if (!_cpuStarted || total <= _prevTotal || (DateTime.UtcNow - _prevCpuAt).TotalMilliseconds < 50)
            {
                InitCpu();
                System.Threading.Thread.Sleep(100);
                if (!ReadSystemTimes(out idle, out total)) return -1;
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
        Process[] procs = Process.GetProcesses();
        try
        {
            for (int i = 0; i < procs.Length; i++)
            {
                Process p = procs[i];
                IntPtr h = IntPtr.Zero;
                try
                {
                    if (p.Id <= 4) continue;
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
                if (d.LastWriteTimeUtc < cutoffUtc)
                {
                    stat.Count++;
                    if ((d.Attributes & FileAttributes.ReparsePoint) == FileAttributes.ReparsePoint) continue;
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

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
$ErrorActionPreference = 'Stop'

if (-not $SelfTest) {
    try {
        $h = [MultiCleanNative]::GetConsoleWindow()
        if ($h -ne [IntPtr]::Zero) { [void][MultiCleanNative]::ShowWindow($h, 0) }
    } catch {}
}

function Format-Bytes([double]$b) {
    if ($b -ge 1GB) { return ('{0:N2} ГБ' -f ($b / 1GB)) }
    if ($b -ge 1MB) {
        if ($b -lt 100MB) { return ('{0:N1} МБ' -f ($b / 1MB)) }
        return ('{0:N0} МБ' -f ($b / 1MB))
    }
    if ($b -ge 1KB) { return ('{0:N0} КБ' -f ($b / 1KB)) }
    return ('{0} Б' -f [int]$b)
}

function Get-DriveStats {
    try {
        $d = New-Object System.IO.DriveInfo('C')
        return [pscustomobject]@{ Total = [int64]$d.TotalSize; Free = [int64]$d.AvailableFreeSpace }
    } catch {
        try {
            $drv = Get-PSDrive -Name C
            return [pscustomobject]@{ Total = [int64]($drv.Used + $drv.Free); Free = [int64]$drv.Free }
        } catch {
            return [pscustomobject]@{ Total = [int64]0; Free = [int64]0 }
        }
    }
}

function Get-OsInfo {
    try {
        $reg = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        $name = [string]$reg.ProductName
        $buildNum = 0
        if ($null -ne $reg.CurrentBuildNumber) { $buildNum = [int]$reg.CurrentBuildNumber }
        elseif ($reg.CurrentBuild) { $buildNum = [int]$reg.CurrentBuild }
        if ($buildNum -ge 22000 -and $name -match 'Windows 10') { $name = $name -replace 'Windows 10', 'Windows 11' }
        $ubr = 0
        if ($null -ne $reg.UBR) { $ubr = [int]$reg.UBR }
        $build = ''
        if ($reg.CurrentBuild) { $build = "$($reg.CurrentBuild).$ubr" } else { $build = "$buildNum.$ubr" }
        return [pscustomobject]@{ Name = $name; Build = $build }
    } catch {
        return [pscustomobject]@{ Name = 'Windows'; Build = '' }
    }
}

function Get-CpuName {
    try {
        $v = (Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction Stop).ProcessorNameString
        return (($v -replace '\s+', ' ').Trim())
    } catch { return 'Неизвестно' }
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
            $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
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
            $up = (Get-Date) - (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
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
        $nics = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.NetworkInterfaceType -ne 'Loopback' -and $_.NetworkInterfaceType -ne 'Tunnel' }
        foreach ($nic in @($nics)) {
            $ip = ''
            try {
                $props = $nic.GetIPProperties()
                $addr = $props.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' } | Select-Object -First 1
                if ($addr) { $ip = $addr.Address.IPAddressToString }
            } catch {}
            if (-not $ip) { continue }
            $mbps = 0
            try { $mbps = [math]::Round($nic.Speed / 1MB) } catch {}
            $name = $nic.Name
            if ($nic.NetworkInterfaceType -eq 'Wireless80211') { $name = 'Wi-Fi' }
            elseif ($nic.NetworkInterfaceType -eq 'Ethernet') { $name = 'Ethernet' }
            $sp = ''
            if ($mbps -gt 0) { $sp = " • $mbps Мбит/с" }
            return "$name • $ip$sp"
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

function Get-HealthData {
    $disk = Get-DriveStats
    $mem = Get-MemoryInfo
    $cpuLoad = $null
    try {
        $c = [MultiCleanNative]::GetCpuLoad()
        if ($c -ge 0) { $cpuLoad = [int][math]::Round($c) }
    } catch {}
    $os = Get-OsInfo
    $uptime = Get-UptimeInfo
    $cpuName = Get-CpuName
    $cpuCores = 0; $cpuThreads = 0; $cpuSpeed = 0
    try {
        $proc = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        if ($proc) {
            $cpuCores = [int]$proc.NumberOfCores
            $cpuThreads = [int]$proc.NumberOfLogicalProcessors
            $cpuSpeed = [int]$proc.MaxClockSpeed
            if ($null -eq $cpuLoad -and $null -ne $proc.LoadPercentage) { $cpuLoad = [int]$proc.LoadPercentage }
        }
    } catch {}
    if ($cpuCores -le 0) {
        $cpuThreads = [Environment]::ProcessorCount
        $cpuCores = [int][math]::Max(1, [math]::Ceiling($cpuThreads / 2.0))
    }
    $gpuNames = Get-GpuNames
    $diskModel = ''; $diskMedia = ''
    try {
        $dd = Get-CimInstance Win32_DiskDrive -ErrorAction Stop | Sort-Object Size -Descending | Select-Object -First 1
        if ($dd) { $diskModel = [string]$dd.Model; $diskMedia = [string]$dd.MediaType }
    } catch {}
    $lastUpdate = ''
    try {
        $qf = Get-CimInstance Win32_QuickFixEngineering -ErrorAction Stop | Sort-Object InstalledOn -Descending | Select-Object -First 1
        if ($qf) { $lastUpdate = [string]$qf.HotFixID }
    } catch {}
    $defender = $null
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if ($null -ne $mp.RealTimeProtectionEnabled) { $defender = [bool]$mp.RealTimeProtectionEnabled }
    } catch {}
    $firewall = $null
    try {
        $fw = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
        if ($fw.Count -gt 0) {
            $enabledCount = @($fw | Where-Object { $_.Enabled }).Count
            $firewall = ($enabledCount -eq $fw.Count)
        }
    } catch {}
    $pendingReboot = $false
    try {
        $pendingReboot = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\WindowsUpdate\Auto Update\RebootRequired')
    } catch {}
    $winOld = $false
    try { $winOld = Test-Path -LiteralPath 'C:\Windows.old' } catch {}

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
    $defScore = 10
    if ($defender -eq $true) { $defScore = 20 } elseif ($defender -eq $false) { $defScore = 0 }
    $fwScore = 5
    if ($firewall -eq $true) { $fwScore = 10 } elseif ($firewall -eq $false) { $fwScore = 0 }
    $stabScore = 10
    if ($pendingReboot) { $stabScore -= 5 }
    if ($winOld) { $stabScore -= 5 }
    if ($stabScore -lt 0) { $stabScore = 0 }
    $score = [int]($diskScore + $ramScore + $cpuScore + $defScore + $fwScore + $stabScore)
    if ($score -gt 100) { $score = 100 }
    if ($score -lt 0) { $score = 0 }
    $status = 'Есть проблемы'
    if ($score -ge 85) { $status = 'Отлично' } elseif ($score -ge 70) { $status = 'Хорошо' } elseif ($score -ge 50) { $status = 'Требует внимания' }

    $recs = @()
    if ($diskFreePct -lt 15) { $recs += "Мало свободного места на диске C: (свободно $diskFreePct%) — очистите временные файлы." }
    if ($mem.Pct -ge 85) { $recs += "Высокая загрузка памяти ($($mem.Pct)%) — закройте лишние приложения или освободите RAM." }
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
        DiskTotal = $disk.Total; DiskFree = $disk.Free; DiskFreePct = $diskFreePct; DiskModel = $diskModel; DiskMedia = $diskMedia
        RamTotal = $mem.Total; RamUsed = $mem.Used; RamPct = $mem.Pct
        CpuName = $cpuName; CpuCores = $cpuCores; CpuThreads = $cpuThreads; CpuSpeedMhz = $cpuSpeed; CpuLoad = $cpuLoad
        GpuNames = $gpuNames; OsName = $os.Name; OsBuild = $os.Build; LastUpdate = $lastUpdate
        UptimeSeconds = $uptime.Seconds; UptimeText = $uptime.Text; UptimeDays = $uptime.Days
        Defender = $defender; Firewall = $firewall; PendingReboot = $pendingReboot; WindowsOld = $winOld
        Network = $net; TopProcesses = @($top)
    }
}

function Get-ItemBytes($item) {
    if ($item.PSIsContainer) {
        try {
            if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return [int64]0 }
            return [int64]([MultiCleanNative]::ScanDirectory($item.FullName).Bytes)
        } catch { return [int64]0 }
    }
    return [int64]$item.Length
}
