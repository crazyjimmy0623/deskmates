# Added to electron-builder's installer (nsis.include looks for this name here).

# Before the uninstaller takes the files away. The save, the wallpapers and the settings stay.
!macro customUnInstall
  # An update, or installing over an older one, runs the old uninstaller too, with --updated: nothing goes then.
  ${ifNot} ${isUpdated}
    # Our hooks in Claude Code, Codex and Antigravity (src/main/uninstall-cleanup.js), without a window.
    System::Call 'kernel32::SetEnvironmentVariable(t "ELECTRON_RUN_AS_NODE", t "1")'
    nsExec::Exec /TIMEOUT=15000 '"$INSTDIR\${APP_EXECUTABLE_FILENAME}" "$INSTDIR\resources\app.asar\src\main\uninstall-cleanup.js"'
    Pop $0
    # 開機時啟動: Electron names the entry after the app's id. The second is Task Manager's note on whether it is on.
    DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "${APP_ID}"
    DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run" "${APP_ID}"
    # Whatever went wrong here, uninstalling carries on.
    ClearErrors
  ${endIf}
!macroend
