
if ($SelfTest) {
    $s = Get-ScanData
    Write-Output ("OS=" + $s.OsName + " | build=" + $s.Build + " | CPU=" + $s.CpuLoad + "% | RAM=" + $s.RamUsed + "/" + $s.RamTotal + " GB | C_free=" + [math]::Round($s.FreeDisk / 1GB, 2) + " GB | uptime=" + $s.Uptime)
    Write-Output ("UserTemp=" + (Format-Bytes $s.UserTempBytes) + " (" + $s.UserTempCount + ") | WinTemp=" + (Format-Bytes $s.WinTempBytes) + " (" + $s.WinTempCount + ") | Shader=" + (Format-Bytes $s.ShaderBytes) + " | WU=" + (Format-Bytes $s.WuBytes) + " | Bin=" + $s.RecycleCount + "/" + (Format-Bytes $s.RecycleBytes))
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
