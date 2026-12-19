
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
