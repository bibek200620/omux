Unicode true
Name "Omux Windows Preview"
OutFile "${OUTPUT}"
InstallDir "$LOCALAPPDATA\Programs\Omux"
RequestExecutionLevel user
SetCompressor /SOLID lzma
ShowInstDetails show
ShowUninstDetails show
Page instfiles
UninstPage uninstConfirm
UninstPage instfiles

!define UninstallKey "Software\Microsoft\Windows\CurrentVersion\Uninstall\Omux"

Section "Install Omux"
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "${PAYLOAD_FILES}"
  CreateShortCut "$SMPROGRAMS\Omux.lnk" "$INSTDIR\Omux.exe"
  WriteUninstaller "$INSTDIR\Uninstall Omux.exe"
  WriteRegStr HKCU "${UninstallKey}" "DisplayName" "Omux Windows Preview"
  WriteRegStr HKCU "${UninstallKey}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UninstallKey}" "Publisher" "Omux"
  WriteRegStr HKCU "${UninstallKey}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UninstallKey}" "DisplayIcon" "$INSTDIR\Omux.exe"
  WriteRegStr HKCU "${UninstallKey}" "UninstallString" '"$INSTDIR\Uninstall Omux.exe"'
  WriteRegDWORD HKCU "${UninstallKey}" "NoModify" 1
  WriteRegDWORD HKCU "${UninstallKey}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  !include "${MANIFEST}"
  Delete "$SMPROGRAMS\Omux.lnk"
  DeleteRegKey HKCU "${UninstallKey}"
  Delete "$INSTDIR\Uninstall Omux.exe"
  RMDir "$INSTDIR"
SectionEnd
