$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$src = Join-Path $root 'src'
$order = @('part1.ps1', 'part2.ps1', 'part2b.ps1', 'part3.ps1', 'part4.ps1', 'part5.ps1')
$chunks = @()
foreach ($name in $order) {
    $path = Join-Path $src $name
    $chunks += "`n# ===== $name =====`n"
    $chunks += (Get-Content -LiteralPath $path -Raw -Encoding UTF8)
}
$out = Join-Path $root 'MultiClean.ps1'
[IO.File]::WriteAllText($out, ($chunks -join "`n"), [Text.UTF8Encoding]::new($true))
Write-Host "Built: $out"
