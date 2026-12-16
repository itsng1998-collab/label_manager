#Requires -Version 5.1
[CmdletBinding()]
param([string]$IsccPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$shell = (Get-Process -Id $PID).Path
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("label_release_test_" + [guid]::NewGuid())
$utf8 = New-Object System.Text.UTF8Encoding($false)
$passed = 0

function Assert-Test {
    param([bool]$Condition, [string]$Name)
    if (-not $Condition) { throw "FAIL: $Name" }
    $script:passed++
    Write-Host "PASS: $Name"
}

function Invoke-Packaging {
    param([string]$Mode = 'ok', [switch]$NoZip)
    $ErrorActionPreference = 'Continue'
    $env:LABEL_MANAGER_TEST_ISCC = $Mode
    $arguments = @('-NoProfile', '-File', (Join-Path $temp 'inno_setup_installer.ps1'),
        '-IsccPath', (Join-Path $temp 'mock_iscc.ps1'))
    if ($NoZip) { $arguments += '-NoZip' }
    $output = & $shell @arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $output }
}

try {
    [void](New-Item (Join-Path $temp 'tools') -ItemType Directory -Force)
    foreach ($relative in @('build_windows.ps1', 'build_android.ps1', 'inno_setup_installer.ps1',
        'inno_setup_installer.iss', 'tools\windows_release.ps1', 'tools\inno_setup_tools.ps1',
        'tools\installer_prerequisites.ps1', 'tools\build_environment.ps1')) {
        Copy-Item (Join-Path $projectRoot $relative) (Join-Path $temp $relative)
    }
    $prerequisites = Join-Path $temp '.tmp\installer_prerequisites'
    [void](New-Item $prerequisites -ItemType Directory -Force)
    foreach ($architecture in @('x64', 'arm64')) {
        [System.IO.File]::WriteAllText((Join-Path $prerequisites "msodbcsql18_$architecture.msi"), 'ODBC fixture', $utf8)
    }
    $fixtureHash = (Get-FileHash (Join-Path $prerequisites 'msodbcsql18_x64.msi') -Algorithm SHA256).Hash
    $fixtureIss = Join-Path $temp 'inno_setup_installer.iss'
    $iss = Get-Content -LiteralPath $fixtureIss -Raw -Encoding UTF8
    $iss = $iss -replace '(?m)(^#define Odbc(?:X64|Arm64)SHA256 )"[^"]+"', ('$1"' + $fixtureHash + '"')
    [System.IO.File]::WriteAllText($fixtureIss, $iss, $utf8)
    . (Join-Path $temp 'tools\windows_release.ps1')
    [System.IO.File]::WriteAllText((Join-Path $temp 'pubspec.yaml'), "name: release_test`nversion: 1.2.3`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $temp 'version.txt'), '1.2.3', $utf8)
    $release = Join-Path $temp 'build\windows\x64\runner\Release'
    [void](New-Item (Join-Path $release 'data\flutter_assets') -ItemType Directory -Force)
    foreach ($relative in @('flutter_windows.dll', 'godex_font_helper.exe', 'data\icudtl.dat',
        'data\app.so', 'data\flutter_assets\AssetManifest.bin', 'vcruntime140.dll',
        'vcruntime140_1.dll', 'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll')) {
        [System.IO.File]::WriteAllText((Join-Path $release $relative), 'fixture', $utf8)
    }
    $source = Join-Path $temp 'fixture.cs'
    [System.IO.File]::WriteAllText($source, '[assembly:System.Reflection.AssemblyFileVersion("1.2.3.0")] class Fixture { static void Main() {} }', $utf8)
    & "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" /nologo /target:winexe /platform:x64 "/out:$release\label_manager.exe" $source
    if ($LASTEXITCODE -ne 0) { throw 'Fixture compilation failed.' }
    Assert-WindowsReleaseBundle -ReleaseDir $release -Version '1.2.3'
    Assert-Test ((Get-WindowsReleaseVersion -ProjectRoot $temp) -eq '1.2.3') 'valid x64 bundle and version'
    try { Assert-WindowsReleaseBundle -ReleaseDir $release -Version '1.2.4'; throw 'accepted mismatch' }
    catch { Assert-Test ($_.Exception.Message -like 'Release EXE version mismatch:*') 'EXE version mismatch rejected' }
    $exe = Join-Path $release 'label_manager.exe'
    $bytes = [System.IO.File]::ReadAllBytes($exe)
    $invalidBytes = $bytes.Clone()
    $peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
    $invalidBytes[$peOffset + 4] = 0x4C
    $invalidBytes[$peOffset + 5] = 0x01
    [System.IO.File]::WriteAllBytes($exe, $invalidBytes)
    try { Assert-WindowsReleaseBundle -ReleaseDir $release -Version '1.2.3'; throw 'accepted x86' }
    catch { Assert-Test ($_.Exception.Message -like 'Release EXE must be Windows x64*') 'x86 bundle rejected' }
    [System.IO.File]::WriteAllBytes($exe, $bytes)

    [System.IO.File]::WriteAllText((Join-Path $temp 'mock_iscc.ps1'), @'
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$CompilerArgs)
$out = ($CompilerArgs | Where-Object { $_.StartsWith('/O') }).Substring(2)
$name = ($CompilerArgs | Where-Object { $_.StartsWith('/F') }).Substring(2)
Write-Output "mock compiler version=1.2.3 mode=$env:LABEL_MANAGER_TEST_ISCC"
if ($env:LABEL_MANAGER_TEST_ISCC -eq 'fail') { $global:LASTEXITCODE = 7; return }
if ($env:LABEL_MANAGER_TEST_ISCC -ne 'missing') {
    [System.IO.File]::WriteAllText((Join-Path $out "$name.exe"), 'installer fixture')
}
$global:LASTEXITCODE = 0
'@, $utf8)
    [System.IO.File]::WriteAllText((Join-Path $temp 'version.txt'), '1.0.0', $utf8)
    $result = Invoke-Packaging
    Assert-Test ($result.Code -ne 0 -and $result.Output -match 'Version mismatch') 'stale version.txt rejected'
    [System.IO.File]::WriteAllText((Join-Path $temp 'version.txt'), '1.2.3', $utf8)
    $runtimePath = Join-Path $release 'msvcp140.dll'
    Remove-Item $runtimePath
    $result = Invoke-Packaging
    Assert-Test ($result.Code -ne 0 -and $result.Output -match 'Release file missing') 'missing CRT rejected before packaging'
    [System.IO.File]::WriteAllText($runtimePath, 'fixture', $utf8)
    $odbcPath = Join-Path $prerequisites 'msodbcsql18_x64.msi'
    [System.IO.File]::WriteAllText($odbcPath, 'invalid ODBC fixture', $utf8)
    $result = Invoke-Packaging
    Assert-Test ($result.Code -ne 0 -and $result.Output -match 'Cached ODBC installer SHA256 mismatch') 'invalid cached ODBC package stops packaging'
    [System.IO.File]::WriteAllText($odbcPath, 'ODBC fixture', $utf8)

    $result = Invoke-Packaging
    Assert-Test ($result.Code -eq 0) "packaging success ($($result.Output.Trim()))"
    $out = Join-Path $temp 'installer'
    $zip = Join-Path $out 'Setup_LabelManager_v1.2.3.zip'
    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash
    Assert-Test ((Get-Content "$zip.sha256" -Raw).StartsWith($hash)) 'SHA256 retained and matches ZIP'
    Assert-Test (@(Get-ChildItem $out -Filter '*.log').Count -gt 0) 'compiler logs retained'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
    try { Assert-Test ($archive.Entries.Count -eq 1 -and $archive.Entries[0].Name -eq 'Setup_LabelManager_v1.2.3.exe') 'ZIP contains only expected installer' }
    finally { $archive.Dispose() }

    $result = Invoke-Packaging -Mode missing
    Assert-Test ($result.Code -ne 0 -and $result.Output -match 'Expected compiled EXE not found') 'old installer cannot substitute for missing output'
    $result = Invoke-Packaging -Mode fail
    Assert-Test ($result.Code -ne 0 -and $result.Output -match 'compilation failed') 'compiler failure propagates'
    Remove-Item $zip, "$zip.sha256"
    $result = Invoke-Packaging -NoZip
    Assert-Test ($result.Code -eq 0 -and -not (Test-Path $zip)) 'NoZip creates EXE only'

    $iss = Get-Content (Join-Path $temp 'inno_setup_installer.iss') -Raw -Encoding UTF8
    Assert-Test ($iss -match '(?m)^AppId=\{\{A1B2C3D4-E5F6-47A8-9ABC-0123456789AB\}\r?$' -and
        $iss -match 'ArchitecturesAllowed=x64compatible' -and $iss -notmatch 'Flags:.*external') 'ISS stable AppId, architecture and embedded runtime'
    . (Join-Path $projectRoot 'tools\inno_setup_tools.ps1')
    $IsccPath = Find-Iscc -UserProvided $IsccPath
    if (-not $IsccPath) { throw 'Existing Inno Setup 7 or 6.3+ required for ISS validation; tests do not install tools.' }
    $compileOutput = & $IsccPath /Q /O- '/DAppVersion=1.2.3' (Join-Path $temp 'inno_setup_installer.iss') 2>&1 | Out-String
    Assert-Test ($LASTEXITCODE -eq 0) "real ISCC validates ISS ($($compileOutput.Trim()))"
    Remove-Item -LiteralPath $odbcPath
    try {
        $ErrorActionPreference = 'Continue'
        $compileOutput = & $IsccPath /Q /O- '/DAppVersion=1.2.3' $fixtureIss 2>&1 |
            ForEach-Object { $_.ToString() } | Out-String
        $compileExitCode = $LASTEXITCODE
    } finally { $ErrorActionPreference = 'Stop' }
    Assert-Test ($compileExitCode -ne 0 -and $compileOutput -match 'bundled\s+Microsoft\s+ODBC\s+installers') "direct ISS compilation rejects missing ODBC package (exit=$compileExitCode output=$($compileOutput.Trim()))"
    & {
        . (Join-Path $projectRoot 'tools\installer_prerequisites.ps1')
        $script:odbcDownloadCalls = 0
        function Invoke-WebRequest {
            param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec)
            $script:odbcDownloadCalls++
            if ($Uri -notlike 'https://download.microsoft.com/*') { throw 'Unexpected prerequisite source.' }
            [System.IO.File]::WriteAllText($OutFile, 'invalid ODBC fixture', $utf8)
        }
        try { Ensure-WindowsInstallerPrerequisites -ProjectRoot $temp; throw 'accepted invalid ODBC download' }
        catch { Assert-Test ($_.Exception.Message -like 'Downloaded ODBC installer SHA256 mismatch:*') 'invalid downloaded ODBC package is rejected' }
        Assert-Test (-not (Test-Path -LiteralPath $odbcPath) -and
            @(Get-ChildItem -LiteralPath $prerequisites -Filter '*.download').Count -eq 0) 'failed ODBC download leaves no usable package or partial file'
        function Invoke-WebRequest {
            param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec)
            $script:odbcDownloadCalls++
            [System.IO.File]::WriteAllText($OutFile, 'ODBC fixture', $utf8)
        }
        Ensure-WindowsInstallerPrerequisites -ProjectRoot $temp
        Assert-Test ((Get-FileHash $odbcPath -Algorithm SHA256).Hash -eq $fixtureHash) 'missing ODBC package is downloaded and verified'
        $before = $script:odbcDownloadCalls
        Ensure-WindowsInstallerPrerequisites -ProjectRoot $temp
        Assert-Test ($script:odbcDownloadCalls -eq $before) 'verified offline ODBC packages are reused without network access'
    }
    # Execute production Pascal decisions with native side effects replaced.
    $runtimeCode = $iss.Substring($iss.IndexOf('[Code]') + '[Code]'.Length)
    foreach ($name in @('RegQueryStringValue', 'RegKeyExists', 'FileExists', 'FileSize64', 'ExtractTemporaryFile',
        'GetSHA256OfFile', 'ForceDirectories', 'ShellExec', 'SuppressibleMsgBox', 'WizardSilent', 'IsArm64')) {
        $runtimeCode = $runtimeCode -replace ("\b$name\b"), "Fixture$name"
    }
    $runtimeCode = $runtimeCode -replace '(?s)^\s*var\s+', ''
    $split = $runtimeCode.IndexOf('function RegisteredOdbcDriverExists')
    $fixtureDefines = ([regex]::Matches($iss, '(?m)^#define Odbc(?:X64|Arm64)SHA256 "[^"]+"\r?$') |
        ForEach-Object { $_.Value }) -join "`n"
    $harness = $fixtureDefines + "`n" + @'
[Setup]
AppName=Installer prerequisite decision fixture
AppVersion=1.0
PrivilegesRequired=lowest
CreateAppDir=no
Uninstallable=no
OutputBaseFilename=odbc_fixture
WizardStyle=modern
[Code]
var
  FixtureDriver, FixtureExitCode, FixtureCalls, FixturePromptResult: Integer;
  FixtureDllExists, FixtureExecOk, FixtureRegister, FixtureSilent, FixtureArm, FixtureFailed: Boolean;
  FixtureFontPresent, FixtureFontExecOk, FixtureFontRegister, FixtureDismExists, FixtureLogDirOk: Boolean;
  FixtureFontCalls, FixtureFontExitCode: Integer;
  FixtureFontSize: Int64;
  FixtureHash, FixtureParams, FixtureFontPrompt: String;
'@ + "`n" + $runtimeCode.Substring(0, $split) + @'
procedure CheckFixture(Condition: Boolean; const Description: String);
begin
  if Condition then Log('PASS: ' + Description)
  else begin FixtureFailed := True; Log('FAIL: ' + Description); end;
end;
procedure ResetFixture;
begin
  FixtureDriver := 0; FixtureExitCode := 0; FixtureCalls := 0;
  FixturePromptResult := IDOK; FixtureDllExists := True;
  FixtureExecOk := True; FixtureRegister := True; FixtureSilent := False;
  FixtureArm := False; FixtureHash := '{#OdbcX64SHA256}';
  FixtureFontPresent := True; FixtureFontSize := 1; FixtureDismExists := True;
  FixtureLogDirOk := True;
  FixtureFontExecOk := True; FixtureFontRegister := True;
  FixtureFontCalls := 0; FixtureFontExitCode := 0; FixtureFontPrompt := '';
  PrerequisiteRestartRequired := False;
end;
function FixtureRegKeyExists(Root: Integer; const Key: String): Boolean;
begin
  CheckFixture(Root = HKLM64, '64-bit registry view');
  Result := FixtureDriver = 18;
end;
function FixtureRegQueryStringValue(Root: Integer; const Key, Name: String; var Value: String): Boolean;
begin
  CheckFixture(Root = HKLM64, '64-bit driver registration');
  Result := (FixtureDriver = 18) or
    ((FixtureDriver = 17) and (Pos('18 for SQL Server', Key + Name) = 0));
  if Name = 'Driver' then
  begin
    if Pos('18 for SQL Server', Key) > 0 then Value := 'fixture-driver-18.dll'
    else Value := 'fixture-driver-17.dll';
  end
  else Value := 'Installed';
end;
function FixtureFileExists(const Name: String): Boolean;
begin
  if CompareText(ExtractFileName(Name), 'Dism.exe') = 0 then Result := FixtureDismExists
  else Result := FixtureDllExists or (Pos('fixture-driver-17.dll', Name) > 0);
end;
function FixtureFileSize64(const Name: String; var Size: Int64): Boolean;
begin
  CheckFixture(CompareText(Name, ExpandConstant('{win}\Fonts\gulim.ttc')) = 0,
    'font probe matches application Windows Fonts path');
  Size := FixtureFontSize; Result := FixtureFontPresent;
end;
procedure FixtureExtractTemporaryFile(const Name: String);
begin end;
function FixtureGetSHA256OfFile(const Name: String): String;
begin Result := FixtureHash; end;
function FixtureForceDirectories(const Name: String): Boolean;
begin Result := FixtureLogDirOk; end;
function FixtureWizardSilent: Boolean;
begin Result := FixtureSilent; end;
function FixtureIsArm64: Boolean;
begin Result := FixtureArm; end;
function FixtureSuppressibleMsgBox(const Text: String; Typ: TMsgBoxType; Buttons, DefaultResult: Integer): Integer;
begin
  if Pos('한국어 추가 글꼴', Text) > 0 then FixtureFontPrompt := Text;
  Result := FixturePromptResult;
end;
function FixtureShellExec(const Verb, FileName, Params, WorkingDir: String;
  ShowCmd: Integer; Wait: TExecWait; var Code: Integer): Boolean;
begin
  FixtureCalls := FixtureCalls + 1; FixtureParams := Params;
  CheckFixture((Verb = 'runas') and (Wait = ewWaitUntilTerminated), 'elevation only for prerequisite and wait');
  if CompareText(ExtractFileName(FileName), 'Dism.exe') = 0 then
  begin
    FixtureFontCalls := FixtureFontCalls + 1;
    Result := FixtureFontExecOk; Code := FixtureFontExitCode;
    if Result and FixtureFontRegister and ((Code = 0) or (Code = 3010)) then
    begin FixtureFontPresent := True; FixtureFontSize := 1; end;
  end
  else
  begin
    Result := FixtureExecOk; Code := FixtureExitCode;
    if Result and FixtureRegister and ((Code = 0) or (Code = 3010)) then FixtureDriver := 18;
  end;
end;
'@ + "`n" + $runtimeCode.Substring($split) + @'
function InitializeSetup: Boolean;
var
  Restart: Boolean;
  ErrorText, ArchitecturePath: String;
  NativeArchitecture: AnsiString;
  NativeExitCode: Integer;
begin
  Result := False;
  try
    ArchitecturePath := ExpandConstant('{tmp}\native_tool_arch.txt');
    CheckFixture(ShellExec('', NativeSystemExecutable('cmd.exe'),
      '/d /c echo %PROCESSOR_ARCHITECTURE% > "' + ArchitecturePath + '"',
      '', SW_HIDE, ewWaitUntilTerminated, NativeExitCode), 'native system tool path launches without elevation');
    CheckFixture((NativeExitCode = 0) and LoadStringFromFile(ArchitecturePath, NativeArchitecture) and
      ((Trim(NativeArchitecture) = 'AMD64') or (Trim(NativeArchitecture) = 'ARM64')),
      'system tool path resolves native 64-bit executable');
    ResetFixture; FixtureDriver := 18;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and (FixtureCalls = 0), 'existing Driver 18 reused');
    ResetFixture; FixtureDriver := 17;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and (FixtureCalls = 0), 'existing Driver 17 reused');
    ResetFixture; FixtureDriver := 18; FixtureDllExists := False;
    CheckFixture(not HasCompatibleOdbcDriver, 'broken Driver 18 blocks fallback even with Driver 17');
    ResetFixture;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and (FixtureCalls = 1) and HasCompatibleOdbcDriver and
      (Pos('msodbcsql18_x64.msi', FixtureParams) > 0) and
      (Pos('IACCEPT', FixtureParams) = 0) and (Pos('/norestart', FixtureParams) > 0),
      'missing driver uses bundled x64 MSI and native license wizard');
    ResetFixture; FixtureArm := True;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and (Pos('msodbcsql18_arm64.msi', FixtureParams) > 0), 'ARM64 package selected');
    ResetFixture; FixtureSilent := True;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureCalls = 0), 'missing driver blocks silent install without license bypass');
    ResetFixture; FixturePromptResult := IDCANCEL;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureCalls = 0), 'prerequisite prompt cancellation blocks install');
    ResetFixture; FixtureHash := 'invalid';
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureCalls = 0), 'runtime MSI hash mismatch never executes');
    ResetFixture; FixtureExecOk := False; FixtureExitCode := 1223;
    CheckFixture(PrepareToInstall(Restart) <> '', 'UAC cancellation blocks install');
    ResetFixture; FixtureExitCode := 1602;
    CheckFixture(PrepareToInstall(Restart) <> '', 'MSI cancellation blocks install');
    ResetFixture; FixtureRegister := False;
    CheckFixture(PrepareToInstall(Restart) <> '', 'MSI zero without driver registration is rejected');
    ResetFixture; FixtureExitCode := 3010;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and NeedRestart and not CanLaunchApplication, 'reboot-required suppresses app launch');
    ResetFixture; FixtureExitCode := 3010; FixtureRegister := False; Restart := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and Restart, 'reboot before registration blocks installation until restart');
    ResetFixture; FixtureExitCode := 1641; Restart := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and Restart, 'restart-initiated MSI cannot continue install');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and (FixtureCalls = 1) and (FixtureFontCalls = 1) and
      (Pos('/Online /Add-Capability /CapabilityName:Language.Fonts.Kore~~~und-KORE~0.0.1.0', FixtureParams) > 0) and
      (Pos('/NoRestart', FixtureParams) > 0) and
      (Pos('/LogPath:', FixtureParams) > 0) and (Pos('/LimitAccess', FixtureParams) = 0) and
      (Pos('Windows Update', FixtureFontPrompt) > 0),
      'missing Gulim uses only official font capability with consent and no forced restart');
    ResetFixture; FixtureDriver := 18; FixtureFontSize := 0;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and (FixtureFontCalls = 1), 'empty Gulim file requires font repair');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixtureSilent := True;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureCalls = 0), 'missing Gulim blocks silent installation');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixturePromptResult := IDCANCEL;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureCalls = 0), 'font consent cancellation blocks installation');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixtureDismExists := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureCalls = 0), 'missing native DISM blocks installation');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixtureLogDirOk := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureCalls = 0), 'font log directory failure blocks installation before elevation');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False;
    FixtureFontExecOk := False; FixtureFontExitCode := 1223;
    CheckFixture(PrepareToInstall(Restart) <> '', 'font UAC cancellation blocks installation');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixtureFontExitCode := -2146498529;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (Pos('-2146498529', ErrorText) > 0) and
      (Pos('Windows Update', ErrorText) > 0) and (Pos('korean_fonts_', ErrorText) > 0),
      'font servicing failure reports code, update guidance and persistent log');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixtureFontRegister := False;
    CheckFixture(PrepareToInstall(Restart) <> '', 'DISM zero without actual Gulim file is rejected');
    ResetFixture; FixtureDriver := 18; FixtureFontSize := 0; FixtureFontRegister := False;
    CheckFixture(PrepareToInstall(Restart) <> '', 'DISM zero with empty Gulim file is rejected');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixtureFontExitCode := 3010;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and NeedRestart and not CanLaunchApplication,
      'font restart-required success suppresses app launch');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False;
    FixtureFontExitCode := 3010; FixtureFontRegister := False; Restart := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and Restart, 'font pending restart without file blocks installation');
    ResetFixture; FixtureDriver := 18; FixtureFontPresent := False; FixtureFontExitCode := 1641; Restart := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and Restart, 'font restart-initiated cannot continue installation');
    ResetFixture; FixtureFontPresent := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText = '') and (FixtureCalls = 2) and (FixtureFontCalls = 1) and HasCompatibleOdbcDriver,
      'missing driver and font both installed in order');
    ResetFixture; FixtureFontPresent := False; FixtureExitCode := 1602;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and (FixtureFontCalls = 0), 'ODBC failure does not start font installation');
    ResetFixture; FixtureFontPresent := False; FixtureExitCode := 3010; FixtureFontExitCode := 5; Restart := False;
    ErrorText := PrepareToInstall(Restart);
    CheckFixture((ErrorText <> '') and Restart and NeedRestart and not CanLaunchApplication,
      'font failure preserves earlier ODBC restart requirement');
    if not FixtureFailed then Log('INSTALLER_PREREQUISITE_FIXTURES_OK');
  except
    Log('FIXTURE_EXCEPTION: ' + GetExceptionMessage);
  end;
end;
'@
    $harnessPath = Join-Path $temp 'odbc_fixture.iss'
    [System.IO.File]::WriteAllText($harnessPath, $harness, $utf8)
    $compileOutput = & $IsccPath /Q "/O$temp" $harnessPath 2>&1 | Out-String
    Assert-Test ($LASTEXITCODE -eq 0) "ODBC and font production decision harness compiles ($($compileOutput.Trim()))"
    $runtimeLog = Join-Path $temp 'odbc_fixture.log'
    $fixture = Start-Process -FilePath (Join-Path $temp 'odbc_fixture.exe') -ArgumentList @(
        '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', ('/LOG="{0}"' -f $runtimeLog)) -Wait -PassThru
    $runtimeOutput = Get-Content -LiteralPath $runtimeLog -Raw
    Assert-Test ($fixture.ExitCode -eq 1 -and $runtimeOutput -match 'INSTALLER_PREREQUISITE_FIXTURES_OK' -and
        $runtimeOutput -notmatch 'FAIL:|FIXTURE_EXCEPTION:') "ODBC and font prerequisite decisions pass without app/driver/font installation ($runtimeOutput)"
    Remove-Item (Join-Path $release 'vcruntime140.dll')
    try {
        $ErrorActionPreference = 'Continue'
        $compileOutput = & $IsccPath /Q /O- '/DAppVersion=1.2.3' (Join-Path $temp 'inno_setup_installer.iss') 2>&1 | Out-String
        $compileExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = 'Stop'
    }
    Assert-Test ($compileExitCode -ne 0 -and $compileOutput -match 'bundle the Microsoft C\+\+ x64 runtime') 'direct ISS compilation rejects missing CRT'
    $crtDir = Join-Path $temp 'vs\VC\Redist\MSVC\14.44.35112\x64\Microsoft.VC143.CRT'
    [void](New-Item $crtDir -ItemType Directory -Force)
    foreach ($name in @('vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll')) {
        [System.IO.File]::WriteAllText((Join-Path $crtDir $name), 'runtime fixture', $utf8)
    }
    [System.IO.File]::WriteAllText((Join-Path $temp 'tools\windows_build_tools.ps1'), @'
Set-StrictMode -Version Latest
function Ensure-WindowsBuildTools {
    param([string]$IssPath, [bool]$InstallIfMissing)
    return [pscustomobject]@{ InstallationPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'vs') }
}
'@, $utf8)
    [void](New-Item (Join-Path $temp 'third_party\example') -ItemType Directory -Force)
    [System.IO.File]::WriteAllText((Join-Path $temp 'third_party\example\pubspec.yaml'), 'name: example', $utf8)
    $launcher = Join-Path $temp 'flutter.bat'
    [System.IO.File]::WriteAllText((Join-Path $temp 'tools\build_environment.ps1'), @'
function Initialize-BuildEnvironment {
    param($ProjectRoot, $Target, $Configuration)
    if ($Target -notin @('Windows', 'Android') -or $Configuration -ne 'Release') {
        throw "Unexpected build environment: $Target $Configuration"
    }
    return Join-Path $ProjectRoot 'flutter.bat'
}
'@, $utf8)
    [System.IO.File]::WriteAllText($launcher, "@echo off`r`necho args=%*`r`necho cwd=%CD%`r`nexit /b 0`r`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $temp 'version.txt'), '1.0.0', $utf8)
    $buildOutput = & $shell -NoProfile -File (Join-Path $temp 'build_windows.ps1') 2>&1 | Out-String
    Assert-Test ($LASTEXITCODE -eq 0 -and
        ($buildOutput -split '\r?\n' -match '^args=') -join ',' -eq 'args=build windows --release' -and
        ($buildOutput -split '\r?\n' -match '^cwd=') -join ',' -eq "cwd=$temp") 'root-only x64 Release build'
    Assert-Test ((Get-Content (Join-Path $temp 'version.txt') -Raw) -eq '1.2.3' -and
        (Get-Content (Join-Path $release 'vcruntime140.dll') -Raw) -eq 'runtime fixture') 'successful build copies CRT and updates version.txt'
    $apkDir = Join-Path $temp 'build\app\outputs\flutter-apk'
    [void](New-Item $apkDir -ItemType Directory -Force)
    [System.IO.File]::WriteAllText((Join-Path $apkDir 'app-release.apk'), 'apk fixture', $utf8)
    $buildOutput = & $shell -NoProfile -File (Join-Path $temp 'build_android.ps1') 2>&1 | Out-String
    Assert-Test ($LASTEXITCODE -eq 0 -and
        ($buildOutput -split '\r?\n' -match '^args=') -join ',' -eq 'args=build apk --release --target-platform=android-arm64' -and
        ($buildOutput -split '\r?\n' -match '^cwd=') -join ',' -eq "cwd=$temp" -and
        (Get-Content (Join-Path $temp 'installer\LabelManager.v1.2.3.apk') -Raw) -eq 'apk fixture') "root-only Android ARM64 Release build ($($buildOutput.Trim()))"
    [System.IO.File]::WriteAllText($launcher, "@echo off`r`nexit /b 9`r`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $temp 'version.txt'), '1.0.0', $utf8)
    $buildOutput = & $shell -NoProfile -File (Join-Path $temp 'build_windows.ps1') 2>&1 | Out-String
    Assert-Test ($LASTEXITCODE -eq 9 -and (Get-Content (Join-Path $temp 'version.txt') -Raw) -eq '1.0.0') 'build failure propagates without stamping version'
    & {
        . (Join-Path $projectRoot 'tools\inno_setup_tools.ps1')
        $savedLocal = $env:LOCALAPPDATA
        $savedProgram = $env:ProgramFiles
        $savedProgramX86 = ${env:ProgramFiles(x86)}
        try {
            $env:LOCALAPPDATA = Join-Path $temp 'inno-local'
            $env:ProgramFiles = Join-Path $temp 'inno-program'
            ${env:ProgramFiles(x86)} = Join-Path $temp 'inno-program-x86'
            function Get-Command { param($Name, $ErrorAction) return $null }
            function Install-InnoSetup { throw 'unexpected installation for existing compiler' }
            $locations = @(
                "$env:LOCALAPPDATA\Programs\Inno Setup 7\ISCC.exe",
                "$env:LOCALAPPDATA\Inno Setup 7\ISCC.exe",
                "$env:ProgramFiles\Inno Setup 7\ISCC.exe",
                "${env:ProgramFiles(x86)}\Inno Setup 7\ISCC.exe",
                "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
                "$env:LOCALAPPDATA\Inno Setup 6\ISCC.exe",
                "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
                "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
            )
            foreach ($location in $locations) {
                [void](New-Item (Split-Path -Parent $location) -ItemType Directory -Force)
                [System.IO.File]::WriteAllText($location, 'compiler fixture')
                Assert-Test ((Ensure-InnoSetup) -eq $location) "existing compiler reused without installation: $location"
                Remove-Item -LiteralPath $location
            }
            [System.IO.File]::WriteAllText($locations[0], 'compiler 7 fixture')
            [System.IO.File]::WriteAllText($locations[4], 'compiler 6 fixture')
            Assert-Test ((Ensure-InnoSetup) -eq $locations[0]) 'Inno 7 preferred when both 7 and 6 exist'
            Assert-Test ((Ensure-InnoSetup -UserProvided $locations[4]) -eq $locations[4]) 'explicit Inno 6 path overrides automatic Inno 7 preference'
            Remove-Item -LiteralPath $locations[0], $locations[4]
            function Get-Command { param($Name, $ErrorAction) return [pscustomobject]@{ Source = 'fixture-path-iscc' } }
            Assert-Test ((Ensure-InnoSetup) -eq 'fixture-path-iscc') 'existing compiler from PATH reused'
        } finally {
            $env:LOCALAPPDATA = $savedLocal
            $env:ProgramFiles = $savedProgram
            ${env:ProgramFiles(x86)} = $savedProgramX86
        }
    }
    & {
        . (Join-Path $projectRoot 'tools\inno_setup_tools.ps1')
        $script:installCalls = 0
        function Find-Iscc { param([string]$UserProvided) return 'existing-iscc' }
        function Install-InnoSetup { $script:installCalls++ }
        Assert-Test ((Ensure-InnoSetup) -eq 'existing-iscc' -and $script:installCalls -eq 0) 'existing ISCC skips installation'
        function Find-Iscc { param([string]$UserProvided) if ($script:installCalls -gt 0) { return 'installed-iscc' } }
        Assert-Test ((Ensure-InnoSetup) -eq 'installed-iscc' -and $script:installCalls -eq 1) 'missing ISCC installs once and resumes with detected compiler'
        function Find-Iscc { param([string]$UserProvided) return $null }
        try { Ensure-InnoSetup; throw 'accepted missing compiler' }
        catch { Assert-Test ($_.Exception.Message -like '*ISCC.exe was not found*') 'successful install without compiler is rejected' }
        function Install-InnoSetup { throw 'install failure fixture' }
        try { Ensure-InnoSetup; throw 'accepted install failure' }
        catch { Assert-Test ($_.Exception.Message -eq 'install failure fixture') 'installation failure stops packaging' }
    }
    & {
        . (Join-Path $projectRoot 'tools\inno_setup_tools.ps1')
        try { Ensure-InnoSetup -UserProvided (Join-Path $temp 'missing\ISCC.exe'); throw 'accepted invalid override' }
        catch { Assert-Test ($_.Exception.Message -like 'ISCC.exe not found at user-provided path:*') 'invalid explicit IsccPath does not trigger installation' }
        $script:processCalls = 0
        function Invoke-WebRequest {
            param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec)
            Assert-Test ($Uri -eq 'https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe') 'missing Inno downloads pinned official Inno 7 x64'
            [System.IO.File]::WriteAllText($OutFile, 'installer fixture')
        }
        function Get-FileHash { param($LiteralPath, $Algorithm) return [pscustomobject]@{ Hash = 'WRONG' } }
        function Start-Process { param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru) $script:processCalls++; return [pscustomobject]@{ ExitCode = 0 } }
        try { Install-InnoSetup -InstallDir (Join-Path $temp 'inno'); throw 'accepted invalid hash' }
        catch { Assert-Test ($_.Exception.Message -like '*SHA256 mismatch*' -and $script:processCalls -eq 0) 'download hash mismatch never executes installer' }
        function Get-FileHash { param($LiteralPath, $Algorithm) return [pscustomobject]@{ Hash = '8A5A6711C3766A6E5FB74F280BA0E3551E719CE94538D901FDBD1F8F9920B3F0' } }
        function Start-Process {
            param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru)
            Assert-Test ($Wait -and $PassThru -and $ArgumentList -contains '/CURRENTUSER' -and
                $ArgumentList -contains '/VERYSILENT' -and $ArgumentList -contains '/NORESTART') 'automatic install is silent, current-user and waits for completion'
            Assert-Test ($ArgumentList -contains ('/DIR="{0}"' -f (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 7'))) 'new Inno installs under user Programs Inno Setup 7'
            return [pscustomobject]@{ ExitCode = 0 }
        }
        Install-InnoSetup
        function Start-Process { param($FilePath, $ArgumentList, [switch]$Wait, [switch]$PassThru) return [pscustomobject]@{ ExitCode = 5 } }
        try { Install-InnoSetup -InstallDir (Join-Path $temp 'inno'); throw 'accepted failed installer' }
        catch { Assert-Test ($_.Exception.Message -like '*installation failed. ExitCode=5') 'nonzero installer exit code is rejected' }
    }
    & {
        . (Join-Path $projectRoot 'tools\windows_build_tools.ps1')
        $installation = Ensure-WindowsBuildTools -InstallIfMissing $false
        $cmake = Join-Path $installation.InstallationPath 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
        if (-not (Test-Path -LiteralPath $cmake)) { throw "CMake required for helper build validation: $cmake" }
        $cmakeText = Get-Content (Join-Path $projectRoot 'windows\CMakeLists.txt') -Raw
        $start = $cmakeText.IndexOf('set(GODEX_FONT_HELPER_SOURCE')
        $end = $cmakeText.IndexOf('# Generated plugin build rules')
        Assert-Test ($start -ge 0 -and $end -gt $start) 'production Godex helper CMake rule is available for isolated compilation'
        $nugetRule = [regex]::Match($cmakeText, '(?s)find_program\(NUGET NAMES nuget\s+HINTS "[^"]+"\)')
        Assert-Test $nugetRule.Success 'production CMake searches user NuGet independently of prelaunch PATH'
        $helperSource = Join-Path $temp 'helper source'
        $helperBuild = Join-Path $temp 'helper build'
        [void](New-Item (Join-Path $helperSource 'godex_font_helper') -ItemType Directory -Force)
        $program = Join-Path $helperSource 'godex_font_helper\Program.cs'
        Copy-Item (Join-Path $projectRoot 'windows\godex_font_helper\Program.cs') $program
        $project = @'
cmake_minimum_required(VERSION 3.14)
cmake_policy(VERSION 3.14...3.25)
project(helper_regression LANGUAGES NONE)
set(BINARY_NAME regression_app)
add_custom_target(${BINARY_NAME})
'@
        $project += "`n" + $cmakeText.Substring($start, $end - $start) + "`n" + $nugetRule.Value + "`n"
        $project += 'file(WRITE "${CMAKE_BINARY_DIR}/nuget-path.txt" "${NUGET}")'
        [System.IO.File]::WriteAllText((Join-Path $helperSource 'CMakeLists.txt'), $project, $utf8)
        $local = Join-Path $temp 'helper local'
        $nuget = Join-Path $local 'Programs\NuGet\nuget.exe'
        [void](New-Item (Split-Path -Parent $nuget) -ItemType Directory -Force)
        [System.IO.File]::WriteAllText($nuget, 'NuGet discovery fixture', $utf8)
        $savedLib = $env:LIB
        try {
            $env:LIB = "$temp\missing\atlmfc\lib\x64;lib\um\x64"
            $expectedLib = $env:LIB
            $baseline = & "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" /nologo /target:exe /platform:x86 "/out:$temp\baseline_helper.exe" $program 2>&1 | Out-String
            Assert-Test ($LASTEXITCODE -eq 0 -and $baseline -match 'CS1668') 'unisolated C# compiler reproduces invalid native LIB warning'
            $configure = & $cmake -E env "LOCALAPPDATA=$local" $cmake -S $helperSource -B $helperBuild -G 'Visual Studio 17 2022' -A x64 '-DNUGET=NUGET-NOTFOUND' 2>&1 | Out-String
            Assert-Test ($LASTEXITCODE -eq 0) "isolated production CMake configures ($($configure.Trim()))"
            $foundNuget = Get-Content (Join-Path $helperBuild 'nuget-path.txt') -Raw
            Assert-Test ($foundNuget.Replace('/', '\') -eq $nuget) "separate CMake process finds user NuGet without inheriting task PATH (found=$foundNuget expected=$nuget)"
            $build = & $cmake --build $helperBuild --config Debug --target godex_font_helper 2>&1 | Out-String
            Assert-Test ($LASTEXITCODE -eq 0 -and $build -notmatch 'CS1668') "production Godex helper compiles without native LIB warnings ($($build.Trim()))"
            Assert-Test ($env:LIB -eq $expectedLib) 'helper compile leaves parent native LIB unchanged'
            $helperExe = Join-Path $helperBuild 'godex_font_helper.exe'
            $helperBytes = [System.IO.File]::ReadAllBytes($helperExe)
            $offset = [BitConverter]::ToInt32($helperBytes, 0x3C)
            Assert-Test ([BitConverter]::ToUInt16($helperBytes, $offset + 4) -eq 0x014C) 'Godex helper retains required x86 architecture'
            try {
                $ErrorActionPreference = 'Continue'
                $usage = & $helperExe 2>&1 | Out-String
                $usageCode = $LASTEXITCODE
            } finally { $ErrorActionPreference = 'Stop' }
            Assert-Test ($usageCode -eq 2 -and $usage -match 'usage: godex_font_helper') 'compiled helper preserves argument validation without loading printer components'
            [System.IO.File]::WriteAllText($program, 'invalid C# fixture', $utf8)
            try {
                $ErrorActionPreference = 'Continue'
                $failedBuild = & $cmake --build $helperBuild --config Debug --target godex_font_helper 2>&1 | Out-String
                $failedBuildCode = $LASTEXITCODE
            } finally { $ErrorActionPreference = 'Stop' }
            Assert-Test ($failedBuildCode -ne 0 -and $failedBuild -match 'error') 'C# compile failure still propagates through CMake'
        } finally { $env:LIB = $savedLib }
    }
    Write-Host "SUCCESS: $passed Windows release checks passed."
} finally {
    Remove-Item Env:\LABEL_MANAGER_TEST_ISCC -ErrorAction SilentlyContinue
    if (Test-Path $temp) { Remove-Item $temp -Recurse -Force }
}