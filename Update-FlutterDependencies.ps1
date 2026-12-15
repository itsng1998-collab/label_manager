#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$flutter = (Get-Command flutter -CommandType Application -ErrorAction Stop |
    Select-Object -First 1).Source

function Invoke-FlutterStep {
    param([string[]] $FlutterArguments)

    $step = "flutter $($FlutterArguments -join ' ')"
    Write-Host "== $step =="
    & $flutter @FlutterArguments
    if ($LASTEXITCODE -ne 0) {
        throw "$step failed (exit code $LASTEXITCODE)."
    }
}

Push-Location -LiteralPath $PSScriptRoot
try {
    Invoke-FlutterStep -FlutterArguments @('pub', 'outdated')
    Invoke-FlutterStep -FlutterArguments @('pub', 'upgrade')
    Invoke-FlutterStep -FlutterArguments @('clean')
    Invoke-FlutterStep -FlutterArguments @('pub', 'get')
} finally {
    Pop-Location
}
