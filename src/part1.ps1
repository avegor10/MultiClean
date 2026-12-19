param([switch]$SelfTest)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if (-not ('MultiCleanNative' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;

public class MultiCleanDirStat
{
    public long Bytes;
    public int Count;
}

public static class MultiCleanNative
{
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

    public static double GetCpuLoad()
    {
        try
        {
            using (System.Diagnostics.PerformanceCounter pc = new System.Diagnostics.PerformanceCounter("Processor", "% Processor Time", "_Total"))
            {
                pc.NextValue();
                System.Threading.Thread.Sleep(150);
                double v = pc.NextValue();
                if (v < 0) v = 0;
                if (v > 100) v = 100;
                return v;
            }
        }
        catch { return -1; }
    }
}
'@
}

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
$ErrorActionPreference = 'Stop'

if (-not $SelfTest) {
    if (-not ('MultiCleanConsole' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class MultiCleanConsole {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@
    }
    $script:ConsoleHandle = [MultiCleanConsole]::GetConsoleWindow()
    if ($script:ConsoleHandle -ne [IntPtr]::Zero) { [void][MultiCleanConsole]::ShowWindow($script:ConsoleHandle, 0) }
}

function Get-HexColor([string]$hex) { return [System.Drawing.ColorTranslator]::FromHtml($hex) }

function Format-Bytes([double]$b) {
    if ($b -ge 1GB) { return ('{0:N2} ГБ' -f ($b / 1GB)) }
    if ($b -ge 1MB) {
        if ($b -lt 100MB) { return ('{0:N1} МБ' -f ($b / 1MB)) }
        return ('{0:N0} МБ' -f ($b / 1MB))
    }
    if ($b -ge 1KB) { return ('{0:N0} КБ' -f ($b / 1KB)) }
    return ('{0} Б' -f [int]$b)
}

function Get-DirInfo {
    param([string]$Path)
    try {
        $st = [MultiCleanNative]::ScanDirectory($Path)
        return [pscustomobject]@{ Bytes = [int64]$st.Bytes; Count = [int]$st.Count }
    } catch {
        return [pscustomobject]@{ Bytes = [int64]0; Count = 0 }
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

function Get-RecycleInfo {
    $cnt = 0; $bytes = [int64]0
    try {
        $sh = New-Object -ComObject Shell.Application
        $items = $sh.Namespace(10).Items()
        $cnt = $items.Count
        foreach ($it in $items) { try { $bytes += [int64]$it.Size } catch {} }
    } catch {}
    return [pscustomobject]@{ Count = $cnt; Bytes = $bytes }
}

function Get-ScanData {
    $os = Get-CimInstance Win32_OperatingSystem
    $drive = Get-PSDrive -Name C
    $reg = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $uptime = New-TimeSpan -Start $os.LastBootUpTime -End (Get-Date)
    if ($uptime.Days -gt 0) { $upStr = "$($uptime.Days) д $($uptime.Hours) ч" }
    elseif ($uptime.Hours -gt 0) { $upStr = "$($uptime.Hours) ч $($uptime.Minutes) мин" }
    else { $upStr = "$($uptime.Minutes) мин" }
    $ramTotal = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    $ramUsed = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 1)
    $now = Get-Date

    $cpuLoad = $null
    try {
        $c = [MultiCleanNative]::GetCpuLoad()
        if ($c -ge 0) { $cpuLoad = [int][math]::Round($c) }
    } catch {}
    if ($null -eq $cpuLoad) {
        try { $cpuLoad = (Get-CimInstance Win32_Processor | Select-Object -First 1).LoadPercentage } catch {}
    }

    $uPath = Join-Path $env:LOCALAPPDATA 'Temp'
    $uStat = [MultiCleanNative]::ScanTemp($uPath, $now.AddHours(-12).ToUniversalTime())
    $uBytes = [int64]$uStat.Bytes
    $uCount = [int]$uStat.Count

    $wPath = 'C:\Windows\Temp'
    $wStat = [MultiCleanNative]::ScanTemp($wPath, $now.AddDays(-7).ToUniversalTime())
    $wBytes = [int64]$wStat.Bytes
    $wCount = [int]$wStat.Count

    $shBytes = [int64]0
    foreach ($sp in @((Join-Path $env:LOCALAPPDATA 'D3DSCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache'))) { $shBytes += (Get-DirInfo $sp).Bytes }

    $wu = Get-DirInfo 'C:\Windows\SoftwareDistribution\Download'
    $bin = Get-RecycleInfo

    return [pscustomobject]@{
        OsName = ($os.Caption -replace '^Майкрософт\s+', '')
        Build = "$($reg.CurrentBuild).$($reg.UBR)"
        CpuLoad = $cpuLoad
        RamUsed = $ramUsed
        RamTotal = $ramTotal
        FreeDisk = [int64]$drive.Free
        TotalDisk = [int64]($drive.Used + $drive.Free)
        Uptime = $upStr
        UserTempBytes = [int64]$uBytes
        UserTempCount = $uCount
        WinTempBytes = [int64]$wBytes
        WinTempCount = $wCount
        ShaderBytes = [int64]$shBytes
        WuBytes = [int64]$wu.Bytes
        WuCount = $wu.Count
        RecycleCount = $bin.Count
        RecycleBytes = [int64]$bin.Bytes
    }
}
