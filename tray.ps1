# Gemini Imagen Tray: a Windows tray app that generates images through the "imagen" command of
# antigravity-account-tray (one image per job on your own Antigravity accounts).
# Run it with run-tray.vbs (no console window). Settings live in %APPDATA%\GeminiImagenTray, never in this folder.
param([switch]$NoRun)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$AppDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$AppName = 'Gemini Imagen Tray'
$MaxRunning = 2
$MaxHistory = 30
$script:Jobs = New-Object System.Collections.ArrayList
$script:Notify = $null

function Get-SettingsDir { Join-Path $env:APPDATA 'GeminiImagenTray' }
function Get-SettingsFile { Join-Path (Get-SettingsDir) 'settings.json' }
function Get-HistoryFile { Join-Path (Get-SettingsDir) 'history.json' }

function Read-JsonFile([string]$Path, $Fallback) {
    if (-not (Test-Path -LiteralPath $Path)) { return $Fallback }
    try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $Fallback }
}

function Write-JsonFile([string]$Path, $Value) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    $temporary = "$Path.tmp"
    [System.IO.File]::WriteAllText($temporary, ($Value | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $temporary -Destination $Path -Force
}

function Get-Settings {
    $saved = Read-JsonFile (Get-SettingsFile) $null
    $settings = [ordered]@{
        engineDir = ''
        outputDir = (Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Gemini Imagen')
        aspect    = 'Auto'
        count     = 1
    }
    if ($saved) { foreach ($key in @($settings.Keys)) { if ($null -ne $saved.$key -and "$($saved.$key)" -ne '') { $settings[$key] = $saved.$key } } }
    return $settings
}

function Save-Settings($Settings) { Write-JsonFile (Get-SettingsFile) $Settings }

# The folder of antigravity-account-tray that contains cli-mcp\scripts\imagen.mjs.
function Test-EngineDir([string]$Dir) {
    return [bool]($Dir -and (Test-Path -LiteralPath (Join-Path $Dir 'cli-mcp\scripts\imagen.mjs')))
}

function Find-EngineDir($Settings) {
    $candidates = @($env:GEMINI_IMAGEN_ENGINE_DIR, $Settings.engineDir, (Join-Path (Split-Path -Parent $AppDir) 'antigravity-account-tray'))
    foreach ($candidate in $candidates) { if (Test-EngineDir $candidate) { return (Resolve-Path -LiteralPath $candidate).Path } }
    return $null
}

function ConvertTo-ArgumentString([string[]]$Values) {
    return (($Values | ForEach-Object {
        $value = [string]$_
        if ($value -eq '') { '""' }
        elseif ($value -notmatch '[\s"]') { $value }
        else { '"' + ($value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
    }) -join ' ')
}

# Arguments for imagen.mjs. The description goes last, after "--", so it can start with a dash.
function New-ImagenArguments($Spec) {
    $arguments = @('--json', '-o', $Spec.Output, '-n', [string]$Spec.Count)
    if ($Spec.Aspect -and $Spec.Aspect -ne 'Auto') { $arguments += @('-a', $Spec.Aspect) }
    foreach ($reference in @($Spec.References)) { $arguments += @('-r', $reference) }
    $arguments += @('--', (($Spec.Prompt -replace '\s*[\r\n]+\s*', ' ').Trim()))
    return $arguments
}

# imagen prints one JSON line when it is done; other lines on stdout are ignored.
function ConvertFrom-ImagenOutput([string]$Text) {
    foreach ($line in @(($Text -split "`r?`n") | Where-Object { $_.TrimStart().StartsWith('{') } | Select-Object -Last 1)) {
        try {
            $data = $line | ConvertFrom-Json
            if ($null -ne $data.results) { return @($data.results) }
        } catch {}
    }
    return $null
}

function Get-HistoryEntries { return @(Read-JsonFile (Get-HistoryFile) @()) }

function Add-HistoryEntry([string]$Prompt, [string]$File) {
    $entries = @(Get-HistoryEntries)
    $entries = @([pscustomobject]@{ time = (Get-Date).ToString('o'); prompt = $Prompt; file = $File }) + $entries
    Write-JsonFile (Get-HistoryFile) @($entries | Select-Object -First $MaxHistory)
}

function Format-Short([string]$Text, [int]$Length) {
    $flat = ($Text -replace '\s+', ' ').Trim()
    if ($flat.Length -le $Length) { return $flat }
    return $flat.Substring(0, $Length - 3) + '...'
}

function Show-Message([string]$Text, [string]$Icon = 'Information') {
    [void][System.Windows.Forms.MessageBox]::Show($Text, $AppName, 'OK', $Icon)
}

function Show-Balloon([string]$Text, [string]$Kind = 'Info') {
    if (-not $script:Notify) { return }
    $script:Notify.BalloonTipTitle = $AppName
    $script:Notify.BalloonTipText = $Text
    $script:Notify.BalloonTipIcon = $Kind
    $script:Notify.ShowBalloonTip(5000)
}

function Update-Tooltip {
    if (-not $script:Notify) { return }
    $running = @($script:Jobs | Where-Object { $_.Process }).Count
    $queued = $script:Jobs.Count - $running
    $text = if ($script:Jobs.Count -eq 0) { "$AppName - idle" } else { "$AppName - generating $running, queued $queued" }
    $script:Notify.Text = $text.Substring(0, [Math]::Min(63, $text.Length))
}

# --- Generation -------------------------------------------------------------
function Start-ImagenProcess($Job) {
    $settings = Get-Settings
    $engine = Find-EngineDir $settings
    if (-not $engine) { throw 'antigravity-account-tray was not found. Use Settings > Engine Folder.' }
    $node = (Get-Command node.exe -ErrorAction Stop).Source
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $node
    $start.Arguments = ConvertTo-ArgumentString (@((Join-Path $engine 'cli-mcp\scripts\imagen.mjs')) + (New-ImagenArguments $Job.Spec))
    $start.WorkingDirectory = $engine
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $start.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $start
    if (-not $process.Start()) { throw 'Could not start node.exe.' }
    $Job.Process = $process
    $Job.Out = $process.StandardOutput.ReadToEndAsync()
    $Job.Err = $process.StandardError.ReadToEndAsync()
    $Job.Started = Get-Date
}

function Start-QueuedJobs {
    foreach ($job in @($script:Jobs)) {
        if ($job.Process) { continue }
        if (@($script:Jobs | Where-Object { $_.Process }).Count -ge $MaxRunning) { break }
        try { Start-ImagenProcess $job }
        catch { [void]$script:Jobs.Remove($job); Show-Message $_.Exception.Message 'Error' }
    }
    Update-Tooltip
}

function Complete-Job($Job) {
    [void]$script:Jobs.Remove($Job)
    $text = [string]$Job.Out.Result
    $results = ConvertFrom-ImagenOutput $text
    $made = @($results | Where-Object { $_.output })
    foreach ($result in $made) { Add-HistoryEntry $Job.Spec.Prompt ([string]$result.output) }
    if ($made.Count) {
        $script:LastOutput = [string]$made[-1].output
        $failed = @($results).Count - $made.Count
        $suffix = if ($failed) { " ($failed failed)" } else { '' }
        Show-Balloon "Done: $($made.Count) image(s)$suffix. Click to open." 'Info'
    } else {
        $reason = if ($results) { [string](@($results)[0].error) } else { (([string]$Job.Err.Result) -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 2) -join ' ' }
        if (-not $reason) { $reason = 'No image was produced.' }
        Show-Balloon (Format-Short $reason 200) 'Error'
    }
    try { $Job.Process.Dispose() } catch {}
    Start-QueuedJobs
    Build-Menu
}

function Step-Jobs {
    foreach ($job in @($script:Jobs)) {
        if (-not $job.Process) { continue }
        if (-not $job.Process.HasExited) {
            if (((Get-Date) - $job.Started).TotalMinutes -lt 70) { continue }
            try { $job.Process.Kill() } catch {}
        }
        if (-not $job.Out.IsCompleted -or -not $job.Err.IsCompleted) { continue }
        Complete-Job $job
    }
}

function Add-Generation($Spec) {
    [void]$script:Jobs.Add([pscustomobject]@{ Spec = $Spec; Process = $null; Out = $null; Err = $null; Started = $null })
    Start-QueuedJobs
    Build-Menu
}

# --- Dialog -----------------------------------------------------------------
function Show-CreateDialog {
    $settings = Get-Settings
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Create Image'
    $form.ClientSize = New-Object System.Drawing.Size(520, 430)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $add = { param($control, $x, $y, $w, $h) $control.Location = New-Object System.Drawing.Point($x, $y); $control.Size = New-Object System.Drawing.Size($w, $h); $form.Controls.Add($control) }
    $label = { param($text, $x, $y) $l = New-Object System.Windows.Forms.Label; $l.Text = $text; $l.AutoSize = $true; & $add $l $x $y 300 18 }

    & $label 'Description' 12 10
    $prompt = New-Object System.Windows.Forms.TextBox
    $prompt.Multiline = $true; $prompt.ScrollBars = 'Vertical'; $prompt.AcceptsReturn = $true
    & $add $prompt 12 30 496 110

    & $label 'Aspect ratio' 12 152
    $aspect = New-Object System.Windows.Forms.ComboBox
    $aspect.DropDownStyle = 'DropDownList'
    foreach ($item in @('Auto', '1:1', '16:9', '9:16', '4:3', '3:4')) { [void]$aspect.Items.Add($item) }
    $aspect.SelectedItem = if ($aspect.Items.Contains([string]$settings.aspect)) { [string]$settings.aspect } else { 'Auto' }
    & $add $aspect 12 172 120 24

    & $label 'Images (1-8)' 160 152
    $count = New-Object System.Windows.Forms.NumericUpDown
    $count.Minimum = 1; $count.Maximum = 8
    $count.Value = [Math]::Min(8, [Math]::Max(1, [int]$settings.count))
    & $add $count 160 172 70 24

    & $label 'Reference images (up to 3, optional)' 12 210
    $references = New-Object System.Windows.Forms.ListBox
    & $add $references 12 230 400 64
    $addReference = New-Object System.Windows.Forms.Button; $addReference.Text = 'Add...'
    & $add $addReference 420 230 88 28
    $removeReference = New-Object System.Windows.Forms.Button; $removeReference.Text = 'Remove'
    & $add $removeReference 420 264 88 28
    $addReference.Add_Click({
        if ($references.Items.Count -ge 3) { return }
        $dialog = New-Object System.Windows.Forms.OpenFileDialog
        $dialog.Filter = 'Images|*.png;*.jpg;*.jpeg;*.webp'
        try { if ($dialog.ShowDialog() -eq 'OK') { [void]$references.Items.Add($dialog.FileName) } } finally { $dialog.Dispose() }
    }.GetNewClosure())
    $removeReference.Add_Click({ if ($references.SelectedIndex -ge 0) { $references.Items.RemoveAt($references.SelectedIndex) } }.GetNewClosure())

    & $label 'Save to' 12 308
    $output = New-Object System.Windows.Forms.TextBox
    $output.Text = [string]$settings.outputDir
    & $add $output 12 328 400 24
    $browse = New-Object System.Windows.Forms.Button; $browse.Text = 'Browse...'
    & $add $browse 420 326 88 28
    $browse.Add_Click({
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.SelectedPath = $output.Text
        try { if ($dialog.ShowDialog() -eq 'OK') { $output.Text = $dialog.SelectedPath } } finally { $dialog.Dispose() }
    }.GetNewClosure())

    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Generate'; $ok.DialogResult = 'OK'
    & $add $ok 330 384 88 30
    $cancel = New-Object System.Windows.Forms.Button; $cancel.Text = 'Cancel'; $cancel.DialogResult = 'Cancel'
    & $add $cancel 424 384 84 30
    $form.CancelButton = $cancel
    $form.Add_FormClosing({
        param($sender, $e)
        if ($form.DialogResult -ne 'OK') { return }
        if (-not $prompt.Text.Trim()) { Show-Message 'Describe the image first.'; $e.Cancel = $true; return }
        if (-not $output.Text.Trim()) { Show-Message 'Choose a folder to save to.'; $e.Cancel = $true }
    }.GetNewClosure())
    try {
        if ($form.ShowDialog() -ne 'OK') { return $null }
        $settings.aspect = [string]$aspect.SelectedItem
        $settings.count = [int]$count.Value
        $settings.outputDir = $output.Text.Trim()
        Save-Settings $settings
        return [pscustomobject]@{ Prompt = $prompt.Text.Trim(); Aspect = [string]$aspect.SelectedItem; Count = [int]$count.Value; References = @($references.Items | ForEach-Object { [string]$_ }); Output = $output.Text.Trim() }
    } finally { $form.Dispose() }
}

function Invoke-CreateImage {
    if (-not (Find-EngineDir (Get-Settings))) { Choose-EngineDir; if (-not (Find-EngineDir (Get-Settings))) { return } }
    $spec = Show-CreateDialog
    if ($spec) { Add-Generation $spec }
}

function Choose-EngineDir {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Select the antigravity-account-tray folder (it contains cli-mcp).'
    try {
        if ($dialog.ShowDialog() -ne 'OK') { return }
        if (-not (Test-EngineDir $dialog.SelectedPath)) { Show-Message 'That folder does not contain cli-mcp\scripts\imagen.mjs.' 'Warning'; return }
        $settings = Get-Settings
        $settings.engineDir = $dialog.SelectedPath
        Save-Settings $settings
    } finally { $dialog.Dispose() }
}

function Choose-OutputDir {
    $settings = Get-Settings
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.SelectedPath = [string]$settings.outputDir
    try {
        if ($dialog.ShowDialog() -ne 'OK') { return }
        $settings.outputDir = $dialog.SelectedPath
        Save-Settings $settings
    } finally { $dialog.Dispose() }
}

# --- Tray -------------------------------------------------------------------
function New-TrayIcon {
    $bitmap = New-Object System.Drawing.Bitmap(32, 32)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = 'AntiAlias'
    $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Rectangle(0, 0, 32, 32)), [System.Drawing.Color]::FromArgb(66, 133, 244), [System.Drawing.Color]::FromArgb(155, 114, 203), 45)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(0, 0, 12, 12, 180, 90); $path.AddArc(20, 0, 12, 12, 270, 90); $path.AddArc(20, 20, 12, 12, 0, 90); $path.AddArc(0, 20, 12, 12, 90, 90); $path.CloseFigure()
    $graphics.FillPath($brush, $path)
    $star = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(16, 5)), (New-Object System.Drawing.PointF(19, 13)), (New-Object System.Drawing.PointF(27, 16)), (New-Object System.Drawing.PointF(19, 19)), (New-Object System.Drawing.PointF(16, 27)), (New-Object System.Drawing.PointF(13, 19)), (New-Object System.Drawing.PointF(5, 16)), (New-Object System.Drawing.PointF(13, 13)))
    $graphics.FillPolygon([System.Drawing.Brushes]::White, $star)
    $graphics.Dispose(); $brush.Dispose(); $path.Dispose()
    $handle = $bitmap.GetHicon()
    $icon = [System.Drawing.Icon]::FromHandle($handle)
    $script:IconHandle = $handle
    return $icon
}

function New-MenuItem([string]$Text, [scriptblock]$OnClick) {
    $item = New-Object System.Windows.Forms.MenuItem($Text)
    if ($OnClick) { $item.Add_Click($OnClick) }
    return $item
}

function Open-Path([string]$Path) {
    if ($Path -and (Test-Path -LiteralPath $Path)) { Start-Process -FilePath $Path }
}

function Build-Menu {
    if (-not $script:Notify) { return }
    $menu = New-Object System.Windows.Forms.ContextMenu
    [void]$menu.MenuItems.Add((New-MenuItem 'Create Image...' { try { Invoke-CreateImage } catch { Show-Message $_.Exception.Message 'Error' } }))
    $menu.MenuItems[0].DefaultItem = $true
    $running = @($script:Jobs | Where-Object { $_.Process }).Count
    $queued = $script:Jobs.Count - $running
    $status = New-MenuItem $(if ($script:Jobs.Count) { "Generating $running, queued $queued" } else { 'Idle' }) $null
    $status.Enabled = $false
    [void]$menu.MenuItems.Add($status)
    [void]$menu.MenuItems.Add('-')

    $recent = New-Object System.Windows.Forms.MenuItem('Recent Images')
    $entries = @(Get-HistoryEntries | Select-Object -First 10)
    if ($entries.Count -eq 0) { $none = New-MenuItem 'No images yet' $null; $none.Enabled = $false; [void]$recent.MenuItems.Add($none) }
    foreach ($entry in $entries) {
        $file = [string]$entry.file
        $time = try { ([datetime]$entry.time).ToString('MM-dd HH:mm') } catch { '' }
        $item = New-MenuItem ("$time  " + (Format-Short ([string]$entry.prompt) 40)) { Open-Path $file }.GetNewClosure()
        $item.Enabled = Test-Path -LiteralPath $file
        [void]$recent.MenuItems.Add($item)
    }
    [void]$menu.MenuItems.Add($recent)
    [void]$menu.MenuItems.Add((New-MenuItem 'Open Output Folder' { $folder = [string](Get-Settings).outputDir; New-Item -ItemType Directory -Force -Path $folder | Out-Null; Open-Path $folder }))

    $settingsMenu = New-Object System.Windows.Forms.MenuItem('Settings')
    [void]$settingsMenu.MenuItems.Add((New-MenuItem 'Output Folder...' { Choose-OutputDir }))
    [void]$settingsMenu.MenuItems.Add((New-MenuItem 'Engine Folder...' { Choose-EngineDir }))
    $engine = Find-EngineDir (Get-Settings)
    $engineInfo = New-MenuItem $(if ($engine) { 'Engine: found' } else { 'Engine: not found' }) $null
    $engineInfo.Enabled = $false
    [void]$settingsMenu.MenuItems.Add($engineInfo)
    [void]$menu.MenuItems.Add($settingsMenu)
    [void]$menu.MenuItems.Add('-')
    [void]$menu.MenuItems.Add((New-MenuItem 'Exit' { $script:AppContext.ExitThread() }))
    $old = $script:Notify.ContextMenu
    $script:Notify.ContextMenu = $menu
    if ($old) { $old.Dispose() }
    Update-Tooltip
}

if (-not $NoRun) {
    $mutex = New-Object System.Threading.Mutex($false, 'GeminiImagenTray')
    try { if (-not $mutex.WaitOne(0)) { exit } } catch [System.Threading.AbandonedMutexException] {}

    $script:LastOutput = $null
    $script:Notify = New-Object System.Windows.Forms.NotifyIcon
    $script:Notify.Icon = New-TrayIcon
    $script:Notify.Visible = $true
    $script:Notify.Add_MouseClick({
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            try { Invoke-CreateImage } catch { Show-Message $_.Exception.Message 'Error' }
        }
    })
    $script:Notify.Add_BalloonTipClicked({ if ($script:LastOutput) { Open-Path $script:LastOutput } })
    Build-Menu

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 1000
    $timer.Add_Tick({ try { Step-Jobs } catch {} })
    $timer.Start()

    $script:AppContext = New-Object System.Windows.Forms.ApplicationContext
    [System.Windows.Forms.Application]::Run($script:AppContext)

    $timer.Stop(); $timer.Dispose()
    foreach ($job in @($script:Jobs)) { try { if ($job.Process -and -not $job.Process.HasExited) { $job.Process.Kill() } } catch {} }
    $script:Notify.Visible = $false
    $script:Notify.Dispose()
    try { Add-Type -Name Native -Namespace GeminiImagenTray -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool DestroyIcon(System.IntPtr handle);'; [void][GeminiImagenTray.Native]::DestroyIcon($script:IconHandle) } catch {}
    $mutex.ReleaseMutex()
}
