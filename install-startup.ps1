# Starts the tray when you sign in to Windows. Run uninstall-startup.ps1 to undo.
$ErrorActionPreference = 'Stop'
$link = Join-Path ([Environment]::GetFolderPath('Startup')) 'Gemini Imagen Tray.lnk'
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
$shortcut.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'
$shortcut.Arguments = '"{0}"' -f (Join-Path $PSScriptRoot 'run-tray.vbs')
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.Save()
Write-Host "Registered: $link"
