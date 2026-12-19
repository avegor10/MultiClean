$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

& (Join-Path $root 'build.ps1')

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) {
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
if (-not (Test-Path -LiteralPath $csc)) {
    throw 'csc.exe (.NET Framework 4.x) not found.'
}

$dist = Join-Path $root 'dist'
if (-not (Test-Path -LiteralPath $dist)) {
    New-Item -ItemType Directory -Path $dist -Force | Out-Null
}
$out = Join-Path $dist 'MultiClean.exe'
$script = Join-Path $root 'MultiClean.ps1'
$launcher = Join-Path $root 'launcher\MultiCleanLauncher.cs'
$icon = Join-Path $root 'assets\multiclean.ico'

if (-not (Test-Path -LiteralPath $script)) {
    throw ('Script not found: ' + $script + ' (build.ps1 should have created it).')
}
if (-not (Test-Path -LiteralPath $launcher)) {
    throw ('Launcher source not found: ' + $launcher)
}

$arguments = @(
    '/nologo',
    '/target:winexe',
    '/optimize+',
    '/codepage:65001',
    '/r:System.dll',
    '/r:System.Core.dll',
    '/r:System.Drawing.dll',
    '/r:System.Windows.Forms.dll',
    ('/resource:{0},MultiClean.ps1' -f $script),
    ('/out:{0}' -f $out)
)
$iconValid = $false
if (Test-Path -LiteralPath $icon) {
    try {
        $iconLength = (Get-Item -LiteralPath $icon).Length
        if ($iconLength -gt 0) { $iconValid = $true }
    } catch {
        $iconValid = $false
    }
}
if ($iconValid) {
    $arguments += ('/win32icon:{0}' -f $icon)
} else {
    Write-Host ('Icon not found or empty, building without it: ' + $icon)
}
$arguments += $launcher

& $csc @arguments
if ($LASTEXITCODE -ne 0) {
    throw ('csc.exe failed with exit code ' + $LASTEXITCODE + '. Output: ' + $out)
}

Write-Host ('Built: ' + $out)