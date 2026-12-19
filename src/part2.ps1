$script:HistoryPath = Join-Path $env:LOCALAPPDATA 'MultiClean\history.jsonl'
$script:HistoryMaxEntries = 200
$script:LastOwnershipError = ''
$script:UserTempPath = if ($env:TEMP) { $env:TEMP } else { Join-Path $env:LOCALAPPDATA 'Temp' }

$script:CleanupDefs = @(
    @{ Key = 'TempUser'; Title = 'Временные файлы пользователя'; Hint = 'Temp старше 12 часов'; Admin = $false; Default = $true; Danger = $false; Kind = 'old'; Hours = 12; Paths = @($script:UserTempPath) },
    @{ Key = 'ShaderCache'; Title = 'Кэш шейдеров DirectX / NVIDIA'; Hint = 'пересоздаётся автоматически'; Admin = $false; Default = $true; Danger = $false; Kind = 'all'; Paths = @((Join-Path $env:LOCALAPPDATA 'D3DSCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache')) },
    @{ Key = 'BrowserCaches'; Title = 'Кэш браузеров'; Hint = 'Chrome, Edge, Яндекс Браузер, Brave, Firefox (закройте браузеры)'; Admin = $false; Default = $false; Danger = $false; Kind = 'browsercache'; Paths = @() },
    @{ Key = 'WerReports'; Title = 'Отчёты об ошибках и дампы пользователя'; Hint = 'CrashDumps и WER пользователя'; Admin = $false; Default = $false; Danger = $false; Kind = 'all'; Paths = @((Join-Path $env:LOCALAPPDATA 'CrashDumps'), (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportQueue'), (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportArchive')) },
    @{ Key = 'WerReportsSystem'; Title = 'Системные отчёты об ошибках Windows'; Hint = 'WER в ProgramData, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\ProgramData\Microsoft\Windows\WER\ReportQueue', 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive') },
    @{ Key = 'ThumbCache'; Title = 'Кэш эскизов Проводника'; Hint = 'старше 7 дней; занятые файлы пропускаются'; Admin = $false; Default = $false; Danger = $false; Kind = 'cachefiles'; Days = 7; Paths = @((Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer')) },
    @{ Key = 'RecycleBin'; Title = 'Корзина'; Hint = 'БЕЗВОЗВРАТНО удаляет всё содержимое корзины'; Admin = $false; Default = $false; Danger = $true; Kind = 'recycle'; Paths = @() },
    @{ Key = 'TempWindows'; Title = 'Temp Windows'; Hint = 'старше 7 дней, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'old'; Hours = 168; Paths = @('C:\Windows\Temp') },
    @{ Key = 'WuCache'; Title = 'Кэш загрузок Windows Update'; Hint = 'нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\SoftwareDistribution\Download') },
    @{ Key = 'DeliveryOpt'; Title = 'Кэш Доставки оптимизации'; Hint = 'нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache') },
    @{ Key = 'Prefetch'; Title = 'Файлы Prefetch'; Hint = 'старше 7 дней, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'old'; Hours = 168; Paths = @('C:\Windows\Prefetch') },
    @{ Key = 'Minidump'; Title = 'Мини-дампы ошибок'; Hint = 'C:\Windows\Minidump, нужны права администратора'; Admin = $true; Default = $false; Danger = $false; Kind = 'all'; Paths = @('C:\Windows\Minidump') }
)

function Convert-ToUtcTime {
    param([datetime]$Value)
    if ($Value.Kind -eq [System.DateTimeKind]::Utc) { return $Value }
    return $Value.ToUniversalTime()
}

function Test-PathIsReparse {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    try {
        $attr = [System.IO.File]::GetAttributes($Path)
        return (($attr -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
    } catch { return $false }
}

function Test-AccessDeniedException {
    param($Exception)
    if ($null -eq $Exception) { return $false }
    $probe = $Exception
    for ($i = 0; $i -lt 8 -and $null -ne $probe; $i++) {
        if ($probe -is [System.UnauthorizedAccessException]) { return $true }
        try {
            $hr = [int]$probe.HResult
            if ($hr -eq -2147024891 -or $hr -eq 5) { return $true }
        } catch {}
        $probe = $probe.InnerException
    }
    return $false
}

function Test-AccessDeniedMessage {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    return ($Text -match '(?i)(отказано в доступе|доступ запрещ[её]н|не разрешена|санкционированн|access to the path is denied|access is denied|access denied|\bdenied\b|unauthorized|privilege|привилег|запрещ)')
}

function Test-AccessDeniedError {
    param($Exception, [string]$Text = '')
    if (Test-AccessDeniedException $Exception) { return $true }
    $allMsg = [string]$Text
    $probe = $Exception
    for ($i = 0; $i -lt 8 -and $null -ne $probe; $i++) {
        try { $allMsg += ' ' + [string]$probe.Message } catch {}
        $probe = $probe.InnerException
    }
    return (Test-AccessDeniedMessage $allMsg)
}

function Find-TreeReparse {
    param([string]$Path)
    $result = [pscustomobject]@{
        Complete = $true
        HasReparse = $false
        ReparsePath = ''
        AccessDenied = $false
        InaccessiblePath = ''
        Bytes = [int64]0
        FileCount = 0
        Exists = $false
    }
    if ([string]::IsNullOrWhiteSpace($Path)) { $result.Complete = $false; return $result }
    $root = $null
    try { $root = New-Object System.IO.DirectoryInfo -ArgumentList $Path } catch { $result.Complete = $false; return $result }
    try {
        if (-not $root.Exists) { return $result }
        $result.Exists = $true
        if (($root.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            $result.HasReparse = $true
            $result.ReparsePath = $root.FullName
            return $result
        }
    } catch {
        $result.Complete = $false
        if (Test-AccessDeniedException $_.Exception) { $result.AccessDenied = $true }
        try { $result.InaccessiblePath = $root.FullName } catch {}
        return $result
    }
    $stack = New-Object System.Collections.Stack
    $stack.Push($root)
    $files = 0
    $bytes = [int64]0
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $entries = $null
        try { $entries = $dir.GetFileSystemInfos() } catch {
            $result.Complete = $false
            if (Test-AccessDeniedException $_.Exception) { $result.AccessDenied = $true }
            if (-not $result.InaccessiblePath) { try { $result.InaccessiblePath = $dir.FullName } catch {} }
            continue
        }
        foreach ($e in $entries) {
            try {
                $at = $e.Attributes
                if (($at -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                    $result.HasReparse = $true
                    $result.ReparsePath = $e.FullName
                    $result.Bytes = $bytes
                    $result.FileCount = $files
                    return $result
                }
                if (($at -band [System.IO.FileAttributes]::Directory) -ne 0) {
                    $stack.Push($e)
                } else {
                    $files++
                    try { $bytes += [int64]$e.Length } catch {}
                }
            } catch {
                $result.Complete = $false
                if (Test-AccessDeniedException $_.Exception) { $result.AccessDenied = $true }
                if (-not $result.InaccessiblePath) { try { $result.InaccessiblePath = $e.FullName } catch {} }
            }
        }
    }
    $result.Bytes = $bytes
    $result.FileCount = $files
    return $result
}

function Test-DirectoryListable {
    param([string]$Path)
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $true }
        $en = [System.IO.Directory]::EnumerateFileSystemEntries($Path).GetEnumerator()
        try { [void]$en.MoveNext() } finally { try { $en.Dispose() } catch {} }
        return $true
    } catch { return $false }
}

function Get-OldTreeData {
    param([string]$Path, [datetime]$CutoffUtc)
    $cut = Convert-ToUtcTime $CutoffUtc
    $fileList = New-Object 'System.Collections.Generic.List[object]'
    $dirList = New-Object 'System.Collections.Generic.List[object]'
    $bytes = [int64]0
    $count = 0
    $accessDenied = $false
    $inaccessible = ''
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $false; InaccessiblePath = '' }
    }
    $root = $null
    try { $root = New-Object System.IO.DirectoryInfo -ArgumentList $Path } catch {
        return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $true; InaccessiblePath = $Path }
    }
    try {
        if (-not $root.Exists) {
            return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $false; InaccessiblePath = '' }
        }
        if (($root.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $false; InaccessiblePath = '' }
        }
    } catch {
        return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]0; Count = 0; AccessDenied = $true; InaccessiblePath = $Path }
    }
    $stack = New-Object System.Collections.Stack
    $stack.Push($root)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $fs = $null
        try { $fs = $dir.GetFiles() } catch {
            $accessDenied = $true
            if (-not $inaccessible) { try { $inaccessible = $dir.FullName } catch {} }
        }
        if ($fs) {
            foreach ($f in $fs) {
                try {
                    if (($f.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                    if ($f.LastWriteTimeUtc -lt $cut) {
                        $fileList.Add($f)
                        $bytes += [int64]$f.Length
                        $count++
                    }
                } catch {}
            }
        }
        $subs = $null
        try { $subs = $dir.GetDirectories() } catch {
            $accessDenied = $true
            if (-not $inaccessible) { try { $inaccessible = $dir.FullName } catch {} }
        }
        if ($subs) {
            foreach ($d in $subs) {
                try {
                    if (($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                    $dirList.Add($d)
                    $stack.Push($d)
                } catch {}
            }
        }
    }
    return [pscustomobject]@{ Files = $fileList; Dirs = $dirList; Bytes = [int64]$bytes; Count = $count; AccessDenied = $accessDenied; InaccessiblePath = $inaccessible }
}

function Get-RecycleInfo {
    $cnt = 0
    $bytes = [int64]0
    $err = ''
    try {
        $sh = New-Object -ComObject Shell.Application
        $ns = $sh.Namespace(10)
        if ($null -eq $ns) { throw 'Оболочка Windows не вернула содержимое корзины.' }
        $items = $ns.Items()
        if ($null -eq $items) { throw 'Не удалось получить список элементов корзины.' }
        $cnt = [int]$items.Count
        foreach ($it in $items) { try { $bytes += [int64]$it.Size } catch {} }
    } catch {
        $err = [string]$_.Exception.Message
        if (-not $err) { $err = 'Не удалось получить сведения о корзине.' }
        $cnt = 0
        $bytes = [int64]0
    }
    return [pscustomobject]@{ Count = $cnt; Bytes = $bytes; Error = $err }
}

function Remove-ItemCounted($Item) {
    $result = [pscustomobject]@{
        Ok = $false
        Bytes = [int64]0
        Message = ''
        AccessDenied = $false
        Count = 0
        TotalCount = 0
    }
    if ($null -eq $Item -or -not $Item.FullName) {
        $result.Message = 'Некорректный элемент.'
        return $result
    }
    $path = [string]$Item.FullName
    $isContainer = $false
    try { $isContainer = [bool]$Item.PSIsContainer } catch {}
    $attr = $null
    try { $attr = [int]$Item.Attributes } catch {}
    if ($null -eq $attr) {
        try { $attr = [int][System.IO.File]::GetAttributes($path) } catch {}
    }
    if ($null -eq $attr) {
        $result.Message = 'Не удалось прочитать атрибуты элемента (нет доступа).'
        $result.AccessDenied = $true
        return $result
    }
    if (($attr -band [int][System.IO.FileAttributes]::Directory) -ne 0) { $isContainer = $true }
    if (($attr -band [int][System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        $result.Message = 'Пропущено: символическая ссылка или точка подключения.'
        return $result
    }
    $initialSize = [int64]0
    $initialCount = 0
    if ($isContainer) {
        $tree = Find-TreeReparse -Path $path
        if ($tree.HasReparse) {
            $result.Message = 'Пропущено: внутри папки есть символическая ссылка или точка подключения (' + $tree.ReparsePath + ').'
            return $result
        }
        if (-not $tree.Complete) {
            $result.Message = 'Не удалось проверить папку на наличие символических ссылок (нет доступа).'
            $result.AccessDenied = [bool]$tree.AccessDenied
            if (-not $tree.AccessDenied) { $result.Message = 'Не удалось проверить папку на наличие символических ссылок.' }
            return $result
        }
        $initialSize = [int64]$tree.Bytes
        $initialCount = [int]$tree.FileCount
        $result.TotalCount = $initialCount
    } else {
        $initialCount = 1
        $result.TotalCount = 1
        try {
            $fi = New-Object System.IO.FileInfo -ArgumentList $path
            if ($fi.Exists) { $initialSize = [int64]$fi.Length }
        } catch {}
        if (($attr -band [int][System.IO.FileAttributes]::ReadOnly) -ne 0) {
            try {
                $newAttr = [System.IO.FileAttributes]($attr -band (-bnot [int][System.IO.FileAttributes]::ReadOnly))
                [System.IO.File]::SetAttributes($path, $newAttr)
            } catch {}
        }
    }
    try {
        Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop
        $result.Ok = $true
        $result.Bytes = $initialSize
        $result.Count = $initialCount
        return $result
    } catch {
        $ex = $_.Exception
        $msg = [string]$ex.Message
        $denied = Test-AccessDeniedError -Exception $ex -Text $msg
        if (-not (Test-Path -LiteralPath $path)) {
            $result.Ok = $true
            $result.Bytes = $initialSize
            $result.Count = $initialCount
            return $result
        }
        $remaining = [int64]-1
        if ($isContainer) {
            $afterTree = Find-TreeReparse -Path $path
            if ($afterTree.Complete -and -not $afterTree.HasReparse) { $remaining = [int64]$afterTree.Bytes }
        } else {
            try {
                $fi2 = New-Object System.IO.FileInfo -ArgumentList $path
                if ($fi2.Exists) { $remaining = [int64]$fi2.Length }
            } catch {}
        }
        $freed = [int64]0
        if ($remaining -ge 0) {
            $freed = $initialSize - $remaining
            if ($freed -lt 0) { $freed = 0 }
        }
        $result.Ok = $false
        $result.Bytes = $freed
        $result.Message = $msg
        $result.AccessDenied = $denied
        return $result
    }
}

function Get-FriendlyCleanError {
    param([string]$RawError)
    if (-not $RawError) { return '' }
    if (Test-AccessDeniedMessage $RawError) {
        return 'Файлы защищены системой или правами доступа. Перезагрузите компьютер и повторите очистку.'
    }
    if ($RawError -match '(?i)(символическая ссылка|точка подключения|reparse|Пропущено:)') {
        return 'Некоторые элементы пропущены: внутри папок найдены символические ссылки или точки подключения — для безопасности они не удаляются.'
    }
    if ($RawError -match '(?i)(используется|used by another process|being used|is being used|cannot access the file|process cannot access|занят|locked|блокирован)') {
        return 'Файлы используются другой программой (например, браузером или антивирусом). Закройте её и повторите очистку.'
    }
    return 'Не удалось удалить часть файлов. Перезагрузите компьютер и повторите очистку.'
}

function Invoke-TakeOwnershipTool {
    param([string]$Path, [bool]$Recurse, [string]$TakeownPath, [string]$IcaclsPath, [bool]$HasTakeown, [bool]$HasIcacls)
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $anyOk = $false
    $lastCode = $null
    try {
        if ($HasTakeown) {
            try {
                $args1 = @('/F', $Path, '/A')
                if ($Recurse) { $args1 += @('/R', '/D', 'Y') }
                $out1 = & $TakeownPath @args1 2>&1
                $code1 = $LASTEXITCODE
                $lastCode = $code1
                if ($code1 -eq 0) { $anyOk = $true }
            } catch { $lastCode = -1 }
        }
        if ($HasIcacls) {
            try {
                $args2 = @($Path, '/grant', '*S-1-5-32-544:F')
                if ($Recurse) { $args2 += '/T' }
                $args2 += @('/C', '/Q')
                $out2 = & $IcaclsPath @args2 2>&1
                $code2 = $LASTEXITCODE
                $lastCode = $code2
                if ($code2 -eq 0) { $anyOk = $true }
            } catch { $lastCode = -1 }
        }
        if (-not $anyOk -and $null -ne $lastCode) {
            $script:LastOwnershipError = 'takeown/icacls завершились с кодом ' + $lastCode + '.'
        }
        return $anyOk
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Invoke-TakeOwnership {
    param([string]$Path)
    $script:LastOwnershipError = ''
    if (-not $script:IsAdmin) { $script:LastOwnershipError = 'Нужны права администратора.'; return $false }
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if (Test-PathIsReparse $Path) {
        $script:LastOwnershipError = 'Пропущено: путь является символической ссылкой или точкой подключения.'
        return $false
    }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $takeown = Join-Path $env:WINDIR 'System32\takeown.exe'
        $icacls = Join-Path $env:WINDIR 'System32\icacls.exe'
        $hasTakeown = Test-Path -LiteralPath $takeown
        $hasIcacls = Test-Path -LiteralPath $icacls
        if (-not $hasTakeown -and -not $hasIcacls) {
            $script:LastOwnershipError = 'Утилиты takeown/icacls не найдены.'
            return $false
        }
        $isDir = $false
        try { $isDir = [System.IO.Directory]::Exists($Path) } catch {}
        if ($isDir) {
            $tree = Find-TreeReparse -Path $Path
            $guard = 0
            while ((-not $tree.Complete) -and $tree.AccessDenied -and (-not $tree.HasReparse) -and $tree.InaccessiblePath -and $guard -lt 5) {
                $guard++
                $sub = [string]$tree.InaccessiblePath
                if ([string]::IsNullOrWhiteSpace($sub)) { break }
                if (Test-PathIsReparse $sub) {
                    $script:LastOwnershipError = 'Пропущено: внутри папки есть символическая ссылка или точка подключения.'
                    return $false
                }
                $null = Invoke-TakeOwnershipTool -Path $sub -Recurse:$false -TakeownPath $takeown -IcaclsPath $icacls -HasTakeown $hasTakeown -HasIcacls $hasIcacls
                $next = Find-TreeReparse -Path $Path
                if ($next.InaccessiblePath -eq $tree.InaccessiblePath -and $next.Complete -eq $tree.Complete) {
                    $tree = $next
                    break
                }
                $tree = $next
            }
            if ($tree.HasReparse) {
                $script:LastOwnershipError = 'Пропущено: внутри папки обнаружена символическая ссылка или точка подключения (' + $tree.ReparsePath + ').'
                return $false
            }
            if (-not $tree.Complete) {
                $script:LastOwnershipError = 'Не удалось полностью проверить папку на символические ссылки — смена владельца отменена.'
                return $false
            }
        }
        $ok = Invoke-TakeOwnershipTool -Path $Path -Recurse:$isDir -TakeownPath $takeown -IcaclsPath $icacls -HasTakeown $hasTakeown -HasIcacls $hasIcacls
        if (-not $ok) {
            if (-not $script:LastOwnershipError) { $script:LastOwnershipError = 'Не удалось изменить владельца или права доступа.' }
            return $false
        }
        return $true
    } catch {
        $script:LastOwnershipError = [string]$_.Exception.Message
        return $false
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Remove-ProtectedItem {
    param($Item)
    $first = Remove-ItemCounted $Item
    if ($first.Ok) { return $first }
    if (-not $first.AccessDenied) { return $first }
    if (-not $script:IsAdmin) {
        $first.Message = ($first.Message + ' (нужны права администратора)').Trim()
        return $first
    }
    try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    $script:LastOwnershipError = ''
    $owned = Invoke-TakeOwnership -Path ([string]$Item.FullName)
    if (-not $owned) {
        if ($script:LastOwnershipError) { $first.Message = ($first.Message + ' ' + $script:LastOwnershipError).Trim() }
        else { $first.Message = ($first.Message + ' Не удалось изменить владельца или права доступа.').Trim() }
        return $first
    }
    $second = Remove-ItemCounted $Item
    $totalBytes = [int64]$first.Bytes + [int64]$second.Bytes
    $totalCount = 0
    if ($first.TotalCount -gt 0) { $totalCount = [int]$first.TotalCount }
    elseif ($second.TotalCount -gt 0) { $totalCount = [int]$second.TotalCount }
    if ($second.Ok) {
        return [pscustomobject]@{ Ok = $true; Bytes = $totalBytes; Message = ''; AccessDenied = $false; Count = $totalCount; TotalCount = $totalCount }
    }
    $path = [string]$Item.FullName
    $isContainer = $false
    try { $isContainer = [System.IO.Directory]::Exists($path) } catch {}
    if (-not $isContainer) {
        try { if (($Item.Attributes -band [System.IO.FileAttributes]::Directory) -ne 0) { $isContainer = $true } } catch {}
    }
    if ($isContainer -and (Test-Path -LiteralPath $path)) {
        $treeNow = Find-TreeReparse -Path $path
        if ($treeNow.HasReparse) {
            $second.Message = 'После смены владельца внутри папки обнаружена символическая ссылка или точка подключения — рекурсивное удаление отменено.'
            $second.AccessDenied = $false
        } elseif ($treeNow.Complete) {
            $remBefore = [int64]$treeNow.Bytes
            $deletedByDotNet = $false
            try {
                [System.IO.Directory]::Delete($path, $true)
                $deletedByDotNet = -not (Test-Path -LiteralPath $path)
            } catch {
                $deletedByDotNet = -not (Test-Path -LiteralPath $path)
                if (-not $deletedByDotNet) {
                    $afterTree = Find-TreeReparse -Path $path
                    if ($afterTree.Complete -and -not $afterTree.HasReparse) {
                        $delta = $remBefore - [int64]$afterTree.Bytes
                        if ($delta -gt 0) { $second.Bytes = [int64]$second.Bytes + $delta }
                    }
                }
            }
            if ($deletedByDotNet) {
                $finalBytes = $totalBytes + $remBefore
                return [pscustomobject]@{ Ok = $true; Bytes = $finalBytes; Message = ''; AccessDenied = $false; Count = $totalCount; TotalCount = $totalCount }
            }
        }
    }
    $finalBytes2 = [int64]$first.Bytes + [int64]$second.Bytes
    return [pscustomobject]@{
        Ok = $false
        Bytes = $finalBytes2
        Message = ('Не удалось удалить после смены владельца: ' + $second.Message).Trim()
        AccessDenied = [bool]$second.AccessDenied
        Count = 0
        TotalCount = $totalCount
    }
}

function Get-CategoryTargets {
    param($Def)
    $targets = New-Object 'System.Collections.Generic.List[object]'
    $kind = [string]$Def.Kind
    if ($kind -eq 'browsercache') {
        $roots = @(
            (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data'),
            (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data'),
            (Join-Path $env:LOCALAPPDATA 'Yandex\YandexBrowser\User Data'),
            (Join-Path $env:LOCALAPPDATA 'BraveSoftware\Brave-Browser\User Data')
        )
        $cacheSubs = @('Cache', 'Code Cache', 'GPUCache', 'GrShaderCache', 'GrShaderCache\GPUCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache', 'Service Worker\CacheStorage', 'Service Worker\ScriptCache')
        foreach ($root in $roots) {
            if (-not $root) { continue }
            try { if (-not (Test-Path -LiteralPath $root)) { continue } } catch { continue }
            if (Test-PathIsReparse $root) { continue }
            $profiles = @()
            try {
                $profiles = @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue | Where-Object {
                    (-not (Test-PathIsReparse -Path ([string]$_.FullName))) -and ($_.Name -eq 'Default' -or $_.Name -like 'Profile *')
                })
            } catch { $profiles = @() }
            foreach ($pr in $profiles) {
                if (Test-PathIsReparse ([string]$pr.FullName)) { continue }
                foreach ($sub in $cacheSubs) {
                    $p = Join-Path $pr.FullName $sub
                    if (Test-PathIsReparse $p) { continue }
                    try {
                        if (Test-Path -LiteralPath $p -PathType Container) {
                            $targets.Add([pscustomobject]@{ Mode = 'all'; Path = [string]$p; Cutoff = $null })
                        }
                    } catch {}
                }
            }
        }
        try {
            $ffRoot = Join-Path $env:LOCALAPPDATA 'Mozilla\Firefox\Profiles'
            if ((Test-Path -LiteralPath $ffRoot) -and -not (Test-PathIsReparse $ffRoot)) {
                foreach ($pr in @(Get-ChildItem -LiteralPath $ffRoot -Directory -Force -ErrorAction SilentlyContinue)) {
                    if (Test-PathIsReparse ([string]$pr.FullName)) { continue }
                    $p = Join-Path $pr.FullName 'cache2'
                    if (Test-PathIsReparse $p) { continue }
                    try {
                        if (Test-Path -LiteralPath $p -PathType Container) {
                            $targets.Add([pscustomobject]@{ Mode = 'all'; Path = [string]$p; Cutoff = $null })
                        }
                    } catch {}
                }
            }
        } catch {}
        return $targets.ToArray()
    }
    if ($kind -eq 'old') {
        $cut = (Get-Date).AddHours(-[double]$Def.Hours).ToUniversalTime()
        foreach ($p in @($Def.Paths)) {
            if (-not $p) { continue }
            $sp = [string]$p
            if (Test-PathIsReparse $sp) { continue }
            $targets.Add([pscustomobject]@{ Mode = 'old'; Path = $sp; Cutoff = $cut })
        }
        return $targets.ToArray()
    }
    if ($kind -eq 'cachefiles') {
        $cut = (Get-Date).AddDays(-[double]$Def.Days).ToUniversalTime()
        foreach ($p in @($Def.Paths)) {
            if (-not $p) { continue }
            $sp = [string]$p
            if (Test-PathIsReparse $sp) { continue }
            $targets.Add([pscustomobject]@{ Mode = 'cachefiles'; Path = $sp; Cutoff = $cut })
        }
        return $targets.ToArray()
    }
    if ($kind -eq 'all') {
        foreach ($p in @($Def.Paths)) {
            if (-not $p) { continue }
            $sp = [string]$p
            if (Test-PathIsReparse $sp) { continue }
            $targets.Add([pscustomobject]@{ Mode = 'all'; Path = $sp; Cutoff = $null })
        }
        return $targets.ToArray()
    }
    return @()
}

function Measure-Category {
    param($Def)
    $accessDenied = $false
    $unknown = $false
    $errText = ''
    if ($Def.Kind -eq 'recycle') {
        $ri = Get-RecycleInfo
        if ($ri.Error) {
            $unknown = $true
            $errText = [string]$ri.Error
        }
        return [pscustomobject]@{ Bytes = [int64]$ri.Bytes; Count = [int]$ri.Count; AccessDenied = $false; Unknown = $unknown; Error = $errText }
    }
    $bytes = [int64]0
    $count = 0
    foreach ($t in (Get-CategoryTargets $Def)) {
        if (-not $t -or -not $t.Path) { continue }
        if (Test-PathIsReparse ([string]$t.Path)) { $unknown = $true; continue }
        try {
            if ($t.Mode -eq 'old') {
                $cut = Convert-ToUtcTime ([datetime]$t.Cutoff)
                $usedNative = $false
                try {
                    $st = [MultiCleanNative]::ScanOldFiles([string]$t.Path, $cut)
                    if ($null -ne $st) {
                        $bytes += [int64]$st.Bytes
                        $count += [int]$st.Count
                        $usedNative = $true
                    }
                } catch { $usedNative = $false }
                if (-not $usedNative) {
                    $tree = Get-OldTreeData -Path ([string]$t.Path) -CutoffUtc $cut
                    $bytes += [int64]$tree.Bytes
                    $count += [int]$tree.Count
                    if ($tree.AccessDenied) { $accessDenied = $true; $unknown = $true }
                }
                if (-not (Test-DirectoryListable ([string]$t.Path))) { $accessDenied = $true; $unknown = $true }
            } elseif ($t.Mode -eq 'all') {
                try {
                    $st = [MultiCleanNative]::ScanDirectory([string]$t.Path)
                    if ($null -ne $st) {
                        $bytes += [int64]$st.Bytes
                        $count += [int]$st.Count
                    }
                } catch {
                    if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
                    $unknown = $true
                }
                if (-not (Test-DirectoryListable ([string]$t.Path))) { $accessDenied = $true; $unknown = $true }
            } elseif ($t.Mode -eq 'cachefiles') {
                try {
                    if (Test-Path -LiteralPath $t.Path) {
                        $files = @(Get-ChildItem -LiteralPath $t.Path -File -Force -ErrorAction Stop | Where-Object {
                            ($_.Name -match '^(thumbcache|iconcache)_.*\.db$') -and ($_.LastWriteTimeUtc -lt $t.Cutoff) -and (($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0)
                        })
                        foreach ($f in $files) { $bytes += [int64]$f.Length; $count++ }
                    }
                } catch {
                    if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
                    $unknown = $true
                }
            }
        } catch {
            if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
            $unknown = $true
        }
    }
    return [pscustomobject]@{ Bytes = $bytes; Count = $count; AccessDenied = $accessDenied; Unknown = $unknown }
}

function Clear-Target {
    param($Target)
    $freed = [int64]0
    $ok = 0
    $fail = 0
    $errors = @()
    $accessDenied = $false
    if ($null -eq $Target -or -not $Target.Path) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Errors = @(); AccessDenied = $false }
    }
    $path = [string]$Target.Path
    if (-not (Test-Path -LiteralPath $path)) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Errors = @(); AccessDenied = $false }
    }
    if (Test-PathIsReparse $path) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Errors = @(); AccessDenied = $false; Skipped = 1 }
    }
    if ($Target.Mode -eq 'old') {
        $cut = Convert-ToUtcTime ([datetime]$Target.Cutoff)
        $tree = Get-OldTreeData -Path $path -CutoffUtc $cut
        if ($tree.AccessDenied) {
            $accessDenied = $true
            $fail++
            if ($errors.Count -lt 3) {
                $where = $path
                if ($tree.InaccessiblePath) { $where = $path + ' (' + $tree.InaccessiblePath + ')' }
                $errors += ('Нет доступа к части папки: ' + $where)
            }
        }
        foreach ($f in $tree.Files) {
            $r = Remove-ProtectedItem $f
            $freed += [int64]$r.Bytes
            if ($r.Ok) {
                $c = [int]$r.Count
                if ($c -le 0) { $c = 1 }
                $ok += $c
            } else {
                $fail++
                if ($r.AccessDenied) { $accessDenied = $true }
                if ($errors.Count -lt 3 -and $r.Message) { $errors += ($f.FullName + ': ' + $r.Message) }
            }
            try { [System.Windows.Forms.Application]::DoEvents() } catch {}
        }
        for ($i = $tree.Dirs.Count - 1; $i -ge 0; $i--) {
            try {
                $d = $tree.Dirs[$i]
                if ($d -and $d.FullName) {
                    $dp = [string]$d.FullName
                    if (-not (Test-PathIsReparse $dp)) {
                        if ([System.IO.Directory]::Exists($dp)) { [System.IO.Directory]::Delete($dp, $false) }
                    }
                }
            } catch {}
        }
        return @{ Ok = $ok; Fail = $fail; Bytes = $freed; Errors = @($errors); AccessDenied = $accessDenied }
    }
    $items = @()
    if ($Target.Mode -eq 'all') {
        try {
            $items = @(Get-ChildItem -LiteralPath $path -Force -ErrorAction Stop)
        } catch {
            if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
            $errors += ($path + ': ' + [string]$_.Exception.Message)
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Errors = @($errors); AccessDenied = $accessDenied }
        }
    } elseif ($Target.Mode -eq 'cachefiles') {
        $cut = Convert-ToUtcTime ([datetime]$Target.Cutoff)
        try {
            $items = @(Get-ChildItem -LiteralPath $path -File -Force -ErrorAction Stop | Where-Object {
                ($_.Name -match '^(thumbcache|iconcache)_.*\.db$') -and ($_.LastWriteTimeUtc -lt $cut) -and (($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0)
            })
        } catch {
            if (Test-AccessDeniedException $_.Exception) { $accessDenied = $true }
            $errors += ($path + ': ' + [string]$_.Exception.Message)
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Errors = @($errors); AccessDenied = $accessDenied }
        }
    }
    foreach ($i in $items) {
        $r = Remove-ProtectedItem $i
        $freed += [int64]$r.Bytes
        if ($r.Ok) {
            $c = [int]$r.Count
            if ($c -le 0) { $c = 1 }
            $ok += $c
        } else {
            $fail++
            if ($r.AccessDenied) { $accessDenied = $true }
            if ($errors.Count -lt 3 -and $r.Message) { $errors += ($i.FullName + ': ' + $r.Message) }
        }
        try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed; Errors = @($errors); AccessDenied = $accessDenied }
}

function Clear-Category {
    param($Def)
    if ($Def.Kind -eq 'recycle') {
        $before = Get-RecycleInfo
        if ($before.Error) {
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Empty = $false; Error = [string]$before.Error }
        }
        if ($before.Count -eq 0) {
            return @{ Ok = 0; Fail = 0; Bytes = [int64]0; Empty = $true }
        }
        $cmd = Get-Command -Name 'Clear-RecycleBin' -ErrorAction SilentlyContinue
        if (-not $cmd) {
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Empty = $false; Error = 'Очистка корзины недоступна: командлет Clear-RecycleBin не найден в системе.' }
        }
        $clearOk = $false
        $clearErr = ''
        try {
            Clear-RecycleBin -Force -Confirm:$false -ErrorAction Stop
            $clearOk = $true
        } catch {
            $clearErr = [string]$_.Exception.Message
            if (-not $clearErr) { $clearErr = 'Не удалось очистить корзину.' }
        }
        Start-Sleep -Milliseconds 100
        $after = Get-RecycleInfo
        if ($after.Error) {
            if ($clearOk) {
                return @{ Ok = [int]$before.Count; Fail = 0; Bytes = [int64]$before.Bytes; Empty = $false }
            }
            return @{ Ok = 0; Fail = 1; Bytes = [int64]0; Empty = $false; Error = $clearErr }
        }
        $removedCount = [int]$before.Count - [int]$after.Count
        if ($removedCount -lt 0) { $removedCount = 0 }
        $removedBytes = [int64]$before.Bytes - [int64]$after.Bytes
        if ($removedBytes -lt 0) { $removedBytes = [int64]0 }
        if ($clearOk -and $after.Count -eq 0) {
            return @{ Ok = [int]$before.Count; Fail = 0; Bytes = [int64]$before.Bytes; Empty = $false }
        }
        if ($clearOk) {
            return @{ Ok = $removedCount; Fail = [int]$after.Count; Bytes = $removedBytes; Empty = $false; Error = 'Часть элементов корзины не удалось удалить (возможно, они используются другой программой).' }
        }
        return @{ Ok = $removedCount; Fail = 1; Bytes = $removedBytes; Empty = $false; Error = $clearErr }
    }
    $ok = 0
    $fail = 0
    $freed = [int64]0
    $errors = @()
    $accessDenied = $false
    foreach ($t in (Get-CategoryTargets $Def)) {
        $r = Clear-Target $t
        $ok += [int]$r.Ok
        $fail += [int]$r.Fail
        $freed += [int64]$r.Bytes
        if ($r.ContainsKey('AccessDenied') -and $r.AccessDenied) { $accessDenied = $true }
        if ($r.Errors) {
            foreach ($e in $r.Errors) {
                if ($errors.Count -lt 3) { $errors += [string]$e }
            }
        }
    }
    $res = @{ Ok = $ok; Fail = $fail; Bytes = $freed; Empty = $false }
    if ($accessDenied) { $res.AccessDenied = $true }
    if ($errors.Count -gt 0) { $res.Error = ($errors -join '; ') }
    return $res
}

function Clear-OldInDir {
    param([string]$Path, [datetime]$Cutoff)
    $freed = [int64]0
    $ok = 0
    $fail = 0
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0 }
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0 }
    }
    if (Test-PathIsReparse $Path) {
        return @{ Ok = 0; Fail = 0; Bytes = [int64]0 }
    }
    $cut = Convert-ToUtcTime $Cutoff
    $tree = Get-OldTreeData -Path $Path -CutoffUtc $cut
    foreach ($f in $tree.Files) {
        $r = Remove-ProtectedItem $f
        $freed += [int64]$r.Bytes
        if ($r.Ok) {
            $c = [int]$r.Count
            if ($c -le 0) { $c = 1 }
            $ok += $c
        } else { $fail++ }
        try { [System.Windows.Forms.Application]::DoEvents() } catch {}
    }
    for ($i = $tree.Dirs.Count - 1; $i -ge 0; $i--) {
        try {
            $d = $tree.Dirs[$i]
            if ($d -and $d.FullName) {
                $dp = [string]$d.FullName
                if (-not (Test-PathIsReparse $dp)) {
                    if ([System.IO.Directory]::Exists($dp)) { [System.IO.Directory]::Delete($dp, $false) }
                }
            }
        } catch {}
    }
    $res = @{ Ok = $ok; Fail = $fail; Bytes = $freed }
    if ($tree.AccessDenied) { $res.AccessDenied = $true }
    return $res
}

function Get-WindowsOldBytes {
    try {
        if (Test-PathIsReparse 'C:\Windows.old') { return [int64]0 }
        if (Test-Path -LiteralPath 'C:\Windows.old') { return [int64]([MultiCleanNative]::ScanDirectory('C:\Windows.old').Bytes) }
    } catch {}
    return [int64]0
}

function Enter-HistoryMutex {
    try {
        $m = New-Object System.Threading.Mutex -ArgumentList $false, 'Local\MultiCleanHistory'
        $acquired = $false
        try { $acquired = $m.WaitOne(2000) }
        catch [System.Threading.AbandonedMutexException] { $acquired = $true }
        if ($acquired) { return $m }
        try { $m.Dispose() } catch {}
        return $null
    } catch { return $null }
}

function Exit-HistoryMutex {
    param($Mutex)
    if ($null -ne $Mutex) {
        try { $Mutex.ReleaseMutex() } catch {}
        try { $Mutex.Dispose() } catch {}
    }
}

function Read-HistoryLines {
    $result = New-Object 'System.Collections.Generic.List[string]'
    try {
        if (Test-Path -LiteralPath $script:HistoryPath) {
            $raw = [System.IO.File]::ReadAllLines($script:HistoryPath, [System.Text.Encoding]::UTF8)
            foreach ($line in $raw) {
                if ($null -ne $line -and $line.Trim() -ne '') { $result.Add($line) }
            }
        }
    } catch {}
    $arr = [string[]]$result.ToArray()
    return $arr
}

function Write-HistoryLines {
    param([string[]]$Lines)
    $dir = Split-Path -Path $script:HistoryPath -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $utf8 = New-Object System.Text.UTF8Encoding -ArgumentList $false
    if ($null -eq $Lines) { $Lines = [string[]]@() }
    $tmp = $script:HistoryPath + '.tmp.' + $PID
    try {
        [System.IO.File]::WriteAllLines($tmp, $Lines, $utf8)
        if (Test-Path -LiteralPath $script:HistoryPath) {
            try { [System.IO.File]::Replace($tmp, $script:HistoryPath, $null) }
            catch {
                [System.IO.File]::Copy($tmp, $script:HistoryPath, $true)
                try { [System.IO.File]::Delete($tmp) } catch {}
            }
        } else {
            [System.IO.File]::Move($tmp, $script:HistoryPath)
        }
    } catch {
        try { if (Test-Path -LiteralPath $tmp) { [System.IO.File]::Delete($tmp) } } catch {}
        throw
    }
}

function Add-HistoryEntry {
    param([string]$Action, [int64]$Freed, [int]$Ok, [int]$Fail, [string]$Details = '')
    $m = Enter-HistoryMutex
    try {
        $now = Get-Date
        $entry = [ordered]@{
            time = $now.ToString('yyyy-MM-dd HH:mm:ss')
            timeUtc = $now.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            timeWithOffset = $now.ToString('yyyy-MM-ddTHH:mm:sszzz')
            action = $Action
            freed = $Freed
            ok = $Ok
            fail = $Fail
            details = $Details
        }
        $json = $entry | ConvertTo-Json -Compress
        $lines = @(Read-HistoryLines)
        $lines += [string]$json
        if ($lines.Count -gt $script:HistoryMaxEntries) {
            $start = $lines.Count - $script:HistoryMaxEntries
            $lines = @($lines[$start..($lines.Count - 1)])
        }
        Write-HistoryLines -Lines ([string[]]$lines)
    } catch {} finally { Exit-HistoryMutex $m }
}

function Get-HistoryEntries {
    $parsed = New-Object 'System.Collections.Generic.List[object]'
    $m = Enter-HistoryMutex
    try {
        $lines = @(Read-HistoryLines)
        foreach ($line in $lines) {
            if ($null -eq $line -or $line.Trim() -eq '') { continue }
            try {
                $obj = $line | ConvertFrom-Json
                if ($null -ne $obj) { $parsed.Add($obj) }
            } catch {}
        }
    } catch {} finally { Exit-HistoryMutex $m }
    $arr = $parsed.ToArray()
    if ($arr.Count -gt $script:HistoryMaxEntries) {
        $start = $arr.Count - $script:HistoryMaxEntries
        $arr = @($arr[$start..($arr.Count - 1)])
    }
    return $arr
}

function Clear-HistoryFile {
    $m = Enter-HistoryMutex
    try {
        if (Test-Path -LiteralPath $script:HistoryPath) { Remove-Item -LiteralPath $script:HistoryPath -Force -ErrorAction Stop }
    } catch {} finally { Exit-HistoryMutex $m }
}

function Get-PowerPlans {
    $list = @()
    try {
        $out = & powercfg /list 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $out) { return @() }
        foreach ($line in @($out)) {
            $s = [string]$line
            if ($s -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
                $guid = $Matches[1].ToLowerInvariant()
                $name = ''
                if ($s -match '\(([^()]*)\)') { $name = $Matches[1].Trim() }
                $active = ($s.TrimEnd() -match '\*\s*$')
                $list += [pscustomobject]@{ Guid = $guid; Name = $name; Active = $active }
            }
        }
    } catch {}
    return @($list)
}

function Get-ActivePowerPlan {
    try {
        $out = & powercfg /getactivescheme 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            $s = ($out | Out-String).Trim()
            if ($s -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s*(?:\((.*)\))?') {
                $guid = $Matches[1]
                $name = ''
                if ($Matches.ContainsKey(2) -and $Matches[2]) { $name = $Matches[2].Trim().TrimEnd('*').Trim() }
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
    if ([string]::IsNullOrWhiteSpace($Guid)) {
        return @{ Ok = $false; Message = 'Не указан идентификатор схемы питания.' }
    }
    $g = $Guid.Trim().Trim([char[]]'{}').ToLowerInvariant()
    $plans = @(Get-PowerPlans)
    if ($plans.Count -gt 0) {
        $found = $null
        foreach ($p in $plans) {
            if ($p.Guid -eq $g) { $found = $p; break }
        }
        if ($null -eq $found) {
            $msg = 'Схема питания с указанным идентификатором не найдена в системе.'
            if ($g -eq $script:PowerPlanHigh) { $msg = 'Схема питания «Высокая производительность» не найдена в системе. Возможно, она скрыта или недоступна на этом компьютере.' }
            elseif ($g -eq $script:PowerPlanBalanced) { $msg = 'Схема питания «Сбалансированная» не найдена в системе.' }
            return @{ Ok = $false; Message = $msg; NotFound = $true }
        }
    }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & powercfg /setactive $g 2>&1
        $code = $LASTEXITCODE
        $text = (($out | Out-String).Trim())
        if ($code -ne 0) {
            if (-not $text) { $text = 'powercfg завершился с кодом ' + $code + '.' }
            return @{ Ok = $false; Message = $text }
        }
        $active = Get-ActivePowerPlan
        if ($active.Guid -and ($active.Guid.ToLowerInvariant() -ne $g)) {
            return @{ Ok = $false; Message = 'План питания не изменился: активной осталась другая схема.' }
        }
        return @{ Ok = $true; Message = '' }
    } catch {
        return @{ Ok = $false; Message = [string]$_.Exception.Message }
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Invoke-RamTrim {
    $before = Get-MemoryInfo
    [int]$trimmed = 0
    [long]$reportedFreed = 0
    $trimOk = $false
    try {
        $reportedFreed = [MultiCleanNative]::TrimWorkingSets([ref]$trimmed)
        $trimOk = $true
    } catch {}
    Start-Sleep -Milliseconds 250
    $after = Get-MemoryInfo
    $freed = [int64]$reportedFreed
    if ($freed -lt 0) { $freed = 0 }
    if (-not $trimOk) {
        $freedByMem = [int64](($before.Used - $after.Used) * 1GB)
        if ($freedByMem -lt 0) { $freedByMem = 0 }
        $freed = $freedByMem
    }
    return [pscustomobject]@{ Trimmed = $trimmed; FreedBytes = [int64]$freed; Before = $before.Used; After = $after.Used }
}
