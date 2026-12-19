$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$project = Join-Path $root 'MultiClean.csproj'
$dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
if (-not $dotnet) {
    throw 'dotnet SDK not found. Install .NET SDK 8+ or Visual Studio 2022.'
}
& $dotnet.Source build $project -c Release --nologo -v:minimal
if ($LASTEXITCODE -ne 0) {
    throw ('dotnet build failed with exit code ' + $LASTEXITCODE + '.')
}
$dist = Join-Path $root 'dist'
$out = Join-Path $dist 'MultiClean.exe'
if (-not (Test-Path -LiteralPath $out)) {
    throw ('EXE not found after build: ' + $out)
}
foreach ($extra in @('MultiClean.exe.config', 'MultiClean.pdb')) {
    $p = Join-Path $dist $extra
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
}
Write-Host ('Built: ' + $out)
