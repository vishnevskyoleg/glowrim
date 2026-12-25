; Installer for Glowrim, current user only, no administrator rights. Inno Setup 6.7.
; Build it with build.ps1: it passes AppVersion, SourceDir, OutputDir and, when there is a
; certificate, SignTool. License of Inno Setup: https://jrsoftware.org/files/is/license.txt
#ifndef AppVersion
  #error AppVersion is not set, run build.ps1
#endif
#define Exe "Glowrim.exe"
; The three names below come from win/main.cpp and win/store.cpp.
#define MutexName "Local\Glowrim"
#define RunValue "Glowrim"
#define SettingsDir "{localappdata}\Glowrim"
#define RunKey "Software\Microsoft\Windows\CurrentVersion\Run"
#define ApprovedKey "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"

[Setup]
; Never change AppId: updates and removal find the installed copy by it.
AppId={{6E0B2C1A-93D7-4C55-9A3E-5D0F1B7C4A28}
AppName=Glowrim
AppVersion={#AppVersion}
AppVerName=Glowrim {#AppVersion}
AppPublisher=Oleg Vishnevsky
AppPublisherURL=https://github.com/vishnevskyoleg/glowrim
AppSupportURL=https://github.com/vishnevskyoleg/glowrim/issues
AppUpdatesURL=https://github.com/vishnevskyoleg/glowrim/releases
AppCopyright=Copyright 2026 Oleg Vishnevsky
VersionInfoVersion={#AppVersion}
VersionInfoDescription=Glowrim Setup
PrivilegesRequired=lowest
SetupMutex=GlowrimSetup
DefaultDirName={autopf}\Glowrim
DisableProgramGroupPage=yes
DisableDirPage=auto
MinVersion=10.0.22000
; Glowrim is not tested on Windows for Arm, where it would run under emulation.
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
SourceDir={#SourceDir}
OutputDir={#OutputDir}
OutputBaseFilename=Glowrim-{#AppVersion}-Setup
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\{#Exe}
UninstallDisplayName=Glowrim
WizardStyle=modern dynamic
Compression=lzma2/max
SolidCompression=yes
ShowLanguageDialog=auto
; StopGlowrim below closes the running copy. This is the second net: Restart Manager.
CloseApplications=yes
RestartApplications=no
#ifdef Sign
SignTool=glowrim
SignedUninstaller=yes
#endif

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

; Setup says this on Windows 10 and on Windows for Arm. The usual text names neither.
[Messages]
en.WindowsVersionNotSupported=Glowrim needs 64-bit Windows 11 on an Intel or AMD processor.
ru.WindowsVersionNotSupported=Для Glowrim нужна 64-битная Windows 11 на процессоре Intel или AMD.

[CustomMessages]
en.StillRunning=Glowrim is still running. Choose Exit in its menu next to the clock, then try again.
ru.StillRunning=Glowrim еще работает. Выберите «Выход» в меню у часов и повторите.
en.DeleteSettings=Delete your Glowrim settings too?%n%nChoose No to keep them for the next installation.
ru.DeleteSettings=Удалить и настройки Glowrim?%n%nЕсли нажать «Нет», они пригодятся при следующей установке.

[Files]
; First in the list: StopGlowrim takes this file out of the archive before anything else.
Source: "{#Exe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "license\*"; DestDir: "{app}\license"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Glowrim"; Filename: "{app}\{#Exe}"

[Run]
Filename: "{app}\{#Exe}"; Description: "{cm:LaunchProgram,Glowrim}"; Flags: nowait postinstall skipifsilent
; A silent update brings back the garland that was on the screen.
Filename: "{app}\{#Exe}"; Parameters: "--background"; Flags: nowait; Check: SilentAndWasRunning

[Code]
const
  Mutex = '{#MutexName}';

var
  WasRunning, DeleteSettings: Boolean;

function SilentAndWasRunning: Boolean;
begin
  Result := WizardSilent and WasRunning;
end;

{ Asks the running copy to exit and waits until it is gone. The process is never killed. }
function StopGlowrim(const Exe: String): Boolean;
var
  Code, I: Integer;
begin
  Result := not CheckForMutexes(Mutex);
  if Result then
    Exit;
  if not Exec(Exe, '--exit', '', SW_HIDE, ewWaitUntilTerminated, Code) then
    Log('Could not start ' + Exe + ': ' + SysErrorMessage(Code))
  else
    Log('--exit returned ' + IntToStr(Code));
  for I := 1 to 50 do begin
    if not CheckForMutexes(Mutex) then begin
      { The mutex closes a moment before Windows lets go of the EXE file. }
      Sleep(500);
      Result := True;
      Exit;
    end;
    Sleep(200);
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  WasRunning := WasRunning or CheckForMutexes(Mutex);
  if not WasRunning then
    Exit;
  ExtractTemporaryFile('{#Exe}');
  if not StopGlowrim(ExpandConstant('{tmp}\{#Exe}')) then
    Result := CustomMessage('StillRunning');
end;

function HasParam(const Name: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if CompareText(ParamStr(I), Name) = 0 then
      Result := True;
end;

function InitializeUninstall: Boolean;
begin
  Result := StopGlowrim(ExpandConstant('{app}\{#Exe}'));
  if not Result then
    SuppressibleMsgBox(CustomMessage('StillRunning'), mbError, MB_OK, IDOK);
end;

{ The entry may belong to a copy unpacked from the ZIP into another folder. Keep that one. }
procedure RemoveAutostart;
var
  Value: String;
begin
  if not RegQueryStringValue(HKCU, '{#RunKey}', '{#RunValue}', Value) then
    Exit;
  if Pos(Lowercase(ExpandConstant('{app}\{#Exe}')), Lowercase(Value)) = 0 then
    Exit;
  RegDeleteValue(HKCU, '{#RunKey}', '{#RunValue}');
  RegDeleteValue(HKCU, '{#ApprovedKey}', '{#RunValue}');
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if Step = usUninstall then begin
    RemoveAutostart;
    { Silent removal keeps the settings unless /DELETESETTINGS asks otherwise. }
    if HasParam('/DELETESETTINGS') then
      DeleteSettings := True
    else if not UninstallSilent and DirExists(ExpandConstant('{#SettingsDir}')) then
      DeleteSettings := SuppressibleMsgBox(CustomMessage('DeleteSettings'), mbConfirmation,
        MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES;
  end;
  { Only the files Glowrim writes: settings.json, its copies and the unfinished .tmp. }
  if (Step = usPostUninstall) and DeleteSettings then begin
    DelTree(ExpandConstant('{#SettingsDir}\settings*.json'), False, True, False);
    DelTree(ExpandConstant('{#SettingsDir}\settings*.json.tmp'), False, True, False);
    RemoveDir(ExpandConstant('{#SettingsDir}'));
  end;
end;
