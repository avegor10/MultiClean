
function Remove-ItemCounted($Item) {
    $size = [int64]0
    try { $size = Get-ItemBytes $Item } catch {}
    try {
        Remove-Item -LiteralPath $Item.FullName -Recurse -Force -ErrorAction Stop
        return [pscustomobject]@{ Ok = $true; Bytes = $size }
    } catch { return [pscustomobject]@{ Ok = $false; Bytes = 0 } }
}

function Clear-OldInDir {
    param([string]$Path, [datetime]$Cutoff)
    $items = @()
    if (Test-Path -LiteralPath $Path) { $items = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $Cutoff }) }
    $freed = [int64]0; $ok = 0; $fail = 0
    foreach ($i in $items) {
        $r = Remove-ItemCounted $i
        if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
        [System.Windows.Forms.Application]::DoEvents()
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Clear-ShaderCache {
    $paths = @((Join-Path $env:LOCALAPPDATA 'D3DSCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'), (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache'))
    $freed = [int64]0; $ok = 0; $fail = 0
    foreach ($p in $paths) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $items = @(Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue)
        foreach ($i in $items) {
            $r = Remove-ItemCounted $i
            if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
            [System.Windows.Forms.Application]::DoEvents()
        }
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Clear-WuCache {
    $p = 'C:\Windows\SoftwareDistribution\Download'
    $freed = [int64]0; $ok = 0; $fail = 0
    if (Test-Path -LiteralPath $p) {
        $items = @(Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue)
        foreach ($i in $items) {
            $r = Remove-ItemCounted $i
            if ($r.Ok) { $ok++; $freed += $r.Bytes } else { $fail++ }
            [System.Windows.Forms.Application]::DoEvents()
        }
    }
    return @{ Ok = $ok; Fail = $fail; Bytes = $freed }
}

function Write-Log {
    param([string]$Message, [string]$Kind = 'info')
    if (-not $script:TxtLog) { return }
    $col = switch ($Kind) {
        'ok'   { [System.Drawing.Color]::FromArgb(110, 231, 183) }
        'warn' { [System.Drawing.Color]::FromArgb(252, 211, 77) }
        'err'  { [System.Drawing.Color]::FromArgb(248, 113, 113) }
        'head' { [System.Drawing.Color]::FromArgb(125, 211, 252) }
        default { [System.Drawing.Color]::FromArgb(184, 199, 220) }
    }
    $script:TxtLog.SelectionStart = $script:TxtLog.TextLength
    $script:TxtLog.SelectionLength = 0
    $script:TxtLog.SelectionColor = $col
    $script:TxtLog.AppendText(("[{0}] {1}`r`n" -f (Get-Date -Format 'HH:mm:ss'), $Message))
    $script:TxtLog.ScrollToCaret()
}
