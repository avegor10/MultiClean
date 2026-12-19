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

$arguments = @(
    '/nologo',
    '/target:winexe',
    '/optimize+',
    '/r:System.dll',
    '/r:System.Core.dll',
    '/r:System.Drawing.dll',
    '/r:System.Windows.Forms.dll',
    ('/resource:{0},MultiClean.ps1' -f $script),
    ('/out:{0}' -f $out)
)
if (Test-Path -LiteralPath $icon) {
    $arguments += ('/win32icon:{0}' -f $icon)
}
$arguments += $launcher

& $csc @arguments
if ($LASTEXITCODE -ne 0) {
    throw ('csc.exe failed with exit code ' + $LASTEXITCODE)
}

Write-Host ('Built: ' + $out)
