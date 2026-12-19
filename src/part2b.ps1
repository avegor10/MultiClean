if ($SelfTest) {
    $h = Get-HealthData
    Write-Output ("Health: score=" + $h.Score + " status=" + $h.Status)
    Write-Output ("OS=" + $h.OsName + " build=" + $h.OsBuild + " | CPU=" + $h.CpuName + " (" + $h.CpuCores + "c/" + $h.CpuThreads + "t) load=" + $h.CpuLoad + "% | RAM=" + $h.RamUsed + "/" + $h.RamTotal + " GB (" + $h.RamPct + "%)")
    Write-Output ("Disk free=" + [math]::Round($h.DiskFree / 1GB, 2) + " GB (" + $h.DiskFreePct + "%) model=" + $h.DiskModel + " | GPU=" + $h.GpuNames)
    Write-Output ("Defender=" + $h.Defender + " Firewall=" + $h.Firewall + " PendingReboot=" + $h.PendingReboot + " WindowsOld=" + $h.WindowsOld + " Net=" + $h.Network)
    Write-Output ("Uptime=" + $h.UptimeText + " | LastUpdate=" + $h.LastUpdate)
    $bDef = $script:CleanupDefs | Where-Object { $_.Key -eq 'BrowserCaches' } | Select-Object -First 1
    $bSize = [int64]0
    if ($bDef) { $bSize = [int64](Measure-Category $bDef).Bytes }
    Write-Output ("BrowserCache=" + (Format-Bytes $bSize))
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
