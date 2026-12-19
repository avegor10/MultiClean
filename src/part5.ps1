function Write-Log {
    param([string]$Message, [string]$Kind = 'info')
    if (-not $script:TxtLog) { return }
    $col = Get-HexColor $script:Palette.LogText
    switch ($Kind) {
        'ok'   { $col = [System.Drawing.Color]::FromArgb(110, 231, 183) }
        'warn' { $col = [System.Drawing.Color]::FromArgb(252, 211, 77) }
        'err'  { $col = [System.Drawing.Color]::FromArgb(248, 113, 113) }
        'head' { $col = [System.Drawing.Color]::FromArgb(125, 211, 252) }
    }
    $script:TxtLog.SelectionStart = $script:TxtLog.TextLength
    $script:TxtLog.SelectionLength = 0
    $script:TxtLog.SelectionColor = $col
    $script:TxtLog.AppendText(("[{0}] {1}`r`n" -f (Get-Date -Format 'HH:mm:ss'), $Message))
    $script:TxtLog.ScrollToCaret()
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
    if ($Key -eq 'overview') { try { Update-Overview } catch {} }
    elseif ($Key -eq 'history') { try { Update-HistoryView } catch {} }
    elseif ($Key -eq 'optimize') { try { Update-GameView } catch {} }
}

function Refresh-HealthIfStale {
    $now = Get-Date
    if ($null -eq $script:LastHealth -or ($now - $script:LastHealthAt).TotalSeconds -gt 120) {
        try {
            $script:LastHealth = Get-HealthData
            $script:LastHealthAt = $now
        } catch {}
    }
}

function Update-Overview {
    $h = $script:LastHealth
    if ($null -eq $h) { return }
    $usedPct = 0
    if ($h.DiskTotal -gt 0) { $usedPct = [int][math]::Round(($h.DiskTotal - $h.DiskFree) / $h.DiskTotal * 100) }
    $script:StatValues['Disk'].Text = ('{0:N1} ГБ' -f ($h.DiskFree / 1GB))
    $script:StatSubs['Disk'].Text = ('свободно из {0:N0} ГБ • занято {1}%' -f ($h.DiskTotal / 1GB), $usedPct)
    $script:StatBars['Disk'].Value = $h.DiskFreePct

    $script:StatValues['Ram'].Text = ('{0:N1} ГБ' -f $h.RamUsed)
    $script:StatSubs['Ram'].Text = ('используется из {0:N1} ГБ • {1}%' -f $h.RamTotal, $h.RamPct)
    $script:StatBars['Ram'].Value = $h.RamPct

    if ($null -ne $h.CpuLoad) { $script:StatValues['Cpu'].Text = "$($h.CpuLoad)%" } else { $script:StatValues['Cpu'].Text = '—' }
    $script:StatSubs['Cpu'].Text = 'текущая загрузка процессора'
    if ($null -ne $h.CpuLoad) { $script:StatBars['Cpu'].Value = $h.CpuLoad }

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
        if ($cb -and $cb.Checked -and $cb.Enabled) { $selCount++ }
    }
    foreach ($k in $script:LastSizes.Keys) { if ($script:LastSizes[$k] -gt 0) { $total += [int64]$script:LastSizes[$k] } }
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
        $name = $pp.Name
        if (-not $name -or $name -eq 'Неизвестно') { $name = $pp.Guid }
        $script:PowerPlanLabel.Text = "Текущий план питания: $name"
    } catch {}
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
        if ($def.Admin) { $t += ' (нужны права администратора)'; $adminNeeded = $true }
        if ($def.Danger) { $t += ' (БЕЗВОЗВРАТНО)'; $hasDanger = $true }
        $titles += $t
        if ($script:LastSizes.ContainsKey($k)) { $est += [int64]$script:LastSizes[$k] }
    }
    $msg = "Будет очищено:`r`n• " + ($titles -join "`r`n• ")
    if ($hasDanger) { $msg += "`r`n`r`nВнимание: содержимое корзины будет удалено безвозвратно!" }
    if ($adminNeeded -and -not $script:IsAdmin) { $msg += "`r`n`r`nЧасть пунктов требует прав администратора — они будут пропущены." }
    if ($est -gt 0) { $msg += "`r`n`r`nОценка объёма: $(Format-Bytes $est)" }
    $msg += "`r`n`r`nПродолжить?"
    $ans = [System.Windows.Forms.MessageBox]::Show($msg, 'MultiClean — подтверждение', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    return ($ans -eq [System.Windows.Forms.DialogResult]::Yes)
}

function Show-DoneClean {
    param([int64]$Freed, [int]$Ok, [int]$Fail)
    [System.Windows.Forms.MessageBox]::Show("Очистка завершена.`r`n`r`nОсвобождено: $(Format-Bytes $Freed)`r`nУдалено объектов: $Ok`r`nПропущено (занято или нет прав): $Fail", 'MultiClean', 'OK', 'Information') | Out-Null
}

function Set-ButtonsEnabled {
    param([bool]$Enabled)
    $script:BtnScan.Enabled = $Enabled
    $script:BtnClean.Enabled = $Enabled
    $script:BtnOpenTemp.Enabled = $Enabled
    if ($script:BtnRefreshOverview) { $script:BtnRefreshOverview.Enabled = $Enabled }
    if ($script:BtnClearHistory) { $script:BtnClearHistory.Enabled = $Enabled }
}

function Run-Cleanup {
    if ($script:Busy) { return }
    $chosen = @()
    foreach ($def in $script:CleanupDefs) {
        $cb = $script:OptChecks[$def.Key]
        if ($cb -and $cb.Checked -and $cb.Enabled) { $chosen += $def.Key }
    }
    if ($chosen.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Отметьте хотя бы один пункт для очистки.', 'MultiClean', 'OK', 'Information') | Out-Null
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
        foreach ($k in $chosen) {
            $def = $map[$k]
            $script:LblCleanStatus.Text = "Очищаю: $($def.Title)…"
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $r = Clear-Category $def
                $totalOk += [int]$r.Ok; $totalFail += [int]$r.Fail; $totalFreed += [int64]$r.Bytes
                if ($r.Empty) { Write-Log "$($def.Title): уже пусто." 'info' }
                elseif ($r.Error) { Write-Log "$($def.Title): ошибка — $($r.Error)" 'err' }
                else { Write-Log "$($def.Title): удалено $($r.Ok), пропущено $($r.Fail), освобождено $(Format-Bytes $r.Bytes)." 'ok' }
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
    $script:Busy = $false
    Set-ButtonsEnabled $true
    try { Update-CleanSizes; Update-HistoryView } catch {}
    Show-DoneClean -Freed $totalFreed -Ok $totalOk -Fail $totalFail
    try { $script:LastHealth = Get-HealthData; $script:LastHealthAt = Get-Date } catch {}
    try { Update-Overview } catch {}
}

function Invoke-Scan {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblCleanStatus.Text = 'Сканирую категории…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        foreach ($def in $script:CleanupDefs) {
            $script:OptSizes[$def.Key].Text = '…'
        }
        [System.Windows.Forms.Application]::DoEvents()
        foreach ($def in $script:CleanupDefs) {
            try {
                $m = Measure-Category $def
                $script:LastSizes[$def.Key] = [int64]$m.Bytes
                $script:OptSizes[$def.Key].Text = Format-Bytes $m.Bytes
            } catch { $script:LastSizes[$def.Key] = [int64]0 }
            [System.Windows.Forms.Application]::DoEvents()
        }
        Write-Log 'Анализ обновлён.' 'ok'
        $script:LblCleanStatus.Text = 'Готово. Отметьте нужные пункты и нажмите «Очистить выбранное».'
        Update-CleanSizes
    } catch {
        Write-Log ('Ошибка сканирования: ' + $_.Exception.Message) 'err'
        $script:LblCleanStatus.Text = 'Ошибка сканирования.'
    }
    $script:Busy = $false
    Set-ButtonsEnabled $true
}

function Invoke-GameMode {
    $res = Set-PowerPlan -Guid $script:PowerPlanHigh
    if (-not $res.Ok) {
        $script:LblGameStatus.Text = 'Не удалось переключить план питания (нужны права администратора).'
        return
    }
    $trim = Invoke-RamTrim
    $script:LblGameStatus.Text = "Игровой режим включён. Освобождено $(Format-Bytes $trim.FreedBytes) RAM."
    Update-GameView
    Write-Log ("Игровой режим: план «Высокая производительность», освобождено $(Format-Bytes $trim.FreedBytes) RAM.") 'ok'
    Add-HistoryEntry -Action 'Игровой режим' -Freed $trim.FreedBytes -Ok 1 -Fail 0 -Details 'план питания + RAM'
}

function Invoke-NormalMode {
    $res = Set-PowerPlan -Guid $script:PowerPlanBalanced
    if (-not $res.Ok) {
        $script:LblGameStatus.Text = 'Не удалось вернуть сбалансированный план питания.'
        return
    }
    $script:LblGameStatus.Text = 'Обычный режим: сбалансированный план питания.'
    Update-GameView
    Write-Log 'План питания возвращён на «Сбалансированную».' 'ok'
}

function Invoke-RamFree {
    $trim = Invoke-RamTrim
    $script:LblRamStatus.Text = ("Освобождено {0} RAM, затронуто процессов: {1}." -f (Format-Bytes $trim.FreedBytes), $trim.Trimmed)
    Update-RamLabel
    Write-Log ("Освобождение RAM: {0}, процессов: {1}." -f (Format-Bytes $trim.FreedBytes), $trim.Trimmed) 'ok'
    Add-HistoryEntry -Action 'Освобождение RAM' -Freed $trim.FreedBytes -Ok $trim.Trimmed -Fail 0 -Details 'EmptyWorkingSet'
}

function Start-OverviewTimer {
    $script:OverviewTimer = New-Object System.Windows.Forms.Timer
    $script:OverviewTimer.Interval = 2000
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
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',"`"$($script:ScriptPath)`"" -Verb RunAs -ErrorAction Stop | Out-Null
        $script:Form.Close()
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Запуск от администратора отменён или не удался.", 'MultiClean', 'OK', 'Information') | Out-Null
    }
})

$script:NavButtons['overview'].Add_Click({ Set-Page 'overview' })
$script:NavButtons['cleanup'].Add_Click({ Set-Page 'cleanup' })
$script:NavButtons['optimize'].Add_Click({ Set-Page 'optimize' })
$script:NavButtons['history'].Add_Click({ Set-Page 'history' })

$script:BtnTheme.Add_Click({
    $script:DarkTheme = -not $script:DarkTheme
    Save-Settings
    Apply-Theme
    try { Update-Overview } catch {}
})

$script:BtnRefreshOverview.Add_Click({
    if ($script:Busy) { return }
    $script:Busy = $true
    $script:LblOverviewUpdated.Text = 'Идёт анализ…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $script:LastHealth = Get-HealthData
        $script:LastHealthAt = Get-Date
        Update-Overview
    } catch { }
    $script:Busy = $false
    try { Update-Overview } catch {}
})

$script:BtnScan.Add_Click({ Invoke-Scan })
$script:BtnClean.Add_Click({ Run-Cleanup })
$script:BtnOpenTemp.Add_Click({ try { Start-Process 'explorer.exe' -ArgumentList $env:TEMP } catch {} })
$script:BtnGameOn.Add_Click({ Invoke-GameMode })
$script:BtnGameOff.Add_Click({ Invoke-NormalMode })
$script:BtnRamTrim.Add_Click({ Invoke-RamFree })
$script:BtnClearHistory.Add_Click({
    if ($script:Busy) { return }
    try { Clear-HistoryFile; Update-HistoryView } catch {}
})

$script:Form.Add_FormClosing({
    param($s, $e)
    if ($script:Busy) { $e.Cancel = $true; return }
    try { if ($script:OverviewTimer) { $script:OverviewTimer.Stop() } } catch {}
})

$script:Form.Add_Shown({
    try { $script:Form.WindowState = 'Normal'; $script:Form.BringToFront(); $script:Form.Activate() } catch {}
    if ($script:IsAdmin) {
        $script:Badge.Text = '● Администратор'
        $script:Badge.ForeColor = Get-ThemeColor 'Green'
        $script:BtnAdmin.Visible = $false
        Write-Log 'Запущено с правами администратора — доступны все пункты очистки.' 'ok'
    } else {
        $script:Badge.Text = '● Обычные права'
        $script:Badge.ForeColor = Get-ThemeColor 'Yellow'
        Write-Log 'Запущено от имени пользователя. Пункты с пометкой «нужен администратор» отключены — нажмите кнопку вверху, чтобы перезапустить MultiClean с правами.' 'warn'
    }
    Write-Log 'Ничего не удаляется без вашего подтверждения.' 'info'
    $script:LastHealthAt = Get-Date
    try {
        $script:LastHealth = Get-HealthData
        $script:LastHealthAt = Get-Date
        Update-Overview
        Update-GameView
        Update-HistoryView
    } catch { Write-Log ('Ошибка анализа: ' + $_.Exception.Message) 'err' }
    $script:Form.BeginInvoke([Action]{
        try {
            Set-Page 'overview'
            Start-OverviewTimer
            try {
                $m = Get-MemoryInfo
                $script:Chart.AddSample([double]$hLoad, [double]$m.Pct)
            } catch {}
            Invoke-Scan
        } catch {}
    }) | Out-Null
})

[void][System.Windows.Forms.Application]::Run($script:Form)
