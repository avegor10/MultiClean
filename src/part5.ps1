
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
