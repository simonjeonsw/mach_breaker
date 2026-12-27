# Run from the working tree, independent of the current terminal directory.
$ErrorActionPreference = 'Stop'
$rojo = Join-Path $HOME '.rokit\bin\rojo.exe'
if (-not (Test-Path -LiteralPath $rojo)) {
    $rojo = (Get-Command rojo -CommandType Application -ErrorAction Stop).Source
}
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    Write-Host 'Studio > Rojo > localhost:34872 > Connect. Review changes before syncing.'
    & $rojo serve default.project.json --address 127.0.0.1 --port 34872
    if ($LASTEXITCODE -ne 0) { throw "Rojo exited with code $LASTEXITCODE" }
} finally {
    Pop-Location
}
