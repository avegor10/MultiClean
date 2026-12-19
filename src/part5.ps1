function Get-LogColor {
    param([string]$Kind)
    try {
        $keyMap = @{ ok = 'LogOk'; warn = 'LogWarn'; err = 'LogErr'; head = 'LogHead'; info = 'LogInfo' }
        if ($script:Palette -and $keyMap.ContainsKey($Kind) -and $script:Palette.Contains([string]$keyMap[$Kind])) {
            return Get-HexColor ([string]$script:Palette[$keyMap[$Kind]])
        }
    } catch {}
    $isLight = $false
    try { $isLight = -not $script:DarkTheme } catch {}
    switch ($Kind) {
        'ok'   { if ($isLight) { return [System.Drawing.Color]::FromArgb(21, 128, 61) } else { return [System.Drawing.Color]::FromArgb(110, 231, 183) } }
        'warn' { if ($isLight) { return [System.Drawing.Color]::FromArgb(180, 83, 9) } else { return [System.Drawing.Color]::FromArgb(252, 211, 77) } }
        'err'  { if ($isLight) { return [System.Drawing.Color]::FromArgb(185, 28, 28) } else { return [System.Drawing.Color]::FromArgb(248, 113, 113) } }
        'head' { if ($isLight) { return [System.Drawing.Color]::FromArgb(29, 78, 216) } else { return [System.Drawing.Color]::FromArgb(125, 211, 252) } }
        default {
            if ($script:TxtLog) { return $script:TxtLog.ForeColor }
            try { if ($script:Palette -and $script:Palette.Contains('LogText')) { return Get-HexColor ([string]$script:Palette.LogText) } } catch {}
            return [System.Drawing.Color]::FromArgb(201, 209, 217)
        }
    }
}

function Write-Log {
    param([string]$Message, [string]$Kind = 'info')
    if (-not $script:TxtLog) { return }
    $line = ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message)
    if ($null -eq $script:LogEntries) { $script:LogEntries = @() }
    $script:LogEntries += [pscustomobject]@{ Text = $line; Kind = $Kind }
    $col = Get-LogColor $Kind
    $script:TxtLog.SelectionStart = $script:TxtLog.TextLength
    $script:TxtLog.SelectionLength = 0
    $script:TxtLog.SelectionColor = $col
    $script:TxtLog.AppendText($line + "`r`n")
    $script:TxtLog.ScrollToCaret()
}

function Render-Log {
    if (-not $script:TxtLog) { return }
    try {
        $script:TxtLog.Clear()
        foreach ($e in @($script:LogEntries)) {
            if ($null -eq $e) { continue }
            $col = Get-LogColor ([string]$e.Kind)
            $script:TxtLog.SelectionStart = $script:TxtLog.TextLength
            $script:TxtLog.SelectionLength = 0
            $script:TxtLog.SelectionColor = $col
            $script:TxtLog.AppendText(([string]$e.Text) + "`r`n")
        }
        $script:TxtLog.ScrollToCaret()
    } catch {}
}

function Update-Badge {
    try {
        if ($script:IsAdmin) {
            $script:Badge.Text = '● Администратор'
            $script:Badge.ForeColor = Get-ThemeColor 'Green'
            if ($script:BtnAdmin) { $script:BtnAdmin.Visible = $false }
        } else {
            $script:Badge.Text = '● Обычные права'
            $script:Badge.ForeColor = Get-ThemeColor 'Yellow'
        }
    } catch {}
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
    if ($Key -eq 'overview') {
        try {
            if (-not $script:Busy) { $null = Refresh-HealthIfStale }
            Update-Overview
        } catch {}
    }
    elseif ($Key -eq 'history') { try { Update-HistoryView } catch {} }
    elseif ($Key -eq 'optimize') { try { Update-GameView } catch {} }
}

function Refresh-HealthIfStale {
    $stale = $true
    if ($null -ne $script:LastHealth -and $null -ne $script:LastHealthAt) {
        try { if (((Get-Date) - $script:LastHealthAt).TotalSeconds -le 120) { $stale = $false } } catch { $stale = $true }
    }
    if (-not $stale) { return $false }
    try {
        $script:LastHealth = Get-HealthData
        $script:LastHealthAt = Get-Date
        return $true
    } catch { return $false }
}

function Update-Overview {
    $h = $script:LastHealth
    if ($null -eq $h) { return }
    $usedPct = 0
    if ($h.DiskTotal -gt 0) { $usedPct = [int][math]::Round(($h.DiskTotal - $h.DiskFree) / $h.DiskTotal * 100) }
    $script:StatValues['Disk'].Text = ('{0:N1} ГБ' -f ($h.DiskFree / 1GB))
    $script:StatSubs['Disk'].Text = ('свободно из {0:N0} ГБ • занято {1}%' -f ($h.DiskTotal / 1GB), $usedPct)
    $script:StatBars['Disk'].Value = $usedPct

    $script:StatValues['Ram'].Text = ('{0:N1} ГБ' -f $h.RamUsed)
    $script:StatSubs['Ram'].Text = ('используется из {0:N1} ГБ • {1}%' -f $h.RamTotal, $h.RamPct)
    $script:StatBars['Ram'].Value = $h.RamPct

    if ($null -ne $h.CpuLoad) { $script:StatValues['Cpu'].Text = "$($h.CpuLoad)%" } else { $script:StatValues['Cpu'].Text = '—' }
    $script:StatSubs['Cpu'].Text = 'текущая загрузка процессора'
    if ($null -ne $h.CpuLoad) { $script:StatBars['Cpu'].Value = $h.CpuLoad } else { $script:StatBars['Cpu'].Value = 0 }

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
        if (-not $cb -or -not $cb.Checked -or -not $cb.Enabled) { continue }
        if ($def.Admin -and -not $script:IsAdmin) { continue }
        $selCount++
        if ($null -ne $script:LastSizes -and $script:LastSizes.ContainsKey($def.Key) -and $null -ne $script:LastSizes[$def.Key]) {
            $total += [int64]$script:LastSizes[$def.Key]
        }
    }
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
        $name = [string]$pp.Name
        if (-not $name -or $name -eq 'Неизвестно') {
            if ($pp.Guid) { $name = [string]$pp.Guid } else { $name = 'Неизвестно (не удалось определить)' }
        }
        $script:PowerPlanLabel.Text = "Текущий план питания: $name"
    } catch {
        $script:PowerPlanLabel.Text = 'Текущий план питания: Неизвестно (не удалось определить)'
    }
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
        if ($def.Admin -and -not $script:IsAdmin) { $t += ' (нужны права администратора)'; $adminNeeded = $true }
        if ($def.Danger) { $t += ' (БЕЗВОЗВРАТНО)'; $hasDanger = $true }
        $titles += $t
        if ($script:LastSizes.ContainsKey($k)) { $est += [int64]$script:LastSizes[$k] }
    }
    $msg = "Будет очищено:`r`n• " + ($titles -join "`r`n• ")
    if ($hasDanger) { $msg += "`r`n`r`nВнимание: содержимое корзины будет удалено безвозвратно!" }
    if ($adminNeeded -and -not $script:IsAdmin) { $msg += "`r`n`r`nЧасть пунктов требует прав администратора — они будут пропущены." }
    if ($est -gt 0) { $msg += "`r`n`r`nОценка объёма: $(Format-Bytes $est)" }
    $msg += "`r`n`r`nПродолжить?"
    $ans = [System.Windows.Forms.MessageBox]::Show($script:Form, $msg, 'MultiClean — подтверждение', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    return ($ans -eq [System.Windows.Forms.DialogResult]::Yes)
}

function Show-DoneClean {
    param([int64]$Freed, [int]$Ok, [int]$Fail)
    $msg = "Очистка завершена.`r`n`r`nОсвобождено: $(Format-Bytes $Freed)`r`nУдалено объектов: $Ok"
    if ($Fail -gt 0) {
        $msg += "`r`nПропущено: $Fail`r`n`r`nНекоторые файлы не удалось удалить: они защищены системой или используются ею. Перезагрузите компьютер и повторите очистку."
    }
    [System.Windows.Forms.MessageBox]::Show($script:Form, $msg, 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
}

function Set-ButtonsEnabled {
    param([bool]$Enabled)
    foreach ($k in @($script:NavButtons.Keys)) {
        try { $script:NavButtons[$k].Enabled = $Enabled } catch {}
    }
    if ($script:BtnScan) { try { $script:BtnScan.Enabled = $Enabled } catch {} }
    if ($script:BtnClean) { try { $script:BtnClean.Enabled = $Enabled } catch {} }
    if ($script:BtnOpenTemp) { try { $script:BtnOpenTemp.Enabled = $Enabled } catch {} }
    if ($script:BtnRefreshOverview) { $script:BtnRefreshOverview.Enabled = $Enabled }
    if ($script:BtnClearHistory) { $script:BtnClearHistory.Enabled = $Enabled }
    if ($script:BtnGameOn) { try { $script:BtnGameOn.Enabled = $Enabled } catch {} }
    if ($script:BtnGameOff) { try { $script:BtnGameOff.Enabled = $Enabled } catch {} }
    if ($script:BtnRamTrim) { try { $script:BtnRamTrim.Enabled = $Enabled } catch {} }
    if ($script:BtnAdmin) { try { $script:BtnAdmin.Enabled = $Enabled } catch {} }
    if ($script:BtnTheme) { try { $script:BtnTheme.Enabled = $Enabled } catch {} }
}

function Run-Cleanup {
    if ($script:Busy) { return }
    $chosen = @()
    foreach ($def in $script:CleanupDefs) {
        $cb = $script:OptChecks[$def.Key]
        if ($cb -and $cb.Checked -and $cb.Enabled) { $chosen += $def.Key }
    }
    if ($chosen.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Отметьте хотя бы один пункт для очистки.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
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
        try {
            foreach ($k in $chosen) {
                $def = $map[$k]
                $script:LblCleanStatus.Text = "Очищаю: $($def.Title)…"
                [System.Windows.Forms.Application]::DoEvents()
                try {
                    $r = Clear-Category $def
                    $totalOk += [int]$r.Ok; $totalFail += [int]$r.Fail; $totalFreed += [int64]$r.Bytes
                    if ($r.Empty) { Write-Log "$($def.Title): уже пусто." 'info' }
                    elseif ($r.Error) {
                        $friendly = Get-FriendlyCleanError ([string]$r.Error)
                        Write-Log ("{0}: удалено {1}, пропущено {2}, освобождено {3}. {4}" -f $def.Title, $r.Ok, $r.Fail, (Format-Bytes $r.Bytes), $friendly) 'warn'
                    }
                    else {
                        $logKind = 'ok'
                        if ([int]$r.Fail -gt 0 -and [int]$r.Ok -gt 0) { $logKind = 'warn' }
                        elseif ([int]$r.Fail -gt 0 -and [int]$r.Ok -eq 0) { $logKind = 'err' }
                        Write-Log ("{0}: удалено {1}, пропущено {2}, освобождено {3}." -f $def.Title, $r.Ok, $r.Fail, (Format-Bytes $r.Bytes)) $logKind
                    }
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
        try { Update-CleanSizes; Update-HistoryView } catch {}
        Show-DoneClean -Freed $totalFreed -Ok $totalOk -Fail $totalFail
        $script:LastHealthAt = $null
        $script:Form.BeginInvoke([Action]{
            try { $null = Refresh-HealthIfStale; Update-Overview; Update-RamLabel } catch {}
        }) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-Scan {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblCleanStatus.Text = 'Сканирую категории…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        try {
            foreach ($def in $script:CleanupDefs) {
                $script:OptSizes[$def.Key].Text = '…'
            }
            [System.Windows.Forms.Application]::DoEvents()
            foreach ($def in $script:CleanupDefs) {
                if ($def.Admin -and -not $script:IsAdmin) {
                    $script:OptSizes[$def.Key].Text = 'нужны права администратора'
                    if ($script:LastSizes.ContainsKey($def.Key)) { $script:LastSizes.Remove($def.Key) }
                    [System.Windows.Forms.Application]::DoEvents()
                    continue
                }
                try {
                    $m = Measure-Category $def
                    $script:LastSizes[$def.Key] = [int64]$m.Bytes
                    $script:OptSizes[$def.Key].Text = Format-Bytes $m.Bytes
                } catch {
                    if ($script:LastSizes.ContainsKey($def.Key)) { $script:LastSizes.Remove($def.Key) }
                    $script:OptSizes[$def.Key].Text = 'ошибка'
                }
                [System.Windows.Forms.Application]::DoEvents()
            }
            Write-Log 'Анализ обновлён.' 'ok'
            $script:LblCleanStatus.Text = 'Готово. Отметьте нужные пункты и нажмите «Очистить выбранное».'
            Update-CleanSizes
        } catch {
            Write-Log ('Ошибка сканирования: ' + $_.Exception.Message) 'err'
            $script:LblCleanStatus.Text = 'Ошибка сканирования.'
        }
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-GameMode {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblGameStatus.Text = 'Включаю игровой режим…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $res = Set-PowerPlan -Guid $script:PowerPlanHigh
        if (-not $res.Ok) {
            if (-not $script:IsAdmin) {
                $script:LblGameStatus.Text = 'Не удалось переключить план питания (нужны права администратора).'
            } else {
                $script:LblGameStatus.Text = 'Не удалось переключить план питания: ' + $res.Message
            }
            Write-Log ('Игровой режим: ошибка переключения плана — ' + $res.Message) 'err'
            return
        }
        $trim = Invoke-RamTrim
        $script:LblGameStatus.Text = "Игровой режим включён. Освобождено $(Format-Bytes $trim.FreedBytes) RAM."
        Update-GameView
        Update-HistoryView
        Write-Log ("Игровой режим: план «Высокая производительность», освобождено $(Format-Bytes $trim.FreedBytes) RAM.") 'ok'
        Add-HistoryEntry -Action 'Игровой режим' -Freed $trim.FreedBytes -Ok 1 -Fail 0 -Details 'план питания + RAM'
        $script:LastHealthAt = $null
        $script:Form.BeginInvoke([Action]{
            try { $null = Refresh-HealthIfStale; Update-Overview; Update-RamLabel } catch {}
        }) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-NormalMode {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblGameStatus.Text = 'Возвращаю обычный режим…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $res = Set-PowerPlan -Guid $script:PowerPlanBalanced
        if (-not $res.Ok) {
            if (-not $script:IsAdmin) { $script:LblGameStatus.Text = 'Не удалось вернуть сбалансированный план питания (нужны права администратора).' }
            else { $script:LblGameStatus.Text = 'Не удалось вернуть сбалансированный план питания: ' + $res.Message }
            Write-Log ('Обычный режим: ошибка — ' + $res.Message) 'err'
            return
        }
        $script:LblGameStatus.Text = 'Обычный режим: сбалансированный план питания.'
        Update-GameView
        Update-HistoryView
        Write-Log 'План питания возвращён на «Сбалансированную».' 'ok'
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Invoke-RamFree {
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblRamStatus.Text = 'Освобождаю память…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $trim = Invoke-RamTrim
        $script:LblRamStatus.Text = ("Освобождено {0} RAM, затронуто процессов: {1}." -f (Format-Bytes $trim.FreedBytes), $trim.Trimmed)
        Update-RamLabel
        Update-HistoryView
        Write-Log ("Освобождение RAM: {0}, процессов: {1}." -f (Format-Bytes $trim.FreedBytes), $trim.Trimmed) 'ok'
        Add-HistoryEntry -Action 'Освобождение RAM' -Freed $trim.FreedBytes -Ok $trim.Trimmed -Fail 0 -Details 'EmptyWorkingSet'
        $script:LastHealthAt = $null
        $script:Form.BeginInvoke([Action]{
            try { $null = Refresh-HealthIfStale; Update-Overview; Update-RamLabel } catch {}
        }) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
}

function Start-OverviewTimer {
    if ($script:OverviewTimer) { return }
    $script:OverviewTimer = New-Object System.Windows.Forms.Timer
    $script:OverviewTimer.Interval = 1000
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
    if ($script:Busy) { return }
    $launcher = [string]$env:MULTICLEAN_LAUNCHER
    $useLauncher = ($launcher -ne '' -and (Test-Path -LiteralPath $launcher))
    if (-not $useLauncher -and -not $script:ScriptPath) {
        try { if ($MyInvocation.MyCommand -and $MyInvocation.MyCommand.Path) { $script:ScriptPath = $MyInvocation.MyCommand.Path } } catch {}
    }
    if (-not $useLauncher -and -not $script:ScriptPath) {
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Не удалось определить путь для перезапуска.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    try {
        if ($useLauncher) {
            Start-Process -FilePath $launcher -Verb RunAs -ErrorAction Stop | Out-Null
        } else {
            $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
            if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }
            Start-Process -FilePath $psExe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$($script:ScriptPath)`"" -Verb RunAs -ErrorAction Stop | Out-Null
        }
        $script:Form.Close()
    } catch {
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Запуск от администратора отменён или не удался.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    }
})

$script:NavButtons['overview'].Add_Click({ if (-not $script:Busy) { Set-Page 'overview' } })
$script:NavButtons['cleanup'].Add_Click({ if (-not $script:Busy) { Set-Page 'cleanup' } })
$script:NavButtons['optimize'].Add_Click({ if (-not $script:Busy) { Set-Page 'optimize' } })
$script:NavButtons['history'].Add_Click({ if (-not $script:Busy) { Set-Page 'history' } })

$script:BtnTheme.Add_Click({
    if ($script:Busy) { return }
    $script:DarkTheme = -not $script:DarkTheme
    Save-Settings
    Apply-Theme
    Update-Badge
    Render-Log
    try { Update-Overview } catch {}
})

$script:BtnRefreshOverview.Add_Click({
    if ($script:Busy) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    $script:LblOverviewUpdated.Text = 'Идёт анализ…'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $script:LastHealth = Get-HealthData
        $script:LastHealthAt = Get-Date
        Update-Overview
    } catch { Write-Log ('Ошибка анализа: ' + $_.Exception.Message) 'err' }
    finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
})

$script:BtnScan.Add_Click({ if (-not $script:Busy) { Invoke-Scan } })
$script:BtnClean.Add_Click({ if (-not $script:Busy) { Run-Cleanup } })
$script:BtnOpenTemp.Add_Click({
    if ($script:Busy) { return }
    try { Start-Process 'explorer.exe' -ArgumentList "`"$env:TEMP`"" } catch {}
})
$script:BtnGameOn.Add_Click({ if (-not $script:Busy) { Invoke-GameMode } })
$script:BtnGameOff.Add_Click({ if (-not $script:Busy) { Invoke-NormalMode } })
$script:BtnRamTrim.Add_Click({ if (-not $script:Busy) { Invoke-RamFree } })
$script:BtnClearHistory.Add_Click({
    if ($script:Busy) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show($script:Form, 'Удалить историю очисток? Это действие необратимо.', 'MultiClean — подтверждение', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $script:Busy = $true
    Set-ButtonsEnabled $false
    try {
        Clear-HistoryFile
        $stillExists = $false
        try { if ($script:HistoryPath) { $stillExists = Test-Path -LiteralPath $script:HistoryPath } } catch {}
        if ($stillExists) {
            Write-Log 'Не удалось удалить файл истории — он занят или защищён.' 'err'
            [System.Windows.Forms.MessageBox]::Show($script:Form, 'Не удалось удалить историю: файл занят или защищён.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } else {
            Write-Log 'История очисток удалена.' 'ok'
        }
        Update-HistoryView
    } catch {
        Write-Log ('Не удалось очистить историю: ' + $_.Exception.Message) 'err'
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Не удалось очистить историю.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    } finally {
        $script:Busy = $false
        Set-ButtonsEnabled $true
    }
})

$script:Form.Add_FormClosing({
    param($s, $e)
    if ($script:Busy) {
        $e.Cancel = $true
        try { $script:LblCleanStatus.Text = 'Идёт операция, пожалуйста подождите…' } catch {}
        try { $script:Form.Activate() } catch {}
        [System.Windows.Forms.MessageBox]::Show($script:Form, 'Идёт операция. Дождитесь её завершения, затем закройте окно.', 'MultiClean', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    try { if ($script:OverviewTimer) { $script:OverviewTimer.Stop(); $script:OverviewTimer.Dispose(); $script:OverviewTimer = $null } } catch {}
})

$script:Form.Add_Shown({
    try { $script:Form.WindowState = 'Normal'; $script:Form.BringToFront(); $script:Form.Activate() } catch {}
    Update-Badge
    if ($script:IsAdmin) {
        Write-Log 'Запущено с правами администратора — доступны все пункты очистки.' 'ok'
    } else {
        Write-Log 'Запущено от имени пользователя. Пункты с пометкой «нужен администратор» отключены — нажмите кнопку вверху, чтобы перезапустить MultiClean с правами.' 'warn'
    }
    Write-Log 'Ничего не удаляется без вашего подтверждения.' 'info'

    $drive = Get-DriveStats
    $mem = Get-MemoryInfo
    $up = Get-UptimeInfo
    $os = Get-OsInfo
    $cpuQuick = $null
    try { $c = [MultiCleanNative]::GetCpuLoad(); if ($c -ge 0) { $cpuQuick = [int][math]::Round($c) } } catch {}
    $quickFreePct = 0
    if ($drive.Total -gt 0) { $quickFreePct = [int][math]::Round($drive.Free / $drive.Total * 100) }
    $quickUsedPct = 100 - $quickFreePct

    $quick = [pscustomobject]@{
        Score = 0; Status = 'Анализ…'; Recommendations = @('Анализ системы выполняется…')
        DiskTotal = $drive.Total; DiskFree = $drive.Free; DiskFreePct = $quickFreePct
        DiskModel = ''; DiskMedia = ''
        RamTotal = $mem.Total; RamUsed = $mem.Used; RamPct = $mem.Pct
        CpuName = ''; CpuCores = 0; CpuThreads = 0; CpuSpeedMhz = 0; CpuLoad = $cpuQuick
        GpuNames = ''; OsName = $os.Name; OsBuild = $os.Build; LastUpdate = ''
        UptimeSeconds = $up.Seconds; UptimeText = $up.Text; UptimeDays = $up.Days
        Defender = $null; Firewall = $null; PendingReboot = $false; WindowsOld = $false
        Network = ''; TopProcesses = @()
    }
    $script:LastHealth = $quick
    $script:LastHealthAt = $null
    try {
        $script:StatValues['Disk'].Text = ('{0:N1} ГБ' -f ($drive.Free / 1GB))
        $script:StatSubs['Disk'].Text = ('свободно из {0:N0} ГБ • занято {1}%' -f ($drive.Total / 1GB), $quickUsedPct)
        $script:StatBars['Disk'].Value = $quickUsedPct
        $script:StatValues['Ram'].Text = ('{0:N1} ГБ' -f $mem.Used)
        $script:StatSubs['Ram'].Text = ('используется из {0:N1} ГБ • {1}%' -f $mem.Total, $mem.Pct)
        $script:StatBars['Ram'].Value = $mem.Pct
        if ($null -ne $cpuQuick) { $script:StatValues['Cpu'].Text = "$cpuQuick%"; $script:StatBars['Cpu'].Value = $cpuQuick }
        else { $script:StatValues['Cpu'].Text = '—'; $script:StatBars['Cpu'].Value = 0 }
        $script:StatSubs['Cpu'].Text = 'текущая загрузка процессора'
        $script:StatValues['Uptime'].Text = $up.Text
        $script:StatSubs['Uptime'].Text = ('{0} • {1}' -f $os.Name, $os.Build)
        $script:Gauge.Value = 0
        $script:Gauge.Caption = 'Анализ…'
        $script:DetailsBox.Text = 'Анализ системы выполняется…'
        $script:RecsBox.Text = 'Анализ системы выполняется…'
        $script:LblOverviewUpdated.Text = 'Идёт анализ…'
        Update-GameView
        Update-HistoryView
    } catch {}

    $script:Form.BeginInvoke([Action]{
        try {
            try {
                $script:LastHealth = Get-HealthData
            } catch { Write-Log ('Ошибка анализа: ' + $_.Exception.Message) 'err' }
            $script:LastHealthAt = Get-Date
            try { Update-Overview } catch {}
            Set-Page 'overview'
            Start-OverviewTimer
            try {
                $m = Get-MemoryInfo
                $cpu0 = $null
                if ($script:LastHealth -and $null -ne $script:LastHealth.CpuLoad) { $cpu0 = [double]$script:LastHealth.CpuLoad }
                if ($null -ne $cpu0) { $script:Chart.AddSample($cpu0, [double]$m.Pct) }
            } catch {}
            Invoke-Scan
        } catch { Write-Log ('Ошибка первичной загрузки: ' + $_.Exception.Message) 'err' }
    }) | Out-Null
})

[void][System.Windows.Forms.Application]::Run($script:Form)
