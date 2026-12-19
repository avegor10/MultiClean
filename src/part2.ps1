$script:HistoryPath = Join-Path $env:LOCALAPPDATA 'MultiClean\history.jsonl'

$script:CleanupDefs = @(
    @{ Key = 'TempUser'; Title = 'Временные файлы пользователя'; Hint = 'Temp старше 12 часов'; Admin = $false; Default = $true; Danger = $false; Kind = 'old'; Hours = 12; Paths = @((Join-Path $env:LOCALAPPDATA 'Temp')) },
    @{ Key = 'ShaderCache'; Title = 'Кэш шейдеров DirectX / NVIDIA'; Hint = 'пересоздаётся автоматически'; Admin = $false; Default = $true; Danger = $false; Kind = 'all'; Paths = @((Join-Path $env:LOCALAPPDATA 'D3DSCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache')) },
    @{ Key = 'BrowserCaches'; Title = 'Кэш браузеров'; Hint = 'Chrome, Edge, Яндекс Браузер (закройте браузеры)'; Admin = $false; Default = $false; Danger = $false; Kind = 'browsercache'; Paths = @() },
    @{ Key = 'WerReports'; Title = 'Отчёты об ошибках и дампы'; Hint = 'CrashDumps и WER'; Admin = $false; Default = $false; Danger = $false; Kind = 'all'; Paths = @((Join-Path $env:LOCALAPPDATA 'CrashDumps'), (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportQueue'), (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportArchive'), 'C:\ProgramData\Microsoft\Windows\WER\ReportQueue', 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive') },
    @{ Key = 'ThumbCache'; Title = 'Кэш эскизов Проводника'; Hint = 'старше 7 дней; занятые файлы пропускаются'; Admin = $false; Default = $false; Danger = $false; Kind = 'cachefiles'; Days = 7; Paths = @((Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer')) },
    @{ Key = 'RecycleBin'; Title = 'Корзина'; Hint = 'БЕЗВОЗВРАТНО удаляет всё содержимое корзины'; Admin = $false; Default = $false; Danger = $true; Kind = 'recycle'; Paths = @() },
    @{ Key = 'TempWindows'; Title = 'Temp Windows'; Hint = 'старше 7 дней, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'old'; Hours = 168; Paths = @('C:\Windows\Temp') },
    @{ Key = 'WuCache'; Title = 'Кэш загрузок Windows Update'; Hint = 'нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\SoftwareDistribution\Download') },
    @{ Key = 'DeliveryOpt'; Title = 'Кэш Доставки оптимизации'; Hint = 'нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache') },
    @{ Key = 'Prefetch'; Title = 'Файлы Prefetch'; Hint = 'старше 7 дней, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'old'; Hours = 168; Paths = @('C:\Windows\Prefetch') },
    @{ Key = 'Minidump'; Title = 'Мини-дампы ошибок'; Hint = 'C:\Windows\Minidump, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\Minidump') }
)

function Get-RecycleInfo {
    $cnt = 0; $bytes = [int64]0
    try {
        $sh = New-Object -ComObject Shell.Application
        $items = $sh.Namespace(10).Items()
        $cnt = [int]$items.Count
        foreach ($it in $items) { try { $bytes += [int64]$it.Size } catch {} }
    } catch {}
    return [pscustomobject]@{ Count = $cnt; Bytes = $bytes }
}

function Remove-ItemCounted($Item) {
    try {
        $attr = [int]$Item.Attributes
        if (($attr -band [int][System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            return [pscustomobject]@{ Ok = $false; Bytes = [int64]0 }
        }
    } catch {}
    $size = [int64]0
    try { $size = Get-ItemBytes $Item } catch {}
    try {
        Remove-Item -LiteralPath $Item.FullName -Recurse -Force -ErrorAction Stop
        return [pscustomobject]@{ Ok = $true; Bytes = $size }
    } catch { return [pscustomobject]@{ Ok = $false; Bytes = [int64]0 } }
}

function Get-CategoryTargets {
    param($Def)
    $targets = @()
    $kind = [string]$Def.Kind
    if ($kind -eq 'browsercache') {
        $bases = @('Google\Chrome\User Data', 'Microsoft\Edge\User Data', 'Yandex\YandexBrowser\User Data')
        foreach ($rel in $bases) {
            $root = Join-Path $env:LOCALAPPDATA $rel
            if (-not (Test-Path -LiteralPath $root)) { continue }
            $profiles = @()
            try { $profiles = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }) } catch { $profiles = @() }
            foreach ($pr in $profiles) {
                foreach ($sub in @('Cache', 'Code Cache', 'GPUCache')) {
                    $p = Join-Path $pr.FullName $sub
                    if (Test-Path -LiteralPath $p) { $targets += [pscustomobject]@{ Mode = 'all'; Path = $p; Cutoff = $null } }
                }
            }
        }
        return $targets
    }
    if ($kind -eq 'old') {
        $cut = (Get-Date).AddHours(-[double]$Def.Hours).ToUniversalTime()
        foreach ($p in @($Def.Paths)) { if ($p) { $targets += [pscustomobject]@{ Mode = 'old'; Path = [string]$p; Cutoff = $cut } } }
        return $targets
    }
    if ($kind -eq 'cachefiles') {
        $cut = (Get-Date).AddDays(-[double]$Def.Days).ToUniversalTime()
        foreach ($p in @($Def.Paths)) { if ($p) { $targets += [pscustomobject]@{ Mode = 'cachefiles'; Path = [string]$p; Cutoff = $cut } } }
        return $targets
    }
    if ($kind -eq 'all') {
        foreach ($p in @($Def.Paths)) { if ($p) { $targets += [pscustomobject]@{ Mode = 'all'; Path = [string]$p; Cutoff = $null } } }
        return $targets
    }
    return @()
}

function Measure-Category {
    param($Def)
    if ($Def.Kind -eq 'recycle') {
        $ri = Get-RecycleInfo
        return [pscustomobject]@{ Bytes = [int64]$ri.Bytes; Count = [int]$ri.Count }
    }
    $bytes = [int64]0; $count = 0
    foreach ($t in (Get-CategoryTargets $Def)) {
        try {
            if ($t.Mode -eq 'old') {
                $st = [MultiCleanNative]::ScanTemp($t.Path, $t.Cutoff)
                $bytes += [int64]$st.Bytes; $count += [int]$st.Count
            } elseif ($t.Mode -eq 'all') {
                $st = [MultiCleanNative]::ScanDirectory($t.Path)
                $bytes += [int64]$st.Bytes; $count += [int]$st.Count
            } elseif ($t.Mode -eq 'cachefiles') {
                if (Test-Path -LiteralPath $t.Path) {
                    $files = @(Get-ChildItem -LiteralPath $t.Path -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(thumbcache|iconcache)_.*\.db$' -and $_.LastWriteTimeUtc -lt $t.Cutoff })
                    foreach ($f in $files) { $bytes += [int64]$f.Length; $count++ }
                }
            }
        } catch {}
    }
    return [pscustomobject]@{ Bytes = $bytes; Count = $count }
}

function Clear-Target {
    param($Target)
    $freed = [int64]0; $ok = 0; $fail = 0
    if (-not (Test-Path -LiteralPath $Target.Path)) { return @{ Ok = 0; Fail = 0; Bytes = [int64]0 } }
    $items = @()
    if ($Target.Mode -eq 'old') {
        try { $items = @(Get-ChildItem -LiteralPath $Target.Path -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTimeUtc -lt $Target.Cutoff }) } catch { $items = @() }
    } elseif ($Target.Mode -eq 'all') {
        try { $items = @(Get-ChildItem -LiteralPath $Target.Path -Force -ErrorAction SilentlyContinue) } catch { $items = @() }
    } elseif ($Target.Mode -eq 'cachefiles') {
        try { $items = @(Get-ChildItem -LiteralPath $Target.Path -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(thumbcache|iconcache)_.*\.db$' -and $_.LastWriteTimeUtc -lt $Target.Cutoff }) } catch { $items = @() }
    }
    foreach ($i in $items) {
        $r = Remove-ItemCounted $i
        if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
        [System.Windows.Forms.Application]::DoEvents()
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Clear-Category {
    param($Def)
    if ($Def.Kind -eq 'recycle') {
        $before = Get-RecycleInfo
        if ($before.Count -eq 0) { return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Empty = $true } }
        try {
            Clear-RecycleBin -DriveLetter C -Force -Confirm:$false -ErrorAction Stop
            return @{ Ok = [int]$before.Count; Fail = 0; Bytes = [int64]$before.Bytes; Empty = $false }
        } catch {
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Empty = $false; Error = $_.Exception.Message }
        }
    }
    $ok = 0; $fail = 0; $freed = [int64]0
    foreach ($t in (Get-CategoryTargets $Def)) {
        $r = Clear-Target $t
        $ok += [int]$r.Ok; $fail += [int]$r.Fail; $freed += [int64]$r.Bytes
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed; Empty = $false }
}

function Clear-OldInDir {
    param([string]$Path, [datetime]$Cutoff)
    $items = @()
    if (Test-Path -LiteralPath $Path) {
        $items = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $Cutoff })
    }
    $freed = [int64]0; $ok = 0; $fail = 0
    foreach ($i in $items) {
        $r = Remove-ItemCounted $i
        if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
        [System.Windows.Forms.Application]::DoEvents()
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Get-WindowsOldBytes {
    try {
        if (Test-Path -LiteralPath 'C:\Windows.old') { return [int64]([MultiCleanNative]::ScanDirectory('C:\Windows.old').Bytes) }
    } catch {}
    return [int64]0
}

function Add-HistoryEntry {
    param([string]$Action, [int64]$Freed, [int]$Ok, [int]$Fail, [string]$Details = '')
    try {
        $dir = Split-Path -Path $script:HistoryPath -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $entry = [ordered]@{
            time = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            action = $Action
            freed = $Freed
            ok = $Ok
            fail = $Fail
            details = $Details
        }
        Add-Content -LiteralPath $script:HistoryPath -Value ($entry | ConvertTo-Json -Compress) -Encoding UTF8
    } catch {}
}

function Get-HistoryEntries {
    $list = @()
    try {
        if (Test-Path -LiteralPath $script:HistoryPath) {
            Get-Content -LiteralPath $script:HistoryPath -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object {
                if ($_.Trim() -ne '') {
                    try { $list += ($_ | ConvertFrom-Json) } catch {}
                }
            }
        }
    } catch {}
    return @($list)
}

function Clear-HistoryFile {
    try { if (Test-Path -LiteralPath $script:HistoryPath) { Remove-Item -LiteralPath $script:HistoryPath -Force -ErrorAction Stop } } catch {}
}

function Get-ActivePowerPlan {
    try {
        $out = & powercfg /getactivescheme 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            $s = ($out | Out-String).Trim()
            if ($s -match '([0-9a-fA-F-]{36})\s*(?:\((.*)\))?') {
                $guid = $Matches[1]
                $name = ''
                if ($Matches.ContainsKey(2) -and $Matches[2]) { $name = $Matches[2].Trim() }
                return [pscustomobject]@{ Guid = $guid; Name = $name; Raw = $s }
            }
        }
    } catch {}
    return [pscustomobject]@{ Guid = ''; Name = 'Неизвестно'; Raw = '' }
}

$script:PowerPlanBalanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$script:PowerPlanHigh = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'

function Set-PowerPlan {
    param([string]$Guid)
    try {
        $out = & powercfg /setactive $Guid 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0) { return @{ Ok = $true; Message = '' } }
        return @{ Ok = $false; Message = $out.Trim() }
    } catch { return @{ Ok = $false; Message = $_.Exception.Message } }
}

function Invoke-RamTrim {
    $before = Get-MemoryInfo
    [int]$trimmed = 0
    [long]$reportedFreed = 0
    try { $reportedFreed = [MultiCleanNative]::TrimWorkingSets([ref]$trimmed) } catch {}
    Start-Sleep -Milliseconds 250
    $after = Get-MemoryInfo
    $freedByMem = [int64](($before.Used - $after.Used) * 1GB)
    if ($freedByMem -lt 0) { $freedByMem = 0 }
    $freed = $freedByMem
    if ($freed -eq 0 -and $reportedFreed -gt 0) { $freed = $reportedFreed }
    return [pscustomobject]@{ Trimmed = $trimmed; FreedBytes = [int64]$freed; Before = $before.Used; After = $after.Used }
}
