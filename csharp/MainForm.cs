using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

namespace MultiClean
{
    public partial class MainForm : Form
    {
        private class LogEntry
        {
            public string Text;
            public string Kind;
        }

        private class PageInfo
        {
            public string Title;
            public string Subtitle;
        }

        private class StatDef
        {
            public string Key;
            public string Title;
            public string ColorKey;
            public bool Meter;
        }

        private bool _busy = false;
        private readonly Dictionary<string, Panel> _pages = new Dictionary<string, Panel>();
        private readonly Dictionary<string, RoundButton> _navButtons = new Dictionary<string, RoundButton>();
        private readonly Dictionary<string, ThemedCheckBox> _optChecks = new Dictionary<string, ThemedCheckBox>();
        private readonly Dictionary<string, Label> _optSizes = new Dictionary<string, Label>();
        private readonly Dictionary<string, long> _lastSizes = new Dictionary<string, long>();
        private string _activePage = "overview";
        private readonly Dictionary<string, Label> _statValues = new Dictionary<string, Label>();
        private readonly Dictionary<string, Label> _statSubs = new Dictionary<string, Label>();
        private readonly Dictionary<string, MeterBar> _statBars = new Dictionary<string, MeterBar>();
        private HealthData _lastHealth = null;
        private DateTime? _lastHealthAt = null;
        private readonly List<LogEntry> _logEntries = new List<LogEntry>();
        private System.Windows.Forms.Timer _overviewTimer = null;

        private static readonly Dictionary<string, PageInfo> PageDefs = new Dictionary<string, PageInfo>
        {
            { "overview", new PageInfo { Title = "Обзор системы", Subtitle = "Оценка здоровья, железо, сеть и рекомендации" } },
            { "cleanup", new PageInfo { Title = "Очистка", Subtitle = "Безопасное удаление временных файлов и кэшей" } },
            { "optimize", new PageInfo { Title = "Оптимизация", Subtitle = "Игровой режим, план питания и освобождение памяти" } },
            { "disk", new PageInfo { Title = "Диск", Subtitle = "Анализ папок и крупнейших файлов: где занимает место" } },
            { "history", new PageInfo { Title = "История", Subtitle = "Результаты очисток, игрового режима и освобождения памяти" } }
        };

        private Font _fontTitle;
        private Font _fontPage;
        private Font _fontSection;
        private Font _fontCardValue;
        private Font _fontSummary;
        private Font _fontBase;
        private Font _fontSmall;
        private Font _fontTiny;
        private Font _fontNav;
        private Font _fontLog;

        private Panel _sidebar;
        private RoundButton _btnTheme;
        private Label _lblVersion;
        private Label _lblPageTitle;
        private Label _lblPageSub;
        private Label _badge;
        private RoundButton _btnAdmin;
        private Panel _pageHost;

        private ScoreGauge _gauge;
        private SparkChart _chart;
        private RichTextBox _detailsBox;
        private RichTextBox _recsBox;
        private RoundButton _btnRefreshOverview;
        private Label _lblOverviewUpdated;

        private Label _lblCleanSummary;
        private Panel _cleanListPanel;
        private RoundButton _btnScan;
        private RoundButton _btnClean;
        private RoundButton _btnOpenTemp;
        private Label _lblCleanUpdated;
        private Label _lblCleanStatus;
        private RichTextBox _txtLog;

        private Label _powerPlanLabel;
        private RoundButton _btnGameOn;
        private RoundButton _btnGameOff;
        private Label _lblGameStatus;
        private Label _ramInfoLabel;
        private RoundButton _btnRamTrim;
        private Label _lblRamStatus;
        private RichTextBox _infoBox;

        private Label _historySummary;
        private RoundButton _btnClearHistory;
        private RichTextBox _historyBox;

        private ComboBox _diskCombo;
        private RoundButton _btnDiskScan;
        private RoundButton _btnDiskCancel;
        private RoundButton _btnDiskUp;
        private RoundButton _btnDiskOpen;
        private Label _lblDiskPath;
        private Label _lblDiskStatus;
        private ProgressBar _diskProgress;
        private ListBox _diskFoldersList;
        private ListBox _diskFilesList;
        private string _diskCurrentPath = "";
        private CancellationTokenSource _diskScanCts = null;
        private bool _diskScanning = false;

        public MainForm()
        {
            Theme.LoadSettings();
            InitializeUi();
            ApplyTheme();
            UpdateBadge();
            FormClosing += MainForm_FormClosing;
            Shown += MainForm_Shown;
        }

        private void InitializeUi()
        {
            _fontTitle = new Font("Segoe UI Semibold", 16, FontStyle.Bold);
            _fontPage = new Font("Segoe UI Semibold", 15, FontStyle.Bold);
            _fontSection = new Font("Segoe UI Semibold", 10, FontStyle.Bold);
            _fontCardValue = new Font("Segoe UI Semibold", 13, FontStyle.Bold);
            _fontSummary = new Font("Segoe UI Semibold", 10.5f, FontStyle.Bold);
            _fontBase = new Font("Segoe UI", 9.5f);
            _fontSmall = new Font("Segoe UI", 8.5f);
            _fontTiny = new Font("Segoe UI", 8);
            _fontNav = new Font("Segoe UI Semibold", 10);
            _fontLog = new Font("Consolas", 9);

            AutoScaleDimensions = new SizeF(96, 96);
            AutoScaleMode = AutoScaleMode.Dpi;
            Text = AppInfo.WindowTitle;
            ClientSize = new Size(1200, 740);
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            BackColor = Theme.Color("Bg");
            ForeColor = Theme.Color("Text");
            Font = _fontBase;
            KeyPreview = true;
            try
            {
                using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("MultiClean.app.ico"))
                {
                    if (s != null) Icon = new Icon(s);
                }
            }
            catch { }
            if (Icon == null)
            {
                try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            }

            _sidebar = new Panel();
            _sidebar.Location = new Point(0, 0);
            _sidebar.Size = new Size(206, 740);
            _sidebar.BackColor = Theme.Color("Sidebar");
            _sidebar.Tag = "Panel:Sidebar";
            Controls.Add(_sidebar);

            NewLabel("MultiClean", 18, 19, 178, 34, _fontTitle, "Text", ContentAlignment.TopLeft, _sidebar);
            NewLabel("Здоровье и очистка Windows", 20, 53, 176, 18, _fontSmall, "Muted", ContentAlignment.TopLeft, _sidebar);
            NewLabel("РАЗДЕЛЫ", 22, 92, 160, 16, _fontTiny, "Muted", ContentAlignment.TopLeft, _sidebar);

            Dictionary<string, string> navDefs = new Dictionary<string, string>
            {
                { "overview", "Обзор системы" },
                { "cleanup", "Очистка" },
                { "optimize", "Оптимизация" },
                { "disk", "Диск" },
                { "history", "История" }
            };
            int navY = 116;
            foreach (KeyValuePair<string, string> nd in navDefs)
            {
                RoundButton nb = NewButton(nd.Value, 14, navY, 178, 42, "Nav", 10, 10f, ContentAlignment.MiddleLeft, _sidebar);
                nb.Tag = new ButtonTag { Style = "Nav", Page = nd.Key };
                _navButtons[nd.Key] = nb;
                string pageKey = nd.Key;
                nb.Click += delegate { if (!_busy) SetPage(pageKey); };
                navY += 48;
            }

            _btnTheme = NewButton("Светлая тема", 14, 648, 178, 40, "Secondary", 12, 9f, ContentAlignment.MiddleCenter, _sidebar);
            _btnTheme.Click += BtnTheme_Click;
            _lblVersion = NewLabel("MultiClean v" + AppInfo.Version, 18, 702, 170, 18, _fontTiny, "Muted", ContentAlignment.TopLeft, _sidebar);

            _lblPageTitle = NewLabel("Обзор системы", 224, 15, 470, 32, _fontPage, "Text");
            _lblPageSub = NewLabel("Оценка здоровья, железо, сеть и рекомендации", 225, 48, 500, 18, _fontSmall, "Muted");
            _badge = NewLabel("● Обычные права", 694, 27, 216, 22, _fontSmall, "Muted", ContentAlignment.MiddleRight);
            _btnAdmin = NewButton("Запустить от администратора", 934, 19, 248, 36, "Secondary", 17, 9f);
            _btnAdmin.Click += BtnAdmin_Click;

            _pageHost = new Panel();
            _pageHost.Location = new Point(224, 80);
            _pageHost.Size = new Size(958, 646);
            _pageHost.BackColor = Theme.Color("Bg");
            _pageHost.Tag = "Panel:Bg";
            Controls.Add(_pageHost);

            BuildOverviewPage();
            BuildCleanupPage();
            BuildOptimizePage();
            BuildDiskPage();
            BuildHistoryPage();
        }

        private Label NewLabel(string text, int x, int y, int w, int h, Font font, string role, ContentAlignment align = ContentAlignment.TopLeft, Control parent = null)
        {
            Label l = new Label();
            l.Text = text;
            l.Location = new Point(x, y);
            l.Size = new Size(w, h);
            l.Font = font;
            l.ForeColor = Theme.Color(role);
            l.BackColor = Color.Transparent;
            l.Tag = "Label:" + role;
            l.TextAlign = align;
            l.AutoEllipsis = false;
            l.UseMnemonic = false;
            if (parent == null) Controls.Add(l);
            else parent.Controls.Add(l);
            return l;
        }

        private RoundButton NewButton(string text, int x, int y, int w, int h, string style = "Secondary", int radius = 12, float fontSize = 9.5f, ContentAlignment align = ContentAlignment.MiddleCenter, Control parent = null)
        {
            RoundButton b = new RoundButton();
            b.Text = text;
            b.Location = new Point(x, y);
            b.Size = new Size(w, h);
            b.Font = new Font("Segoe UI Semibold", fontSize);
            b.CornerRadius = radius;
            b.CaptionAlign = align;
            b.Tag = new ButtonTag { Style = style };
            Theme.ApplyButtonTheme(b, style);
            if (parent == null) Controls.Add(b);
            else parent.Controls.Add(b);
            return b;
        }

        private Panel NewCardPanel(int x, int y, int w, int h, string role = "Card", int radius = 14, Control parent = null)
        {
            Panel p = new Panel();
            p.Location = new Point(x, y);
            p.Size = new Size(w, h);
            p.BackColor = Theme.Color(role);
            p.Tag = "Panel:" + role;
            if (radius > 0)
            {
                p.Region = MultiCleanDrawing.RoundedRegion(w, h, radius);
                p.Resize += delegate
                {
                    try
                    {
                        if (p.Width > 0 && p.Height > 0)
                            p.Region = MultiCleanDrawing.RoundedRegion(p.Width, p.Height, radius);
                    }
                    catch { }
                };
            }
            if (parent == null) Controls.Add(p);
            else parent.Controls.Add(p);
            return p;
        }

        private MeterBar NewMeterBar(int x, int y, int w, int h, string colorKey, Control parent = null)
        {
            MeterBar m = new MeterBar();
            m.Location = new Point(x, y);
            m.Size = new Size(w, h);
            m.BarColor = Theme.Color(colorKey);
            m.TrackColor = Theme.Hex(Theme.Palette["Border"]);
            m.BackColor = Theme.Color("Card");
            m.Tag = new MeterTag { ColorKey = colorKey };
            if (parent == null) Controls.Add(m);
            else parent.Controls.Add(m);
            return m;
        }

        private RichTextBox NewTextBox(int x, int y, int w, int h, string tag, Font font, string text, BorderStyle borderStyle = BorderStyle.None, RichTextBoxScrollBars scrollBars = RichTextBoxScrollBars.Vertical)
        {
            RichTextBox box = new RichTextBox();
            box.Location = new Point(x, y);
            box.Size = new Size(w, h);
            box.BorderStyle = borderStyle;
            box.ReadOnly = true;
            box.BackColor = Theme.Color(tag == "Log" ? "InputBg" : "Card");
            box.ForeColor = Theme.Color(tag == "Log" ? "LogText" : "Text");
            box.Tag = tag;
            box.Font = font;
            box.DetectUrls = false;
            box.WordWrap = true;
            box.ScrollBars = scrollBars;
            box.TabStop = false;
            if (text != null) box.Text = text;
            return box;
        }

        private Panel NewPagePanel(string key)
        {
            Panel p = new Panel();
            p.Location = new Point(0, 0);
            p.Size = new Size(958, 646);
            p.BackColor = Theme.Color("Bg");
            p.Tag = "Panel:Bg";
            p.Visible = false;
            _pageHost.Controls.Add(p);
            _pages[key] = p;
            return p;
        }

        private void BuildOverviewPage()
        {
            Panel overview = NewPagePanel("overview");
            StatDef[] statDefs = new StatDef[]
            {
                new StatDef { Key = "Disk", Title = "ДИСК C:", ColorKey = "Blue", Meter = true },
                new StatDef { Key = "Ram", Title = "ПАМЯТЬ", ColorKey = "Green", Meter = true },
                new StatDef { Key = "Cpu", Title = "ПРОЦЕССОР", ColorKey = "Yellow", Meter = true },
                new StatDef { Key = "Uptime", Title = "АПТАЙМ", ColorKey = "Muted", Meter = false }
            };
            for (int i = 0; i < statDefs.Length; i++)
            {
                StatDef sd = statDefs[i];
                int sx = i * 238;
                Panel sc = NewCardPanel(sx, 0, 226, 88, "Card", 14, overview);
                NewLabel(sd.Title, 14, 10, 190, 16, _fontSmall, "Muted", ContentAlignment.TopLeft, sc);
                Label sv = NewLabel("—", 14, 25, 200, 28, _fontCardValue, "Text", ContentAlignment.TopLeft, sc);
                Label ss = NewLabel("", 14, 53, 206, 16, _fontTiny, "Muted", ContentAlignment.TopLeft, sc);
                _statValues[sd.Key] = sv;
                _statSubs[sd.Key] = ss;
                if (sd.Meter)
                {
                    _statBars[sd.Key] = NewMeterBar(14, 73, 198, 8, sd.ColorKey, sc);
                }
            }

            Panel cardScore = NewCardPanel(0, 100, 226, 188, "Card", 14, overview);
            NewLabel("Оценка состояния", 14, 12, 200, 20, _fontSection, "Text", ContentAlignment.TopLeft, cardScore);
            _gauge = new ScoreGauge();
            _gauge.Location = new Point(12, 36);
            _gauge.Size = new Size(202, 144);
            _gauge.Tag = "Gauge";
            _gauge.BackColor = Theme.Color("Card");
            cardScore.Controls.Add(_gauge);

            Panel cardChart = NewCardPanel(238, 100, 720, 188, "Card", 14, overview);
            NewLabel("Динамика CPU и памяти", 16, 12, 300, 20, _fontSection, "Text", ContentAlignment.TopLeft, cardChart);
            _chart = new SparkChart();
            _chart.Location = new Point(12, 36);
            _chart.Size = new Size(696, 142);
            _chart.Tag = "Chart";
            _chart.BackColor = Theme.Color("Card");
            cardChart.Controls.Add(_chart);

            Panel cardDetails = NewCardPanel(0, 300, 462, 342, "Card", 14, overview);
            NewLabel("Состояние системы", 16, 12, 300, 20, _fontSection, "Text", ContentAlignment.TopLeft, cardDetails);
            _detailsBox = NewTextBox(16, 42, 430, 286, "CardText", _fontBase, "Анализ системы выполняется…");
            cardDetails.Controls.Add(_detailsBox);

            Panel cardRecs = NewCardPanel(474, 300, 484, 342, "Card", 14, overview);
            NewLabel("Рекомендации", 16, 12, 300, 20, _fontSection, "Text", ContentAlignment.TopLeft, cardRecs);
            _recsBox = NewTextBox(16, 42, 452, 234, "CardText", _fontBase, "Анализ системы выполняется…");
            cardRecs.Controls.Add(_recsBox);
            _btnRefreshOverview = NewButton("Обновить анализ", 16, 288, 166, 36, "Primary", 10, 9f, ContentAlignment.MiddleCenter, cardRecs);
            _btnRefreshOverview.Click += BtnRefreshOverview_Click;
            _lblOverviewUpdated = NewLabel("", 188, 296, 280, 20, _fontSmall, "Muted", ContentAlignment.MiddleRight, cardRecs);
        }

        private void BuildCleanupPage()
        {
            Panel cleanup = NewPagePanel("cleanup");
            _lblCleanSummary = NewLabel("Отметьте категории для очистки. Ничего не удаляется без подтверждения.", 0, 0, 958, 20, _fontSmall, "Muted", ContentAlignment.TopLeft, cleanup);

            _cleanListPanel = new Panel();
            _cleanListPanel.Location = new Point(0, 28);
            _cleanListPanel.Size = new Size(958, 360);
            _cleanListPanel.BackColor = Theme.Color("Bg");
            _cleanListPanel.Tag = "Panel:Bg";
            _cleanListPanel.AutoScroll = true;
            cleanup.Controls.Add(_cleanListPanel);

            int rowY = 0;
            foreach (CleanupCategory def in CleanupEngine.Categories)
            {
                Panel row = NewCardPanel(0, rowY, 930, 40, "Row", 10, _cleanListPanel);
                ThemedCheckBox cb = new ThemedCheckBox();
                cb.Text = def.Title + "   ·   " + def.Hint;
                cb.Location = new Point(14, 8);
                cb.Size = new Size(676, 24);
                cb.Font = _fontBase;
                cb.Tag = "Check";
                cb.Checked = def.Default;
                if (def.Admin && !CleanupEngine.IsAdmin) cb.Enabled = false;
                row.Controls.Add(cb);
                string sizeRole = def.Danger ? "Red" : "Blue";
                Label sz = NewLabel("…", 698, 10, 216, 20, _fontSection, sizeRole, ContentAlignment.MiddleRight, row);
                _optChecks[def.Key] = cb;
                _optSizes[def.Key] = sz;
                cb.CheckedChanged += delegate { try { UpdateCleanSummary(); } catch { } };
                rowY += 44;
            }

            _btnScan = NewButton("Сканировать", 0, 400, 146, 40, "Secondary", 12, 9.5f, ContentAlignment.MiddleCenter, cleanup);
            _btnClean = NewButton("Очистить выбранное", 158, 400, 208, 40, "Primary", 12, 9.5f, ContentAlignment.MiddleCenter, cleanup);
            _btnOpenTemp = NewButton("Открыть Temp", 378, 400, 146, 40, "Secondary", 12, 9.5f, ContentAlignment.MiddleCenter, cleanup);
            _lblCleanUpdated = NewLabel("", 678, 410, 280, 20, _fontSmall, "Muted", ContentAlignment.MiddleRight, cleanup);
            _lblCleanStatus = NewLabel("Готово к сканированию.", 0, 448, 958, 20, _fontSmall, "Muted", ContentAlignment.TopLeft, cleanup);
            NewLabel("Журнал", 0, 474, 200, 20, _fontSection, "Text", ContentAlignment.TopLeft, cleanup);

            _txtLog = NewTextBox(0, 498, 958, 144, "Log", _fontLog, "", BorderStyle.FixedSingle);
            cleanup.Controls.Add(_txtLog);

            _btnScan.Click += BtnScan_Click;
            _btnClean.Click += BtnClean_Click;
            _btnOpenTemp.Click += BtnOpenTemp_Click;
        }

        private void BuildOptimizePage()
        {
            Panel optimize = NewPagePanel("optimize");

            Panel cardGame = NewCardPanel(0, 0, 958, 168, "Card", 14, optimize);
            NewLabel("Игровой режим", 18, 14, 400, 22, _fontSection, "Text", ContentAlignment.TopLeft, cardGame);
            NewLabel("Временно переключает план питания на высокую производительность и освобождает оперативную память. Возврат — кнопкой «Обычный режим» (перезагрузка план питания не сбрасывает).", 18, 40, 920, 34, _fontSmall, "Muted", ContentAlignment.TopLeft, cardGame);
            _powerPlanLabel = NewLabel("Текущий план питания: …", 18, 82, 760, 20, _fontBase, "Text", ContentAlignment.TopLeft, cardGame);
            _btnGameOn = NewButton("Включить игровой режим", 18, 112, 224, 40, "Primary", 12, 9.5f, ContentAlignment.MiddleCenter, cardGame);
            _btnGameOff = NewButton("Обычный режим", 254, 112, 174, 40, "Secondary", 12, 9.5f, ContentAlignment.MiddleCenter, cardGame);
            _lblGameStatus = NewLabel("", 446, 122, 494, 20, _fontSmall, "Muted", ContentAlignment.TopLeft, cardGame);

            Panel cardRam = NewCardPanel(0, 180, 958, 152, "Card", 14, optimize);
            NewLabel("Освобождение оперативной памяти", 18, 12, 400, 22, _fontSection, "Text", ContentAlignment.TopLeft, cardRam);
            NewLabel("Мягко выгружает рабочие наборы фоновых процессов из RAM (EmptyWorkingSet). Не закрывает программы и не удаляет данные.", 18, 38, 920, 30, _fontSmall, "Muted", ContentAlignment.TopLeft, cardRam);
            _ramInfoLabel = NewLabel("Используется …", 18, 70, 600, 20, _fontBase, "Text", ContentAlignment.TopLeft, cardRam);
            _btnRamTrim = NewButton("Освободить RAM", 18, 96, 200, 38, "Secondary", 12, 9.5f, ContentAlignment.MiddleCenter, cardRam);
            _lblRamStatus = NewLabel("", 232, 106, 708, 20, _fontSmall, "Muted", ContentAlignment.TopLeft, cardRam);

            Panel cardInfo = NewCardPanel(0, 344, 958, 298, "Card", 14, optimize);
            NewLabel("Полезно знать", 18, 14, 400, 22, _fontSection, "Text", ContentAlignment.TopLeft, cardInfo);
            _infoBox = NewTextBox(18, 44, 922, 236, "CardText", _fontBase,
                "• Анализ на вкладке «Обзор» выполняется только для чтения и не меняет систему.\r\n" +
                "• Перед очисткой MultiClean спрашивает подтверждение и ведёт журнал действий.\r\n" +
                "• Документы и личные файлы вне системных кэшей не затрагиваются.\r\n" +
                "• Пункты с пометкой «нужны права администратора» доступны после перезапуска с правами.\r\n" +
                "• Игровой режим меняет план питания и выгружает рабочие наборы памяти; кнопка «Обычный режим» вернёт сбалансированный план.\r\n" +
                "• История очисток хранится локально: %LOCALAPPDATA%\\MultiClean\\history.jsonl");
            cardInfo.Controls.Add(_infoBox);

            _btnGameOn.Click += BtnGameOn_Click;
            _btnGameOff.Click += BtnGameOff_Click;
            _btnRamTrim.Click += BtnRamTrim_Click;
        }

        private void BuildDiskPage()
        {
            Panel disk = NewPagePanel("disk");

            Panel cardTop = NewCardPanel(0, 0, 958, 146, "Card", 14, disk);
            NewLabel("Анализ диска", 18, 10, 400, 22, _fontSection, "Text", ContentAlignment.TopLeft, cardTop);
            NewLabel("Показывает, какие папки и файлы занимают больше всего места. Только просмотр — файлы здесь не удаляются. Частые тяжеловесы: Temp, кэши браузеров, Windows.old, Downloads, Videos.", 18, 34, 922, 30, _fontSmall, "Muted", ContentAlignment.TopLeft, cardTop);

            _diskCombo = new ComboBox();
            _diskCombo.DropDownStyle = ComboBoxStyle.DropDownList;
            _diskCombo.Location = new Point(18, 74);
            _diskCombo.Size = new Size(200, 28);
            _diskCombo.Font = _fontBase;
            try
            {
                foreach (DriveInfo di in DriveInfo.GetDrives())
                {
                    try
                    {
                        if (!di.IsReady) continue;
                        string root = di.Name;
                        string display = di.Name.TrimEnd('\\') + "  •  " + SystemHealth.FormatBytes(di.AvailableFreeSpace) + " своб.";
                        _diskCombo.Items.Add(new DriveItem { Path = root, Display = display });
                    }
                    catch { }
                }
            }
            catch { }
            if (_diskCombo.Items.Count == 0) _diskCombo.Items.Add(new DriveItem { Path = "C:\\", Display = "C:\\" });
            string sysDrive = SystemHealth.GetSystemDriveRoot();
            for (int i = 0; i < _diskCombo.Items.Count; i++)
            {
                DriveItem d = _diskCombo.Items[i] as DriveItem;
                if (d != null && d.Path.StartsWith(sysDrive, StringComparison.OrdinalIgnoreCase)) { _diskCombo.SelectedIndex = i; break; }
            }
            if (_diskCombo.SelectedIndex < 0) _diskCombo.SelectedIndex = 0;
            cardTop.Controls.Add(_diskCombo);

            _btnDiskScan = NewButton("Сканировать", 228, 72, 128, 34, "Primary", 10, 9f, ContentAlignment.MiddleCenter, cardTop);
            _btnDiskCancel = NewButton("Отмена", 364, 72, 104, 34, "Secondary", 10, 9f, ContentAlignment.MiddleCenter, cardTop);
            _btnDiskUp = NewButton("Вверх", 476, 72, 96, 34, "Secondary", 10, 9f, ContentAlignment.MiddleCenter, cardTop);
            _btnDiskOpen = NewButton("Открыть в Проводнике", 580, 72, 190, 34, "Secondary", 10, 9f, ContentAlignment.MiddleCenter, cardTop);
            _btnDiskCancel.Enabled = false;
            _btnDiskUp.Enabled = false;
            _btnDiskOpen.Enabled = false;
            _lblDiskStatus = NewLabel("Готово к сканированию", 778, 76, 162, 24, _fontSmall, "Muted", ContentAlignment.MiddleRight, cardTop);
            _diskProgress = new ProgressBar();
            _diskProgress.Location = new Point(778, 104);
            _diskProgress.Size = new Size(162, 8);
            _diskProgress.Style = ProgressBarStyle.Marquee;
            _diskProgress.Visible = false;
            cardTop.Controls.Add(_diskProgress);
            _lblDiskPath = NewLabel("Выберите диск и нажмите «Сканировать».", 18, 118, 920, 20, _fontSmall, "Muted", ContentAlignment.TopLeft, cardTop);

            Panel cardFolders = NewCardPanel(0, 158, 590, 488, "Card", 14, disk);
            NewLabel("Папки", 16, 12, 200, 22, _fontSection, "Text", ContentAlignment.TopLeft, cardFolders);
            NewLabel("двойной клик — перейти внутрь", 300, 14, 274, 18, _fontSmall, "Muted", ContentAlignment.MiddleRight, cardFolders);
            NewLabel("Папка", 18, 44, 340, 16, _fontSmall, "Muted", ContentAlignment.TopLeft, cardFolders);
            NewLabel("Размер", 390, 44, 90, 16, _fontSmall, "Muted", ContentAlignment.MiddleRight, cardFolders);
            NewLabel("Доля", 492, 44, 70, 16, _fontSmall, "Muted", ContentAlignment.MiddleRight, cardFolders);
            _diskFoldersList = NewDiskListBox(12, 66, 566, 408, cardFolders);

            Panel cardFiles = NewCardPanel(600, 158, 358, 488, "Card", 14, disk);
            NewLabel("Крупнейшие файлы", 16, 12, 320, 22, _fontSection, "Text", ContentAlignment.TopLeft, cardFiles);
            NewLabel("в текущей папке", 16, 34, 320, 16, _fontTiny, "Muted", ContentAlignment.TopLeft, cardFiles);
            NewLabel("Файл", 18, 54, 210, 14, _fontTiny, "Muted", ContentAlignment.TopLeft, cardFiles);
            NewLabel("Размер", 250, 54, 90, 14, _fontTiny, "Muted", ContentAlignment.MiddleRight, cardFiles);
            _diskFilesList = NewDiskListBox(12, 72, 334, 402, cardFiles);

            _btnDiskScan.Click += BtnDiskScan_Click;
            _btnDiskCancel.Click += BtnDiskCancel_Click;
            _btnDiskUp.Click += BtnDiskUp_Click;
            _btnDiskOpen.Click += BtnDiskOpen_Click;
            _diskCombo.SelectedIndexChanged += DiskCombo_SelectedIndexChanged;
            _diskFoldersList.DoubleClick += DiskFoldersList_DoubleClick;
            _diskFilesList.DoubleClick += DiskFilesList_DoubleClick;
        }

        private ListBox NewDiskListBox(int x, int y, int w, int h, Control parent)
        {
            ListBox lb = new ListBox();
            lb.Location = new Point(x, y);
            lb.Size = new Size(w, h);
            lb.DrawMode = DrawMode.OwnerDrawFixed;
            lb.ItemHeight = 28;
            lb.IntegralHeight = false;
            lb.BorderStyle = BorderStyle.None;
            lb.BackColor = Theme.Color("Card");
            lb.ForeColor = Theme.Color("Text");
            lb.Font = _fontBase;
            lb.HorizontalScrollbar = false;
            lb.Tag = "DiskList";
            lb.DrawItem += DiskList_DrawItem;
            parent.Controls.Add(lb);
            return lb;
        }

        private void BuildHistoryPage()
        {
            Panel history = NewPagePanel("history");

            Panel cardHistSum = NewCardPanel(0, 0, 958, 104, "Card", 14, history);
            NewLabel("История очисток", 18, 12, 400, 22, _fontSection, "Text", ContentAlignment.TopLeft, cardHistSum);
            _historySummary = NewLabel("Всего освобождено: 0 Б • операций: 0", 18, 46, 700, 24, _fontSummary, "Text", ContentAlignment.TopLeft, cardHistSum);
            _btnClearHistory = NewButton("Очистить историю", 760, 52, 180, 36, "Secondary", 10, 9f, ContentAlignment.MiddleCenter, cardHistSum);
            _btnClearHistory.Click += BtnClearHistory_Click;

            Panel cardHistList = NewCardPanel(0, 116, 958, 526, "Card", 14, history);
            _historyBox = NewTextBox(16, 16, 926, 494, "CardText", _fontBase, "");
            cardHistList.Controls.Add(_historyBox);
        }

        private void ApplyTheme()
        {
            Theme.SetTheme(Theme.DarkTheme);
            BackColor = Theme.Color("Bg");
            ForeColor = Theme.Color("Text");
            Theme.ApplyToControl(this);
            try
            {
                if (_diskCombo != null)
                {
                    _diskCombo.BackColor = Theme.Hex(Theme.Palette["InputBg"]);
                    _diskCombo.ForeColor = Theme.Hex(Theme.Palette["Text"]);
                }
                if (_diskFoldersList != null)
                {
                    _diskFoldersList.BackColor = Theme.Color("Card");
                    _diskFoldersList.ForeColor = Theme.Color("Text");
                    _diskFoldersList.Invalidate();
                }
                if (_diskFilesList != null)
                {
                    _diskFilesList.BackColor = Theme.Color("Card");
                    _diskFilesList.ForeColor = Theme.Color("Text");
                    _diskFilesList.Invalidate();
                }
            }
            catch { }
            if (_btnTheme != null)
            {
                _btnTheme.Text = Theme.DarkTheme ? "Светлая тема" : "Тёмная тема";
            }
            if (_badge != null)
            {
                if (CleanupEngine.IsAdmin)
                {
                    _badge.ForeColor = Theme.Color("Green");
                    _badge.Tag = "Label:Green";
                }
                else
                {
                    _badge.ForeColor = Theme.Color("Yellow");
                    _badge.Tag = "Label:Yellow";
                }
            }
        }

        private void UpdateBadge()
        {
            try
            {
                if (CleanupEngine.IsAdmin)
                {
                    _badge.Text = "● Администратор";
                    _badge.ForeColor = Theme.Color("Green");
                    _badge.Tag = "Label:Green";
                    if (_btnAdmin != null) _btnAdmin.Visible = false;
                }
                else
                {
                    _badge.Text = "● Обычные права";
                    _badge.ForeColor = Theme.Color("Yellow");
                    _badge.Tag = "Label:Yellow";
                }
            }
            catch { }
        }
    }
}
