
# ===== part1.ps1 =====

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


# ===== part2.ps1 =====


function Remove-ItemCounted($Item) {
    $size = [int64]0
    try { $size = Get-ItemBytes $Item } catch {}
    try {
        Remove-Item -LiteralPath $Item.FullName -Recurse -Force -ErrorAction Stop
        return [pscustomobject]@{ Ok = $true; Bytes = $size }
    } catch { return [pscustomobject]@{ Ok = $false; Bytes = 0 } }
}

function Clear-OldInDir {
    param([string]$Path, [datetime]$Cutoff)
    $items = @()
    if (Test-Path -LiteralPath $Path) { $items = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $Cutoff }) }
    $freed = [int64]0; $ok = 0; $fail = 0
    foreach ($i in $items) {
        $r = Remove-ItemCounted $i
        if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
        [System.Windows.Forms.Application]::DoEvents()
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Clear-ShaderCache {
    $paths = @((Join-Path $env:LOCALAPPDATA 'D3DSCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache'))
    $freed = [int64]0; $ok = 0; $fail = 0
    foreach ($p in $paths) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $items = @(Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue)
        foreach ($i in $items) {
            $r = Remove-ItemCounted $i
            if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
            [System.Windows.Forms.Application]::DoEvents()
        }
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Clear-WuCache {
    $p = 'C:\Windows\SoftwareDistribution\Download'
    $freed = [int64]0; $ok = 0; $fail = 0
    if (Test-Path -LiteralPath $p) {
        $items = @(Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue)
        foreach ($i in $items) {
            $r = Remove-ItemCounted $i
            if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
            [System.Windows.Forms.Application]::DoEvents()
        }
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Write-Log {
    param([string]$Message, [string]$Kind = 'info')
    if (-not $script:TxtLog) { return }
    $col = switch ($Kind) {
        'ok'   { [System.Drawing.Color]::FromArgb(110, 231, 183) }
        'warn' { [System.Drawing.Color]::FromArgb(252, 211, 77) }
        'err'  { [System.Drawing.Color]::FromArgb(248, 113, 113) }
        'head' { [System.Drawing.Color]::FromArgb(125, 211, 252) }
        default { [System.Drawing.Color]::FromArgb(184, 199, 220) }
    }
    $script:TxtLog.SelectionStart = $script:TxtLog.TextLength
    $script:TxtLog.SelectionLength = 0
    $script:TxtLog.SelectionColor = $col
    $script:TxtLog.AppendText(("[{0}] {1}`r`n" -f (Get-Date -Format 'HH:mm:ss'), $Message))
    $script:TxtLog.ScrollToCaret()
}


# ===== part2b.ps1 =====


if ($SelfTest) {
    $s = Get-ScanData
    Write-Output ("OS=" + $s.OsName + " | build=" + $s.Build + " | CPU=" + $s.CpuLoad + "% | RAM=" + $s.RamUsed + "/" + $s.RamTotal + " GB | C_free=" + [math]::Round($s.FreeDisk / 1GB, 2) + " GB | uptime=" + $s.Uptime)
    Write-Output ("UserTemp=" + (Format-Bytes $s.UserTempBytes) + " (" + $s.UserTempCount + ") | WinTemp=" + (Format-Bytes $s.WinTempBytes) + " (" + $s.WinTempCount + ") | Shader=" + (Format-Bytes $s.ShaderBytes) + " | WU=" + (Format-Bytes $s.WuBytes) + " | Bin=" + $s.RecycleCount + "/" + (Format-Bytes $s.RecycleBytes))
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
}

public class RoundButton : Button
{
    private bool _hover;
    private bool _down;

    public int CornerRadius { get; set; }
    public Color HoverColor { get; set; }
    public Color PressColor { get; set; }
    public Color DisabledFill { get; set; }
    public Color DisabledText { get; set; }
    public Color BorderColor { get; set; }
    public int BorderThickness { get; set; }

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
            if (BorderThickness > 0 && !BorderColor.IsEmpty)
            {
                Color bc = Enabled ? BorderColor : Color.FromArgb(58, 72, 92);
                using (Pen pen = new Pen(bc, BorderThickness)) { g.DrawPath(pen, path); }
            }
            if (Focused && ShowFocusCues && Enabled)
            {
                Rectangle fr = new Rectangle(rect.X + 3, rect.Y + 3, Math.Max(1, rect.Width - 6), Math.Max(1, rect.Height - 6));
                using (GraphicsPath fp = MultiCleanDrawing.RoundedRect(fr, Math.Max(1, CornerRadius - 3)))
                using (Pen pen = new Pen(Color.FromArgb(190, 255, 255, 255), 1f))
                {
                    pen.DashStyle = DashStyle.Dot;
                    g.DrawPath(pen, fp);
                }
            }
        }

        Color fg = Enabled ? ForeColor : (!DisabledText.IsEmpty ? DisabledText : ForeColor);
        Rectangle textRect = new Rectangle(10, 0, Math.Max(1, Width - 20), Height);
        TextRenderer.DrawText(g, Text, Font, textRect, fg,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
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

    public ThemedCheckBox()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        FlatStyle = FlatStyle.Flat;
        Cursor = Cursors.Hand;
        AutoCheck = true;
        TextColor = Color.Empty;
        DisabledTextColor = Color.Empty;
        BoxColor = Color.Empty;
        BoxBorderColor = Color.Empty;
        HoverBoxBorderColor = Color.Empty;
        DisabledBoxColor = Color.Empty;
        DisabledBoxBorderColor = Color.Empty;
        CheckedColor = Color.Empty;
        CheckColor = Color.Empty;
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

        Color fill;
        if (on)
        {
            fill = Enabled ? CheckedColor : Color.FromArgb(76, 112, 140);
        }
        else
        {
            fill = Enabled ? BoxColor : DisabledBoxColor;
        }

        Color border;
        if (on)
        {
            border = Enabled ? CheckedColor : Color.FromArgb(120, 154, 188);
        }
        else
        {
            border = !Enabled ? DisabledBoxBorderColor : (_hover ? HoverBoxBorderColor : BoxBorderColor);
        }

        using (GraphicsPath path = MultiCleanDrawing.RoundedRect(boxRect, 5))
        {
            using (SolidBrush b = new SolidBrush(fill)) { g.FillPath(b, path); }
            using (Pen pen = new Pen(border, 1.5f)) { g.DrawPath(pen, path); }
            if (on)
            {
                Color cc = Enabled ? CheckColor : Color.FromArgb(220, 232, 245);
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
            using (Pen fp = new Pen(Color.FromArgb(160, 125, 211, 252), 1f))
            {
                fp.DashStyle = DashStyle.Dot;
                g.DrawRectangle(fp, focusRect);
            }
        }
    }
}
'@ -ReferencedAssemblies $refs
}

$script:Colors = @{
    Bg = '#0d1117'; Panel = '#161b22'; Card = '#1b2230'; Border = '#2d3748'
    Text = '#e6edf3'; Muted = '#8b949e'; Accent = '#3b82f6'; AccentDark = '#2563eb'
    Green = '#22c55e'; GreenDark = '#16a34a'; Red = '#ef4444'; Yellow = '#eab308'
}

$script:Form = New-Object System.Windows.Forms.Form
$script:Form.Text = 'MultiClean — очистка и здоровье Windows'
$script:Form.Size = New-Object System.Drawing.Size(1080, 760)
$script:Form.MinimumSize = New-Object System.Drawing.Size(900, 640)
$script:Form.StartPosition = 'CenterScreen'
$script:Form.BackColor = Get-HexColor $Colors.Bg
$script:Form.ForeColor = Get-HexColor $Colors.Text
$script:Form.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
$script:Form.KeyPreview = $true

$script:Form.Add_FormClosing({
    param($s, $e)
    if ($script:Busy) { $e.Cancel = $true; return }
})

$script:FontTitle = New-Object System.Drawing.Font('Segoe UI Semibold', 16, [System.Drawing.FontStyle]::Bold)
$script:FontCardValue = New-Object System.Drawing.Font('Segoe UI Semibold', 13, [System.Drawing.FontStyle]::Bold)
$script:FontCardLabel = New-Object System.Drawing.Font('Segoe UI', 9)
$script:FontSection = New-Object System.Drawing.Font('Segoe UI Semibold', 11, [System.Drawing.FontStyle]::Bold)
$script:FontSmall = New-Object System.Drawing.Font('Segoe UI', 8.5)
$script:FontLog = New-Object System.Drawing.Font('Consolas', 9)

function New-Label {
    param([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, $Font, [string]$Color, [string]$Orientation = 'TopLeft')
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.Location = New-Object System.Drawing.Point($X, $Y)
    $l.Size = New-Object System.Drawing.Size($W, $H)
    $l.Font = $Font
    $l.ForeColor = Get-HexColor $Color
    $l.BackColor = [System.Drawing.Color]::Transparent
    $l.TextAlign = $Orientation
    $l.AutoEllipsis = $false
    $script:Form.Controls.Add($l)
    return $l
}

function New-Button {
    param(
        [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H,
        [string]$Bg, [string]$Fg = '#ffffff',
        [int]$Radius = 12, [string]$Border = '',
        [string]$DisabledFill = '#182235', [string]$DisabledText = '#b0c0d6'
    )
    $b = New-Object RoundButton
    $b.Text = $Text
    $b.Location = New-Object System.Drawing.Point($X, $Y)
    $b.Size = New-Object System.Drawing.Size($W, $H)
    $b.BackColor = Get-HexColor $Bg
    $b.ForeColor = Get-HexColor $Fg
    $b.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 9.5)
    $b.CornerRadius = $Radius
    $c = Get-HexColor $Bg
    $b.HoverColor = [System.Drawing.Color]::FromArgb(255, [Math]::Min(255, $c.R + 22), [Math]::Min(255, $c.G + 22), [Math]::Min(255, $c.B + 22))
    $b.PressColor = [System.Drawing.Color]::FromArgb(255, [Math]::Max(0, $c.R - 18), [Math]::Max(0, $c.G - 18), [Math]::Max(0, $c.B - 18))
    $b.DisabledFill = Get-HexColor $DisabledFill
    $b.DisabledText = Get-HexColor $DisabledText
    $b.BorderThickness = 0
    if ($Border -ne '') {
        $b.BorderColor = Get-HexColor $Border
        $b.BorderThickness = 1
    }
    $script:Form.Controls.Add($b)
    return $b
}

$script:Title = New-Label -Text "MultiClean" -X 20 -Y 12 -W 300 -H 36 -Font $FontTitle -Color '#e6edf3'
$script:SubTitle = New-Label -Text "Безопасная очистка и здоровье Windows" -X 22 -Y 46 -W 400 -H 20 -Font $FontSmall -Color '#8b949e'

$script:Badge = New-Label -Text "Пользователь" -X 610 -Y 30 -W 180 -H 22 -Font $FontSmall -Color '#8b949e' -Orientation 'MiddleRight'
$script:BtnAdmin = New-Button -Text "Запустить от администратора" -X 800 -Y 21 -W 240 -H 36 -Bg '#1c2a40' -Fg '#e0f2fe' -Radius 17 -Border '#31537d'
$script:BtnAdmin.Add_Click({
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',"`"$($script:ScriptPath)`"" -Verb RunAs -ErrorAction Stop | Out-Null
        $script:Form.Close()
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Запуск от администратора отменён или не удался.", 'MultiClean', 'OK', 'Information')
    }
})

# --- Карточки ---
$cardW = 244; $cardH = 92; $gap = 14; $startX = 20; $cardY = 82
$cards = @(
    @{ Key = 'Disk'; Title = 'ДИСК C:'; Sub = ''; Value = '—'; BarColor = '#3b82f6' },
    @{ Key = 'Ram';  Title = 'ПАМЯТЬ'; Sub = ''; Value = '—'; BarColor = '#22c55e' },
    @{ Key = 'Cpu';  Title = 'ПРОЦЕССОР'; Sub = ''; Value = '—'; BarColor = '#eab308' },
    @{ Key = 'Uptime'; Title = 'АПТАЙМ'; Sub = ''; Value = '—'; BarColor = '#8b949e' }
)
$script:CardLabels = @{}
$script:CardBars = @{}
for ($i = 0; $i -lt $cards.Count; $i++) {
    $c = $cards[$i]
    $x = $startX + $i * ($cardW + $gap)
    $panel = New-Object System.Windows.Forms.Panel
    $panel.Location = New-Object System.Drawing.Point($x, $cardY)
    $panel.Size = New-Object System.Drawing.Size($cardW, $cardH)
    $panel.BackColor = Get-HexColor $Colors.Card
    $panel.Padding = New-Object System.Windows.Forms.Padding(12)
    $script:Form.Controls.Add($panel)

    $tl = New-Object System.Windows.Forms.Label
    $tl.Text = $c.Title; $tl.Location = New-Object System.Drawing.Point(12, 8); $tl.Size = New-Object System.Drawing.Size(210, 18)
    $tl.ForeColor = Get-HexColor '#8b949e'; $tl.Font = $FontSmall; $tl.BackColor = [System.Drawing.Color]::Transparent
    $panel.Controls.Add($tl)

    $vl = New-Object System.Windows.Forms.Label
    $vl.Text = '—'; $vl.Location = New-Object System.Drawing.Point(12, 26); $vl.Size = New-Object System.Drawing.Size(220, 26)
    $vl.ForeColor = Get-HexColor '#e6edf3'; $vl.Font = $FontCardValue; $vl.BackColor = [System.Drawing.Color]::Transparent
    $panel.Controls.Add($vl)
    $script:CardLabels[$c.Key] = $vl

    $sl = New-Object System.Windows.Forms.Label
    $sl.Text = ''; $sl.Location = New-Object System.Drawing.Point(12, 54); $sl.Size = New-Object System.Drawing.Size(220, 16)
    $sl.ForeColor = Get-HexColor '#8b949e'; $sl.Font = $FontSmall; $sl.BackColor = [System.Drawing.Color]::Transparent
    $panel.Controls.Add($sl)
    $script:CardLabels[$c.Key + 'Sub'] = $sl

    $bar = New-Object System.Windows.Forms.Panel
    $bar.Location = New-Object System.Drawing.Point(12, 74); $bar.Size = New-Object System.Drawing.Size(220, 8)
    $bar.BackColor = Get-HexColor '#2d3748'
    $fill = New-Object System.Windows.Forms.Panel
    $fill.Location = New-Object System.Drawing.Point(0, 0); $fill.Size = New-Object System.Drawing.Size(0, 8)
    $fill.BackColor = Get-HexColor $c.BarColor
    $bar.Controls.Add($fill)
    $panel.Controls.Add($bar)
    $script:CardBars[$c.Key] = $fill
}


# ===== part4.ps1 =====


$script:ScriptPath = $PSCommandPath
$script:Busy = $false
$script:Scan = $null
$script:TxtLog = $null

try {
    $proc = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    $script:IsAdmin = $proc.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { $script:IsAdmin = $false }

$script:Form.FormBorderStyle = 'FixedSingle'
$script:Form.MaximizeBox = $false
$script:Form.ClientSize = New-Object System.Drawing.Size(1064, 718)

# --- Список того, что можно почистить ---
$lblSec = New-Label -Text "Что можно почистить" -X 20 -Y 190 -W 300 -H 24 -Font $FontSection -Color '#e6edf3'
$script:OptChecks = @{}
$script:OptSizes = @{}
$script:OptRows = @{}

$optDefs = @(
    @{ Key = 'TempUser';    Text = "Временные файлы пользователя   ·   Temp старше 12 часов"; Admin = $false; Default = $true },
    @{ Key = 'TempWindows'; Text = "Temp Windows   ·   старше 7 дней, нужны права администратора"; Admin = $true;  Default = $false },
    @{ Key = 'ShaderCache'; Text = "Кэш шейдеров DirectX / NVIDIA   ·   пересоздаётся автоматически"; Admin = $false; Default = $true },
    @{ Key = 'WuCache';     Text = "Кэш загрузок Windows Update   ·   нужны права администратора"; Admin = $true;  Default = $false },
    @{ Key = 'RecycleBin';  Text = "Корзина   ·   БЕЗВОЗВРАТНО удаляет всё содержимое корзины"; Admin = $false; Default = $false }
)

$rowY = 222
foreach ($o in $optDefs) {
    $row = New-Object System.Windows.Forms.Panel
    $row.Location = New-Object System.Drawing.Point(20, $rowY)
    $row.Size = New-Object System.Drawing.Size(1024, 38)
    $row.BackColor = Get-HexColor '#111823'
    $script:Form.Controls.Add($row)

    $cb = New-Object ThemedCheckBox
    $cb.Text = $o.Text
    $cb.Location = New-Object System.Drawing.Point(16, 7)
    $cb.Size = New-Object System.Drawing.Size(686, 24)
    $cb.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $cb.ForeColor = Get-HexColor '#e6edf3'
    $cb.BackColor = Get-HexColor '#111823'
    $cb.TextColor = Get-HexColor '#e6edf3'
    $cb.DisabledTextColor = Get-HexColor '#a9bdd6'
    $cb.BoxColor = Get-HexColor '#0f1724'
    $cb.BoxBorderColor = Get-HexColor '#5f7a9c'
    $cb.HoverBoxBorderColor = Get-HexColor '#93c5fd'
    $cb.DisabledBoxColor = Get-HexColor '#141e2e'
    $cb.DisabledBoxBorderColor = Get-HexColor '#4b607a'
    $cb.CheckedColor = Get-HexColor '#3b82f6'
    $cb.CheckColor = Get-HexColor '#ffffff'
    $cb.Checked = [bool]$o.Default
    if ($o.Admin -and -not $script:IsAdmin) {
        $cb.Enabled = $false
    }
    $row.Controls.Add($cb)
    $script:OptChecks[$o.Key] = $cb

    $sz = New-Object System.Windows.Forms.Label
    $sz.Text = '…'
    $sz.Location = New-Object System.Drawing.Point(720, 9)
    $sz.Size = New-Object System.Drawing.Size(290, 20)
    $sz.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $sz.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 9.5)
    if ($o.Key -eq 'RecycleBin') { $sz.ForeColor = Get-HexColor '#fca5a5' } else { $sz.ForeColor = Get-HexColor '#7dd3fc' }
    $sz.BackColor = [System.Drawing.Color]::Transparent
    $row.Controls.Add($sz)
    $script:OptSizes[$o.Key] = $sz
    $script:OptRows[$o.Key] = $row
    $rowY += 42
}

# --- Кнопки действий ---
$script:BtnScan = New-Button -Text "Сканировать" -X 20 -Y 448 -W 148 -H 40 -Bg '#1f2a3c' -Fg '#e2e8f0' -Radius 12 -Border '#34445c'
$script:BtnClean = New-Button -Text "Очистить выбранное" -X 180 -Y 448 -W 214 -H 40 -Bg '#2563eb' -Fg '#ffffff' -Radius 12 -Border '#4f8ef7' -DisabledFill '#1b3a66' -DisabledText '#c2d6ee'
$script:BtnOpenTemp = New-Button -Text "Открыть Temp" -X 406 -Y 448 -W 148 -H 40 -Bg '#1f2a3c' -Fg '#cbd5e1' -Radius 12 -Border '#34445c'
$script:LblUpdated = New-Label -Text "" -X 690 -Y 456 -W 350 -H 20 -Font $FontSmall -Color '#8b949e' -Orientation 'MiddleRight'

$script:LblStatus = New-Label -Text "Готовлюсь к сканированию…" -X 22 -Y 496 -W 1020 -H 20 -Font $FontSmall -Color '#8b949e'

# --- Журнал ---
$lblLog = New-Label -Text "Журнал" -X 20 -Y 520 -W 200 -H 20 -Font $FontTitle -Color '#e6edf3'
$lblLog.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 10.5, [System.Drawing.FontStyle]::Bold)

$script:TxtLog = New-Object System.Windows.Forms.RichTextBox
$script:TxtLog.Location = New-Object System.Drawing.Point(20, 546)
$script:TxtLog.Size = New-Object System.Drawing.Size(1024, 158)
$script:TxtLog.Anchor = 'Top,Bottom,Left,Right'
$script:TxtLog.BackColor = Get-HexColor '#0a0f17'
$script:TxtLog.ForeColor = Get-HexColor '#c9d1d9'
$script:TxtLog.BorderStyle = 'FixedSingle'
$script:TxtLog.ReadOnly = $true
$script:TxtLog.Font = $FontLog
$script:TxtLog.DetectUrls = $false
$script:TxtLog.WordWrap = $true
$script:TxtLog.ScrollBars = 'Vertical'
$script:Form.Controls.Add($script:TxtLog)


# ===== part5.ps1 =====


function Update-Ui {
    $s = Get-ScanData
    $script:Scan = $s
    $totalGB = $s.TotalDisk / 1GB
    $freeGB = $s.FreeDisk / 1GB
    $usedPct = 0
    if ($s.TotalDisk -gt 0) { $usedPct = [math]::Round(($s.TotalDisk - $s.FreeDisk) / $s.TotalDisk * 100) }
    $script:CardLabels['Disk'].Text = ('{0:N1} ГБ' -f $freeGB)
    $script:CardLabels['DiskSub'].Text = ('свободно из {0:N0} ГБ • занято {1}%' -f $totalGB, $usedPct)
    $script:CardBars['Disk'].Width = [int][math]::Max(0, [math]::Min(220, [math]::Round($freeGB / $totalGB * 220)))

    $ramPct = 0
    if ($s.RamTotal -gt 0) { $ramPct = [math]::Round($s.RamUsed / $s.RamTotal * 100) }
    $script:CardLabels['Ram'].Text = ('{0:N1} ГБ' -f $s.RamUsed)
    $script:CardLabels['RamSub'].Text = ('используется из {0:N1} ГБ • {1}%' -f $s.RamTotal, $ramPct)
    $script:CardBars['Ram'].Width = [int][math]::Max(0, [math]::Min(220, [math]::Round($ramPct * 2.2)))

    $cpu = 0
    if ($s.CpuLoad -ne $null) { $cpu = [int]$s.CpuLoad }
    $script:CardLabels['Cpu'].Text = "$cpu%"
    $script:CardLabels['CpuSub'].Text = 'текущая загрузка процессора'
    $script:CardBars['Cpu'].Width = [int][math]::Max(0, [math]::Min(220, $cpu * 2.2))

    $script:CardLabels['Uptime'].Text = $s.Uptime
    $script:CardLabels['UptimeSub'].Text = ('{0} • {1}' -f $s.OsName, $s.Build)
    $script:CardBars['Uptime'].Width = 220

    $script:OptSizes['TempUser'].Text = (Format-Bytes $s.UserTempBytes)
    $script:OptSizes['TempWindows'].Text = (Format-Bytes $s.WinTempBytes)
    $script:OptSizes['ShaderCache'].Text = (Format-Bytes $s.ShaderBytes)
    $script:OptSizes['WuCache'].Text = (Format-Bytes $s.WuBytes)
    if ($s.RecycleCount -gt 0) { $script:OptSizes['RecycleBin'].Text = ("{0} объектов • {1}" -f $s.RecycleCount, (Format-Bytes $s.RecycleBytes)) }
    else { $script:OptSizes['RecycleBin'].Text = 'пусто' }
    $script:LblUpdated.Text = 'Обновлено: ' + (Get-Date -Format 'HH:mm:ss')
}

function Set-UiEnabled {
    param([bool]$Enabled)
    $script:BtnScan.Enabled = $Enabled
    $script:BtnClean.Enabled = $Enabled
    $script:BtnOpenTemp.Enabled = $Enabled
    foreach ($k in $script:OptChecks.Keys) {
        $cb = $script:OptChecks[$k]
        if ($k -in @('TempWindows', 'WuCache') -and -not $script:IsAdmin) { $cb.Enabled = $false } else { $cb.Enabled = $Enabled }
    }
}

$script:BtnScan.Add_Click({
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-UiEnabled $false
    $script:LblStatus.Text = 'Сканирование…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        Update-Ui
        Write-Log 'Анализ обновлён.' 'ok'
        $script:LblStatus.Text = 'Готово. Отметьте нужные пункты и нажмите «Очистить выбранное».'
    } catch {
        Write-Log ('Ошибка сканирования: ' + $_.Exception.Message) 'err'
        $script:LblStatus.Text = 'Ошибка сканирования.'
    }
    $script:Busy = $false
    Set-UiEnabled $true
})

$script:BtnOpenTemp.Add_Click({
    try { Start-Process 'explorer.exe' -ArgumentList $env:TEMP } catch {}
})

$script:BtnClean.Add_Click({
    if ($script:Busy) { return }
    $chosen = @()
    foreach ($k in @('TempUser', 'TempWindows', 'ShaderCache', 'WuCache', 'RecycleBin')) {
        $cb = $script:OptChecks[$k]
        if ($cb.Checked -and $cb.Enabled) { $chosen += $k }
    }
    if ($chosen.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Отметьте хотя бы один пункт для очистки.', 'MultiClean', 'OK', 'Information') | Out-Null
        return
    }
    $titles = @()
    $map = @{ TempUser = 'Temp пользователя'; TempWindows = 'Temp Windows'; ShaderCache = 'Кэш шейдеров'; WuCache = 'Кэш Windows Update'; RecycleBin = 'Корзина (БЕЗВОЗВРАТНО)' }
    foreach ($k in $chosen) { $titles += $map[$k] }
    $msg = "Будет очищено:`r`n• " + ($titles -join "`r`n• ")
    if ($chosen -contains 'RecycleBin') { $msg += "`r`n`r`nВнимание: содержимое корзины будет удалено безвозвратно!" }
    $msg += "`r`n`r`nПродолжить?"
    $ans = [System.Windows.Forms.MessageBox]::Show($msg, 'MultiClean — подтверждение', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }

    $script:Busy = $true
    Set-UiEnabled $false
    $totalFreed = [int64]0
    $totalOk = 0
    $totalFail = 0
    Write-Log ('━━ Начало очистки: ' + ($titles -join ', ')) 'head'
    try {
        if ($chosen -contains 'TempUser') {
            $script:LblStatus.Text = 'Очищаю Temp пользователя…'
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $r = Clear-OldInDir (Join-Path $env:LOCALAPPDATA 'Temp') (Get-Date).AddHours(-12)
                $totalFreed += $r.Bytes; $totalOk += $r.Ok; $totalFail += $r.Fail
                Write-Log ("Temp пользователя: удалено $($r.Ok), занято/пропущено $($r.Fail), освобождено $(Format-Bytes $r.Bytes).") 'ok'
            } catch { Write-Log ('Temp пользователя: ошибка — ' + $_.Exception.Message) 'err' }
        }
        if ($chosen -contains 'TempWindows') {
            $script:LblStatus.Text = 'Очищаю Temp Windows…'
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $r = Clear-OldInDir 'C:\Windows\Temp' (Get-Date).AddDays(-7)
                $totalFreed += $r.Bytes; $totalOk += $r.Ok; $totalFail += $r.Fail
                Write-Log ("Temp Windows: удалено $($r.Ok), занято/пропущено $($r.Fail), освобождено $(Format-Bytes $r.Bytes).") 'ok'
            } catch { Write-Log ('Temp Windows: ошибка — ' + $_.Exception.Message) 'err' }
        }
        if ($chosen -contains 'ShaderCache') {
            $script:LblStatus.Text = 'Очищаю кэш шейдеров…'
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $r = Clear-ShaderCache
                $totalFreed += $r.Bytes; $totalOk += $r.Ok; $totalFail += $r.Fail
                Write-Log ("Кэш шейдеров: удалено $($r.Ok) файлов, пропущено $($r.Fail), освобождено $(Format-Bytes $r.Bytes).") 'ok'
            } catch { Write-Log ('Кэш шейдеров: ошибка — ' + $_.Exception.Message) 'err' }
        }
        if ($chosen -contains 'WuCache') {
            $script:LblStatus.Text = 'Очищаю кэш Windows Update…'
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $r = Clear-WuCache
                $totalFreed += $r.Bytes; $totalOk += $r.Ok; $totalFail += $r.Fail
                Write-Log ("Кэш Windows Update: удалено $($r.Ok), пропущено $($r.Fail), освобождено $(Format-Bytes $r.Bytes).") 'ok'
            } catch { Write-Log ('Кэш Windows Update: ошибка — ' + $_.Exception.Message) 'err' }
        }
        if ($chosen -contains 'RecycleBin') {
            $script:LblStatus.Text = 'Очищаю корзину…'
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $before = Get-RecycleInfo
                if ($before.Count -eq 0) { Write-Log 'Корзина уже пуста.' 'info' }
                else {
                    Clear-RecycleBin -DriveLetter C -Force -Confirm:$false -ErrorAction Stop
                    $totalFreed += $before.Bytes; $totalOk += $before.Count
                    Write-Log ("Корзина: удалено $($before.Count) объектов, освобождено $(Format-Bytes $before.Bytes).") 'ok'
                }
            } catch { Write-Log ('Корзина: ошибка — ' + $_.Exception.Message) 'err' }
        }
    } catch { Write-Log ('Очистка прервана: ' + $_.Exception.Message) 'err' }

    try { Update-Ui } catch {}
    $summary = "Готово! Освобождено: $(Format-Bytes $totalFreed) (объектов: $totalOk, пропущено: $totalFail)"
    Write-Log ('━━ ' + $summary) 'head'
    $script:LblStatus.Text = $summary
    $script:Busy = $false
    Set-UiEnabled $true
    [System.Windows.Forms.MessageBox]::Show("Очистка завершена.`r`n`r`nОсвобождено: $(Format-Bytes $totalFreed)`r`nУдалено объектов: $totalOk`r`nПропущено (занято или нет прав): $totalFail", 'MultiClean', 'OK', 'Information') | Out-Null
})

$script:Form.Add_Shown({
    try { $script:Form.WindowState = 'Normal'; $script:Form.BringToFront(); $script:Form.Activate() } catch {}
    try { Update-Ui } catch { Write-Log ('Ошибка сканирования: ' + $_.Exception.Message) 'err' }
    if ($script:IsAdmin) {
        $script:Badge.Text = '● Администратор'
        $script:Badge.ForeColor = Get-HexColor '#86efac'
        $script:BtnAdmin.Visible = $false
        $script:Badge.Location = New-Object System.Drawing.Point(800, 30)
        $script:Badge.Size = New-Object System.Drawing.Size(240, 22)
        Write-Log 'Запущено с правами администратора — доступны все пункты очистки.' 'ok'
    } else {
        $script:Badge.Text = '● Обычные права'
        $script:Badge.ForeColor = Get-HexColor '#fbbf24'
        Write-Log 'Запущено от имени пользователя. Пункты с пометкой «нужен администратор» отключены — нажмите кнопку вверху, чтобы перезапустить MultiClean с правами.' 'warn'
        Write-Log 'Ничего не удаляется без вашего подтверждения.' 'info'
    }
    $script:LblStatus.Text = 'Готово. Отметьте нужные пункты и нажмите «Очистить выбранное».'
})

[void][System.Windows.Forms.Application]::Run($script:Form)
