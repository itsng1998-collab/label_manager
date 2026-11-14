#Requires -Version 5.1
Set-StrictMode -Version Latest

function Get-WindowsOdbcPackages {
    param([Parameter(Mandatory = $true)][string]$ProjectRoot)

    $iss = Get-Content -LiteralPath (Join-Path $ProjectRoot 'inno_setup_installer.iss') -Raw
    foreach ($architecture in @('X64', 'Arm64')) {
        $urlPattern = '(?m)^#define Odbc' + $architecture + 'Url "(https://download\.microsoft\.com/[^"]+)"\r?$'
        $hashPattern = '(?m)^#define Odbc' + $architecture + 'SHA256 "([A-Fa-f0-9]{64})"\r?$'
        if ($iss -notmatch $urlPattern) { throw "Missing pinned Microsoft ODBC $architecture URL in ISS." }
        $uri = $Matches[1]
        if ($iss -notmatch $hashPattern) { throw "Missing pinned Microsoft ODBC $architecture SHA256 in ISS." }
        [pscustomobject]@{
            Name = "msodbcsql18_$($architecture.ToLowerInvariant()).msi"
            Uri = $uri
            SHA256 = $Matches[1]
        }
    }
}

function Ensure-WindowsInstallerPrerequisites {
    param([Parameter(Mandatory = $true)][string]$ProjectRoot)

    $cache = Join-Path $ProjectRoot '.tmp\installer_prerequisites'
    [void](New-Item -ItemType Directory -Path $cache -Force)
    foreach ($package in @(Get-WindowsOdbcPackages -ProjectRoot $ProjectRoot)) {
        $path = Join-Path $cache $package.Name
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $package.SHA256) {
                throw "Cached ODBC installer SHA256 mismatch: $path. Remove the invalid file and retry."
            }
        } else {
            $download = "$path.$([guid]::NewGuid()).download"
            $protocol = [Net.ServicePointManager]::SecurityProtocol
            try {
                Write-Host "[INFO] Downloading official ODBC installer: $($package.Uri)"
                [Net.ServicePointManager]::SecurityProtocol = $protocol -bor [Net.SecurityProtocolType]::Tls12
                Invoke-WebRequest -Uri $package.Uri -OutFile $download -UseBasicParsing -TimeoutSec 120
                if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $package.SHA256) {
                    throw "Downloaded ODBC installer SHA256 mismatch: $($package.Name)"
                }
                [System.IO.File]::Move($download, $path)
            } finally {
                [Net.ServicePointManager]::SecurityProtocol = $protocol
                if (Test-Path -LiteralPath $download) { Remove-Item -LiteralPath $download -Force }
            }
        }
        Write-Host "[OK] Verified bundled ODBC installer: $path"
    }
}
