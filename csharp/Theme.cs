using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Text;
using System.Windows.Forms;

namespace MultiClean
{
    public class ButtonTag
    {
        public string Style { get; set; }
        public string Page { get; set; }
    }

    public class MeterTag
    {
        public string ColorKey { get; set; }
    }

    public static class Theme
    {
        public static bool DarkTheme = true;
        private static Dictionary<string, string> _palette = BuildDark();

        public static string SettingsPath
        {
            get
            {
                return Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "MultiClean",
                    "settings.json");
            }
        }

        public static Dictionary<string, string> Palette
        {
            get { return _palette; }
        }

        private static Dictionary<string, string> BuildDark()
        {
            return new Dictionary<string, string>
            {
                { "Bg", "#0d1117" }, { "Sidebar", "#101722" }, { "Panel", "#161d29" }, { "Card", "#1b2433" }, { "CardAlt", "#151e2c" }, { "Row", "#111823" }, { "Border", "#2b374a" },
                { "Text", "#e6edf3" }, { "Muted", "#93a4b8" }, { "Accent", "#3b82f6" }, { "AccentHover", "#4b8ff7" }, { "AccentText", "#ffffff" },
                { "Green", "#22c55e" }, { "Yellow", "#eab308" }, { "Red", "#ef4444" }, { "Blue", "#60a5fa" },
                { "InputBg", "#0a0f17" }, { "LogText", "#c9d1d9" },
                { "LogOk", "#6ee7b7" }, { "LogWarn", "#fcd34d" }, { "LogErr", "#f87171" }, { "LogHead", "#7dd3fc" }, { "LogInfo", "#c9d1d9" },
                { "FocusColor", "#ffffff" }, { "DisabledBorderColor", "#5f7594" },
                { "DisabledCheckFill", "#31465d" }, { "DisabledCheckBorder", "#4d6684" }, { "DisabledCheckColor", "#c4d4e6" },
                { "ButtonBg", "#1f2a3c" }, { "ButtonHover", "#2b3a52" }, { "ButtonBorder", "#34445c" }, { "ButtonFg", "#e2e8f0" },
                { "PrimaryBg", "#2563eb" }, { "PrimaryHover", "#1d4ed8" }, { "PrimaryBorder", "#4f8ef7" }, { "PrimaryFg", "#ffffff" },
                { "DangerBg", "#3a1f24" }, { "DangerBorder", "#7f3440" }, { "DangerFg", "#fca5a5" },
                { "NavActiveBg", "#22314a" }, { "NavActiveFg", "#e6edf3" }, { "NavHoverBg", "#182333" }, { "NavFg", "#a9bdd6" }, { "NavBorder", "#2b374a" },
                { "CheckBg", "#0f1724" }, { "CheckBorder", "#5f7a9c" }, { "CheckHover", "#93c5fd" }, { "CheckDisabledBlock", "#141e2e" }, { "CheckDisabledBorder", "#4b607a" }, { "CheckDisabledText", "#a9bdd6" }, { "CheckedColor", "#3b82f6" }, { "CheckColor", "#ffffff" },
                { "DisabledFill", "#182235" }, { "DisabledText", "#b0c0d6" },
                { "GaugeTrack", "#2b374a" }
            };
        }

        private static Dictionary<string, string> BuildLight()
        {
            return new Dictionary<string, string>
            {
                { "Bg", "#f1f5fb" }, { "Sidebar", "#ffffff" }, { "Panel", "#ffffff" }, { "Card", "#ffffff" }, { "CardAlt", "#f6f9fe" }, { "Row", "#f7faff" }, { "Border", "#d6e0ed" },
                { "Text", "#142033" }, { "Muted", "#5c6b82" }, { "Accent", "#2563eb" }, { "AccentHover", "#1d4ed8" }, { "AccentText", "#ffffff" },
                { "Green", "#15803d" }, { "Yellow", "#b45309" }, { "Red", "#dc2626" }, { "Blue", "#2563eb" },
                { "InputBg", "#ffffff" }, { "LogText", "#1f2937" },
                { "LogOk", "#047857" }, { "LogWarn", "#b45309" }, { "LogErr", "#b91c1c" }, { "LogHead", "#1d4ed8" }, { "LogInfo", "#1f2937" },
                { "FocusColor", "#142033" }, { "DisabledBorderColor", "#b3c1d4" },
                { "DisabledCheckFill", "#b8c6da" }, { "DisabledCheckBorder", "#8a9db8" }, { "DisabledCheckColor", "#42526b" },
                { "ButtonBg", "#e8eef7" }, { "ButtonHover", "#dbe6f5" }, { "ButtonBorder", "#c3d2e6" }, { "ButtonFg", "#142033" },
                { "PrimaryBg", "#2563eb" }, { "PrimaryHover", "#1d4ed8" }, { "PrimaryBorder", "#1d4ed8" }, { "PrimaryFg", "#ffffff" },
                { "DangerBg", "#fdecec" }, { "DangerBorder", "#f0a6a6" }, { "DangerFg", "#b91c1c" },
                { "NavActiveBg", "#e1edff" }, { "NavActiveFg", "#1d4ed8" }, { "NavHoverBg", "#eef4fd" }, { "NavFg", "#42526b" }, { "NavBorder", "#d6e0ed" },
                { "CheckBg", "#ffffff" }, { "CheckBorder", "#7490b4" }, { "CheckHover", "#2563eb" }, { "CheckDisabledBlock", "#eef2f8" }, { "CheckDisabledBorder", "#b4c2d6" }, { "CheckDisabledText", "#52647e" }, { "CheckedColor", "#2563eb" }, { "CheckColor", "#ffffff" },
                { "DisabledFill", "#dfe6f1" }, { "DisabledText", "#60718a" },
                { "GaugeTrack", "#dbe4f0" }
            };
        }

        public static void LoadSettings()
        {
            DarkTheme = true;
            try
            {
                if (File.Exists(SettingsPath))
                {
                    string raw = File.ReadAllText(SettingsPath, Encoding.UTF8);
                    if (raw.IndexOf("\"theme\"", StringComparison.OrdinalIgnoreCase) >= 0 &&
                        raw.IndexOf("light", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        DarkTheme = false;
                    }
                }
            }
            catch { }
            _palette = DarkTheme ? BuildDark() : BuildLight();
        }

        public static void SaveSettings()
        {
            try
            {
                string path = SettingsPath;
                string dir = Path.GetDirectoryName(path);
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                string theme = DarkTheme ? "dark" : "light";
                File.WriteAllText(path, "{\"theme\": \"" + theme + "\"}", new UTF8Encoding(false));
            }
            catch { }
        }

        public static void SetTheme(bool dark)
        {
            DarkTheme = dark;
            _palette = dark ? BuildDark() : BuildLight();
        }

        public static Color Hex(string hex)
        {
            return ColorTranslator.FromHtml(hex);
        }

        public static Color Color(string role)
        {
            string value;
            if (_palette.TryGetValue(role, out value)) return Hex(value);
            return Hex(_palette["Text"]);
        }

        public static Color Shifted(string hex, int delta)
        {
            Color c = Hex(hex);
            int r = Math.Min(255, Math.Max(0, c.R + delta));
            int g = Math.Min(255, Math.Max(0, c.G + delta));
            int b = Math.Min(255, Math.Max(0, c.B + delta));
            return System.Drawing.Color.FromArgb(255, r, g, b);
        }

        public static void ApplyButtonTheme(RoundButton btn, string style)
        {
            if (btn == null) return;
            Dictionary<string, string> p = _palette;
            btn.BorderThickness = 1;
            btn.DisabledBorderColor = Hex(p["DisabledBorderColor"]);
            btn.FocusColor = Hex(p["FocusColor"]);
            switch (style)
            {
                case "Primary":
                    btn.BackColor = Hex(p["PrimaryBg"]);
                    btn.ForeColor = Hex(p["PrimaryFg"]);
                    btn.HoverColor = Hex(p["PrimaryHover"]);
                    btn.PressColor = Shifted(p["PrimaryBg"], -25);
                    btn.BorderColor = Hex(p["PrimaryBorder"]);
                    btn.DisabledFill = Hex(p["DisabledFill"]);
                    btn.DisabledText = Hex(p["DisabledText"]);
                    btn.FocusColor = Hex(p["PrimaryFg"]);
                    break;
                case "Danger":
                    btn.BackColor = Hex(p["DangerBg"]);
                    btn.ForeColor = Hex(p["DangerFg"]);
                    btn.HoverColor = Shifted(p["DangerBg"], 24);
                    btn.PressColor = Shifted(p["DangerBg"], -12);
                    btn.BorderColor = Hex(p["DangerBorder"]);
                    btn.DisabledFill = Hex(p["DisabledFill"]);
                    btn.DisabledText = Hex(p["DisabledText"]);
                    break;
                case "Nav":
                    if (btn.Active)
                    {
                        btn.BackColor = Hex(p["NavActiveBg"]);
                        btn.ForeColor = Hex(p["NavActiveFg"]);
                        btn.HoverColor = Hex(p["NavActiveBg"]);
                        btn.PressColor = Hex(p["NavActiveBg"]);
                    }
                    else
                    {
                        btn.BackColor = Hex(p["Sidebar"]);
                        btn.ForeColor = Hex(p["NavFg"]);
                        btn.HoverColor = Hex(p["NavHoverBg"]);
                        btn.PressColor = Hex(p["NavHoverBg"]);
                    }
                    btn.BorderThickness = 0;
                    btn.DisabledFill = Hex(p["Sidebar"]);
                    btn.DisabledText = Hex(p["DisabledText"]);
                    break;
                default:
                    btn.BackColor = Hex(p["ButtonBg"]);
                    btn.ForeColor = Hex(p["ButtonFg"]);
                    btn.HoverColor = Hex(p["ButtonHover"]);
                    btn.PressColor = Shifted(p["ButtonBg"], -14);
                    btn.BorderColor = Hex(p["ButtonBorder"]);
                    btn.DisabledFill = Hex(p["DisabledFill"]);
                    btn.DisabledText = Hex(p["DisabledText"]);
                    break;
            }
            btn.Invalidate();
        }

        public static void ApplyToControl(Control ctrl)
        {
            if (ctrl == null) return;
            Dictionary<string, string> p = _palette;
            try
            {
                string tag = ctrl.Tag as string;
                if (tag != null)
                {
                    if (tag.StartsWith("Panel:", StringComparison.Ordinal))
                    {
                        ctrl.BackColor = Color(tag.Substring(6));
                    }
                    else if (tag.StartsWith("Label:", StringComparison.Ordinal))
                    {
                        ctrl.ForeColor = Color(tag.Substring(6));
                        ctrl.BackColor = System.Drawing.Color.Transparent;
                    }
                    else if (tag == "Check")
                    {
                        ThemedCheckBox cb = ctrl as ThemedCheckBox;
                        if (cb != null)
                        {
                            cb.BackColor = Hex(p["Row"]);
                            cb.ForeColor = Hex(p["Text"]);
                            cb.TextColor = Hex(p["Text"]);
                            cb.DisabledTextColor = Hex(p["CheckDisabledText"]);
                            cb.BoxColor = Hex(p["CheckBg"]);
                            cb.BoxBorderColor = Hex(p["CheckBorder"]);
                            cb.HoverBoxBorderColor = Hex(p["CheckHover"]);
                            cb.DisabledBoxColor = Hex(p["CheckDisabledBlock"]);
                            cb.DisabledBoxBorderColor = Hex(p["CheckDisabledBorder"]);
                            cb.CheckedColor = Hex(p["CheckedColor"]);
                            cb.CheckColor = Hex(p["CheckColor"]);
                            cb.FocusColor = Hex(p["Accent"]);
                            cb.DisabledCheckFill = Hex(p["DisabledCheckFill"]);
                            cb.DisabledCheckBorder = Hex(p["DisabledCheckBorder"]);
                            cb.DisabledCheckColor = Hex(p["DisabledCheckColor"]);
                            cb.Invalidate();
                        }
                    }
                    else if (tag == "Log")
                    {
                        ctrl.BackColor = Hex(p["InputBg"]);
                        ctrl.ForeColor = Hex(p["LogText"]);
                    }
                    else if (tag == "CardText")
                    {
                        ctrl.BackColor = Hex(p["Card"]);
                        ctrl.ForeColor = Hex(p["Text"]);
                    }
                    else if (tag == "Gauge")
                    {
                        ScoreGauge gauge = ctrl as ScoreGauge;
                        if (gauge != null)
                        {
                            gauge.TrackColor = Hex(p["GaugeTrack"]);
                            gauge.TextColor = Hex(p["Text"]);
                            gauge.MutedColor = Hex(p["Muted"]);
                            gauge.GreenColor = Hex(p["Green"]);
                            gauge.YellowColor = Hex(p["Yellow"]);
                            gauge.RedColor = Hex(p["Red"]);
                            gauge.AccentColor = Hex(p["Accent"]);
                            if (DarkTheme)
                            {
                                gauge.AccentCaptionColor = Hex(p["Blue"]);
                                gauge.RedCaptionColor = Shifted(p["Red"], 32);
                            }
                            else
                            {
                                gauge.AccentCaptionColor = Hex(p["Accent"]);
                                gauge.RedCaptionColor = Hex(p["Red"]);
                            }
                            gauge.BackColor = Hex(p["Card"]);
                            gauge.Invalidate();
                        }
                    }
                    else if (tag == "Chart")
                    {
                        SparkChart chart = ctrl as SparkChart;
                        if (chart != null)
                        {
                            chart.BackColor = Hex(p["Card"]);
                            chart.BgColor = Hex(p["Card"]);
                            chart.GridColor = Hex(p["Border"]);
                            chart.TextColor = Hex(p["Text"]);
                            chart.MutedColor = Hex(p["Muted"]);
                            chart.CpuColor = Hex(p["Blue"]);
                            chart.RamColor = Hex(p["Green"]);
                            chart.Invalidate();
                        }
                    }
                }
                else
                {
                    ButtonTag bt = ctrl.Tag as ButtonTag;
                    if (bt != null && ctrl is RoundButton)
                    {
                        ApplyButtonTheme((RoundButton)ctrl, bt.Style);
                    }
                    MeterTag mt = ctrl.Tag as MeterTag;
                    if (mt != null && ctrl is MeterBar)
                    {
                        MeterBar bar = (MeterBar)ctrl;
                        bar.BackColor = Hex(p["Card"]);
                        bar.BarColor = Color(mt.ColorKey);
                        bar.TrackColor = Hex(p["Border"]);
                        bar.Invalidate();
                    }
                }
            }
            catch { }
            foreach (Control child in ctrl.Controls) ApplyToControl(child);
        }
    }
}
