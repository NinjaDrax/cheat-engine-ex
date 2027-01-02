#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId=CheatEngineEX-Addon
AppName=Cheat Engine EX
AppVersion={#AppVersion}
AppPublisher=NinjaDrax
DefaultDirName={autopf}\Cheat Engine EX
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=output
OutputBaseFilename=CheatEngineEX-Setup

[Dirs]
Name: "{%USERPROFILE}\CheatEngineEX"

[Files]
Source: "..\Cheat Engine\bin\autorun\resources.lua"; DestDir: "{code:GetCEDir}\autorun"; Flags: ignoreversion
Source: "..\claude-bridge\server.py"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\claude-bridge\requirements.txt"; DestDir: "{app}"; Flags: ignoreversion

[Run]
Filename: "{cmd}"; Parameters: "/C py -m pip install -r ""{app}\requirements.txt"" & pause"; Description: "Set up the Claude connection (needs Python)"; Flags: postinstall skipifsilent

[Code]
var
  CEPage: TInputDirWizardPage;

function FindIn(Root: String): String;
var
  R: TFindRec;
begin
  Result := '';
  if FindFirst(Root + '\Cheat Engine*', R) then
  try
    repeat
      if DirExists(Root + '\' + R.Name + '\autorun') then
        Result := Root + '\' + R.Name;
    until not FindNext(R);
  finally
    FindClose(R);
  end;
end;

function FindCE: String;
begin
  Result := FindIn(ExpandConstant('{autopf}'));
  if Result = '' then
    Result := FindIn(ExpandConstant('{commonpf32}'));
end;

function InitializeSetup: Boolean;
var
  Code: Integer;
begin
  Result := True;
  if FindCE = '' then
    if MsgBox('Cheat Engine was not found. Open its official download page?' + #13#10 + #13#10 +
      'Yes: install it, then run this setup again.' + #13#10 +
      'No: choose its folder yourself.', mbConfirmation, MB_YESNO) = IDYES then
    begin
      ShellExec('open', 'https://www.cheatengine.org', '', '', SW_SHOWNORMAL, ewNoWait, Code);
      Result := False;
    end;
end;

procedure InitializeWizard;
begin
  CEPage := CreateInputDirPage(wpWelcome, 'Cheat Engine folder',
    'Where is Cheat Engine installed?',
    'Check this folder, then click Next.', False, '');
  CEPage.Add('');
  CEPage.Values[0] := FindCE;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = CEPage.ID then
    if not DirExists(AddBackslash(CEPage.Values[0]) + 'autorun') then
    begin
      MsgBox('That folder has no "autorun" folder. Choose the main Cheat Engine folder.', mbError, MB_OK);
      Result := False;
    end;
end;

function GetCEDir(Param: String): String;
begin
  Result := RemoveBackslashUnlessRoot(CEPage.Values[0]);
end;
