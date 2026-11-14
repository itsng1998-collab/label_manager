#define XAppName "Label Manager"
#define EAppName "label_manager.exe"
#define ReleaseDir SourcePath + "build\windows\x64\runner\Release"
#define OdbcX64Url "https://download.microsoft.com/download/208ff6b9-b24e-4dd5-b55b-ee05b450ded7/amd64/1042/msodbcsql.msi"
#define OdbcX64SHA256 "73E35F63C75D73845B66FB3F17AB374684E69697AE4B6717280342B2C0802585"
#define OdbcArm64Url "https://download.microsoft.com/download/8db083fd-07c6-4e44-aa5f-b2d871629536/arm64/1042/msodbcsql.msi"
#define OdbcArm64SHA256 "60174637D4B8D87C9805BAC1FA0342603C1CB9F1031DD6252B2939A39F5808E0"
#define PrerequisiteDir SourcePath + ".tmp\installer_prerequisites"
#if !FileExists(ReleaseDir + "\vcruntime140.dll") || !FileExists(ReleaseDir + "\vcruntime140_1.dll") || !FileExists(ReleaseDir + "\msvcp140.dll")
  #error Run build_windows.ps1 successfully first to bundle the Microsoft C++ x64 runtime.
#endif
#if !FileExists(PrerequisiteDir + "\msodbcsql18_x64.msi") || !FileExists(PrerequisiteDir + "\msodbcsql18_arm64.msi")
  #error Run inno_setup_installer.ps1 first to download and verify the bundled Microsoft ODBC installers.
#endif
#ifdef AppVersion
  #define XAppVersion AppVersion
#else
  #define VerHandle FileOpen("version.txt")
  #define RawVersion FileRead(VerHandle)
  #expr FileClose(VerHandle)
  #undef VerHandle
  #define XAppVersion Trim(RawVersion)
#endif

; 1) 설치 프로그램 기본 정보
[Setup]
; 업데이트 시에도 동일한 AppId 유지
AppId={{A1B2C3D4-E5F6-47A8-9ABC-0123456789AB}
AppName={#XAppName}
AppPublisher=ITS&G Co., Ltd.
AppVersion={#XAppVersion}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0

; 사용자 폴더 강제 (비승격, UAC 불필요)
PrivilegesRequired=lowest
DefaultDirName={localappdata}\{#XAppName}
AlwaysUsePersonalGroup=yes
DefaultGroupName=ITS&G

OutputDir=.\installer
OutputBaseFilename=Setup_LabelManager_v{#XAppVersion}
Compression=lzma
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\{#EAppName}
CloseApplications=yes
RestartApplications=no

; 2) 설치할 파일 지정
[Files]
; 상대경로로 Release 폴더 내 모든 파일을 복사
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
; 빌드 단계에서 Release 폴더에 수집한 Microsoft C++ 런타임도 함께 포함
Source: "{#PrerequisiteDir}\msodbcsql18_x64.msi"; Flags: dontcopy
Source: "{#PrerequisiteDir}\msodbcsql18_arm64.msi"; Flags: dontcopy

; 3) 시작 메뉴 & 바탕화면 바로가기
[Icons]
Name: "{group}\{#XAppName}"; Filename: "{app}\{#EAppName}"
Name: "{userdesktop}\{#XAppName}"; Filename: "{app}\{#EAppName}"

; 4) 설치 완료 후 자동 실행 (선택)
[Run]
Filename: "{app}\{#EAppName}"; \
  Description: "Launch {#XAppName}"; \
  Flags: nowait postinstall skipifsilent; Check: CanLaunchApplication

; 5) 언인스톨러 설정 (Inno Setup이 자동으로 생성)
;    기본으로 [UninstallDelete] 섹션 등이 추가됨

[Code]
var
  PrerequisiteRestartRequired: Boolean;

function RegisteredOdbcDriverExists(const DriverName: String): Boolean;
var
  Status, DriverPath: String;
#if Ver < EncodeVer(7, 0, 0)
  PreviousRedirection: Boolean;
#endif
begin
  Result :=
    RegQueryStringValue(HKLM64, 'SOFTWARE\ODBC\ODBCINST.INI\ODBC Drivers',
      DriverName, Status) and (CompareText(Status, 'Installed') = 0) and
    RegQueryStringValue(HKLM64, 'SOFTWARE\ODBC\ODBCINST.INI\' + DriverName,
      'Driver', DriverPath);
  if not Result then Exit;
#if Ver >= EncodeVer(7, 0, 0)
  Result := FileExists(ApplyPathRedirRulesForCurrentProcess(True, DriverPath));
#else
  PreviousRedirection := EnableFsRedirection(False);
  try
    Result := FileExists(DriverPath);
  finally
    EnableFsRedirection(PreviousRedirection);
  end;
#endif
end;

function HasCompatibleOdbcDriver: Boolean;
begin
  { A broken Driver 18 registration prevents the app's IM002-only fallback. }
  if RegKeyExists(HKLM64, 'SOFTWARE\ODBC\ODBCINST.INI\ODBC Driver 18 for SQL Server') then
    Result := RegisteredOdbcDriverExists('ODBC Driver 18 for SQL Server')
  else
    Result := RegisteredOdbcDriverExists('ODBC Driver 17 for SQL Server');
end;

function CanLaunchApplication: Boolean;
begin
  Result := not PrerequisiteRestartRequired;
end;

function NeedRestart: Boolean;
begin
  Result := PrerequisiteRestartRequired;
end;

function HasKoreanFonts: Boolean;
var
  FontSize: Int64;
begin
  FontSize := 0;
  Result := FileSize64(ExpandConstant('{win}\Fonts\gulim.ttc'), FontSize) and
    (FontSize > 0);
end;

function NativeSystemExecutable(const FileName: String): String;
begin
#if Ver >= EncodeVer(7, 0, 0)
  Result := PathConvertSuperToNormal(ApplyPathRedirRulesForCurrentProcess(True,
    ExpandConstant('{sys}\') + FileName));
#else
  Result := ExpandConstant('{sysnative}\') + FileName;
#endif
end;

function PrepareOdbcDriver(var NeedsRestart: Boolean): String;
var
  PackageName, ExpectedHash, PackagePath, LogDir, LogPath: String;
  ExitCode: Integer;
begin
  Result := '';
  if HasCompatibleOdbcDriver then
  begin
    Log('Compatible 64-bit ODBC driver already registered; skipping installation.');
    Exit;
  end;
  if WizardSilent then
  begin
    Result := '64비트 Microsoft ODBC Driver 18/17이 필요합니다. 일반 설치 모드에서 드라이버의 관리자 승인 및 사용조건 동의를 완료한 뒤 무인 설치를 다시 실행하세요.';
    Exit;
  end;
  if SuppressibleMsgBox(
    '서버 접속에 필요한 64비트 Microsoft ODBC Driver가 없거나 등록이 손상되었습니다.' + #13#10 +
    '동봉한 Microsoft ODBC Driver 18.7.1.1 설치 마법사를 실행합니다.' + #13#10 +
    '관리자 승인 후 Microsoft 사용조건에 동의하고 설치를 완료해 주세요.' + #13#10 +
    '드라이버를 설치하지 않으면 라벨매니저 설치도 진행하지 않습니다.',
    mbConfirmation, MB_OKCANCEL, IDCANCEL) <> IDOK then
  begin
    Result := '필수 ODBC 드라이버 설치를 취소했습니다.';
    Exit;
  end;
  if IsArm64 then
  begin
    PackageName := 'msodbcsql18_arm64.msi';
    ExpectedHash := '{#OdbcArm64SHA256}';
  end
  else
  begin
    PackageName := 'msodbcsql18_x64.msi';
    ExpectedHash := '{#OdbcX64SHA256}';
  end;
  ExtractTemporaryFile(PackageName);
  PackagePath := ExpandConstant('{tmp}\') + PackageName;
  if CompareText(GetSHA256OfFile(PackagePath), ExpectedHash) <> 0 then
  begin
    Result := 'ODBC 설치 파일의 SHA256이 일치하지 않습니다. 설치 파일을 다시 받아 주세요.';
    Exit;
  end;
  LogDir := ExpandConstant('{localappdata}\Label Manager\InstallerLogs');
  if not ForceDirectories(LogDir) then
  begin
    Result := 'ODBC 설치 로그 폴더를 만들 수 없습니다: ' + LogDir;
    Exit;
  end;
  LogPath := LogDir + '\odbc_' + GetDateTimeString('yyyymmdd_hhnnss', '-', ':') + '.log';
  if not ShellExec('runas', ExpandConstant('{sys}\msiexec.exe'),
    '/i "' + PackagePath + '" /norestart /L*v "' + LogPath + '"',
    '', SW_SHOWNORMAL, ewWaitUntilTerminated, ExitCode) then
  begin
    Result := Format('ODBC 설치 관리자 실행이 취소되었거나 실패했습니다 (코드 %d).', [ExitCode]);
    Exit;
  end;
  Log(Format('ODBC installer exit code=%d; log=%s', [ExitCode, LogPath]));
  PrerequisiteRestartRequired := PrerequisiteRestartRequired or
    (ExitCode = 3010) or (ExitCode = 1641);
  if ((ExitCode <> 0) and (ExitCode <> 3010)) or not HasCompatibleOdbcDriver then
  begin
    NeedsRestart := PrerequisiteRestartRequired;
    Result := Format('ODBC 설치를 완료하지 못했습니다 (코드 %d). 재부팅이 필요하면 재부팅 후 다시 실행하세요. 로그: %s', [ExitCode, LogPath]);
  end;
end;

function PrepareKoreanFonts: String;
var
  DismPath, LogDir, LogPath: String;
  ExitCode: Integer;
#if Ver < EncodeVer(7, 0, 0)
  PreviousRedirection: Boolean;
#endif
begin
  Result := '';
  if HasKoreanFonts then
  begin
    Log('Windows Gulim font already available; skipping supplemental font installation.');
    Exit;
  end;
  if WizardSilent then
  begin
    Result := '라벨 출력에 필요한 굴림 글꼴이 없습니다. 일반 설치 모드에서 관리자 승인 후 Windows 한국어 추가 글꼴을 설치한 뒤 무인 설치를 다시 실행하세요.';
    Exit;
  end;
  DismPath := NativeSystemExecutable('Dism.exe');
#if Ver < EncodeVer(7, 0, 0)
  { Sysnative is available only while WOW64 redirection is enabled. }
  PreviousRedirection := EnableFsRedirection(True);
  try
#endif
  if not FileExists(DismPath) then
  begin
    Result := 'Windows 한국어 추가 글꼴 설치 도구를 찾을 수 없습니다: ' + DismPath;
    Exit;
  end;
  if SuppressibleMsgBox(
    '라벨 출력에 필요한 굴림 글꼴이 없거나 비어 있습니다.' + #13#10 +
    '관리자 승인 후 Windows 공식 기능인 한국어 추가 글꼴을 설치합니다.' + #13#10 +
    'Windows Update에서 다운로드할 수 있도록 인터넷 연결이 필요할 수 있으며, 회사 업데이트 정책에 따라 설치가 제한될 수 있습니다.' + #13#10 +
    '기존 글꼴을 다른 글꼴로 대체하거나 Windows 표시 언어를 변경하지 않습니다.' + #13#10 +
    '설치를 취소하거나 글꼴이 준비되지 않으면 라벨매니저 설치도 진행하지 않습니다.',
    mbConfirmation, MB_OKCANCEL, IDCANCEL) <> IDOK then
  begin
    Result := 'Windows 한국어 추가 글꼴 설치를 취소했습니다.';
    Exit;
  end;
  LogDir := ExpandConstant('{localappdata}\Label Manager\InstallerLogs');
  if not ForceDirectories(LogDir) then
  begin
    Result := '한국어 추가 글꼴 설치 로그 폴더를 만들 수 없습니다: ' + LogDir;
    Exit;
  end;
  LogPath := LogDir + '\korean_fonts_' +
    GetDateTimeString('yyyymmdd_hhnnss', '-', ':') + '.log';
  if not ShellExec('runas', DismPath,
    '/Online /Add-Capability /CapabilityName:Language.Fonts.Kore~~~und-KORE~0.0.1.0 ' +
    '/NoRestart /LogPath:"' + LogPath + '"',
    '', SW_SHOWNORMAL, ewWaitUntilTerminated, ExitCode) then
  begin
    Result := Format('한국어 추가 글꼴 설치 관리자 승인이 취소되었거나 실행에 실패했습니다 (코드 %d).', [ExitCode]);
    Exit;
  end;
  Log(Format('Korean supplemental fonts DISM exit code=%d; log=%s', [ExitCode, LogPath]));
  PrerequisiteRestartRequired := PrerequisiteRestartRequired or
    (ExitCode = 3010) or (ExitCode = 1641);
  if ((ExitCode <> 0) and (ExitCode <> 3010)) or not HasKoreanFonts then
    Result := Format(
      'Windows 한국어 추가 글꼴 설치 후 굴림 글꼴을 확인하지 못했거나 설치에 실패했습니다 (코드 %d).' + #13#10 +
      '인터넷 연결 및 Windows Update/회사 업데이트 정책을 확인하세요. Windows 설정의 선택적 기능에서 한국어 추가 글꼴을 설치할 수도 있습니다.' + #13#10 +
      '재부팅이 필요하면 재부팅 후 설치 프로그램을 다시 실행하세요. 로그: %s', [ExitCode, LogPath]);
#if Ver < EncodeVer(7, 0, 0)
  finally
    EnableFsRedirection(PreviousRedirection);
  end;
#endif
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := PrepareOdbcDriver(NeedsRestart);
  if Result = '' then Result := PrepareKoreanFonts;
  if (Result <> '') and PrerequisiteRestartRequired then NeedsRestart := True;
end;
