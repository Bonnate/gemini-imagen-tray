# Gemini Imagen Tray

> Unofficial tool. Not affiliated with or endorsed by Google.

A small Windows tray app that creates images from a description, using the `imagen` command of
[antigravity-account-tray](https://github.com/Bonnate/antigravity-account-tray). Each image is one job on your own
Antigravity accounts, so the account routing and quota handling of that tool apply. No API key is used.

## What it does

| Tray menu | Action |
| --- | --- |
| **Create Image...** (also left click) | Describe the image, pick an aspect ratio (1:1, 16:9, 9:16, 4:3, 3:4), how many (1-8), up to 3 reference images, and the folder to save to |
| Status line | `Idle`, or how many images are generating or waiting (two run at a time) |
| Recent Images | The last 10 results; click one to open it |
| Open Output Folder | Opens the folder images are saved to |
| Settings | Output folder, and the folder of antigravity-account-tray if it is not found automatically |

A balloon tells you when a batch is done; click it to open the newest image. Failed images show the reason in the balloon.
The tray itself sends nothing anywhere. It only starts the local `imagen` command.

## Requirements

- Windows 10/11 with Windows PowerShell 5.1 (included)
- [Node.js](https://nodejs.org/)
- [antigravity-account-tray](https://github.com/Bonnate/antigravity-account-tray) set up with at least one signed-in account
  (install it with its `install-unified.ps1`). Put the two folders side by side, or point the tray at it under
  **Settings > Engine Folder...** (the folder that contains `cli-mcp\scripts\imagen.mjs`). The environment variable
  `GEMINI_IMAGEN_ENGINE_DIR` works too.

## Use

```powershell
wscript.exe .\run-tray.vbs
```

To start it with Windows, run `.\install-startup.ps1` (undo with `.\uninstall-startup.ps1`).

Images are saved to `Pictures\Gemini Imagen` by default. Settings and the recent list are kept in
`%APPDATA%\GeminiImagenTray`, never in this folder.

## Notes

- Every image uses your account quota. Ask for only as many as you need.
- A single image usually takes 30 to 90 seconds.
- Follow the terms of the services you use. This tool adds no post-processing of the images.

## Tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\test-tray.ps1
```

## More tools

- [Antigravity Account Manager](https://github.com/Bonnate/antigravity-account-tray): switch Antigravity IDE and CLI accounts from the tray
- [Web Pilot](https://github.com/Bonnate/web-pilot): let AI coding agents use your own logged-in Chrome (MCP + extension)
- [Claude Account Switcher](https://github.com/Bonnate/claude-account-tray): switch Claude desktop and Claude Code accounts from the tray
