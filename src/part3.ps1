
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
