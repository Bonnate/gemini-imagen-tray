# Removes the startup shortcut created by install-startup.ps1.
$link = Join-Path ([Environment]::GetFolderPath('Startup')) 'Gemini Imagen Tray.lnk'
if (Test-Path -LiteralPath $link) { Remove-Item -LiteralPath $link; Write-Host "Removed: $link" } else { Write-Host 'Not registered.' }
