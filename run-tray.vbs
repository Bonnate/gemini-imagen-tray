' Starts the tray without a console window.
Option Explicit
Dim shell, fso, here, script
Set shell = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
here = fso.GetParentFolderName(WScript.ScriptFullName)
script = fso.BuildPath(here, "tray.ps1")
shell.Run "powershell.exe -NoProfile -WindowStyle Hidden -STA -ExecutionPolicy Bypass -File """ & script & """", 0, False
