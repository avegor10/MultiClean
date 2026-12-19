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
