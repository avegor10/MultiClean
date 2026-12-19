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
