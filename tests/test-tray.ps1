# Logic checks for tray.ps1. They use a throwaway settings folder and never start the tray or a generation.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$realAppData = $env:APPDATA
$sandbox = Join-Path ([IO.Path]::GetTempPath()) ('gimt_test_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $sandbox | Out-Null
$env:APPDATA = $sandbox
$failed = 0
function Check([string]$Name, [bool]$Ok) { if ($Ok) { Write-Host "PASS $Name" } else { Write-Host "FAIL $Name"; $script:failed++ } }
try {
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'tray.ps1'), [ref]$null, [ref]$errors)
    Check 'tray.ps1 parses' ($errors.Count -eq 0)
    . (Join-Path $repo 'tray.ps1') -NoRun

    $s = Get-Settings
    Check 'defaults: auto aspect, one image' ($s.aspect -eq 'Auto' -and $s.count -eq 1 -and $s.outputDir -like '*Gemini Imagen')
    $s.aspect = '16:9'; $s.count = 3; Save-Settings $s
    $r = Get-Settings
    Check 'settings round trip' ($r.aspect -eq '16:9' -and $r.count -eq 3)

    Check 'argument quoting' ((ConvertTo-ArgumentString @('a b', 'c"d', 'e', '')) -eq '"a b" "c\"d" e ""')
    $spec = [pscustomobject]@{ Prompt = "- a red`r`nboat"; Aspect = '16:9'; Count = 2; References = @('C:\a b\ref.png'); Output = 'C:\out dir' }
    $a = New-ImagenArguments $spec
    Check 'arguments carry options and refs' (($a -join '|') -eq '--json|-o|C:\out dir|-n|2|-a|16:9|-r|C:\a b\ref.png|--|- a red boat')
    $spec.Aspect = 'Auto'
    Check 'auto aspect adds no flag' (-not (New-ImagenArguments $spec).Contains('-a'))

    $json = '{"results":[{"output":"C:\\x\\a.png","error":null}],"note":null}'
    $ok = @(ConvertFrom-ImagenOutput ("queued 1 job(s)`n" + $json))
    Check 'result line is parsed' ($ok.Count -eq 1 -and $ok[0].output -eq 'C:\x\a.png')
    Check 'no JSON gives null' ($null -eq (ConvertFrom-ImagenOutput 'boom'))

    1..35 | ForEach-Object { Add-HistoryEntry "p$_" "C:\f$_.png" }
    $h = @(Get-HistoryEntries)
    Check 'history keeps the newest 30' ($h.Count -eq 30 -and $h[0].prompt -eq 'p35')

    $fake = Join-Path $sandbox 'engine'; New-Item -ItemType Directory -Path (Join-Path $fake 'cli-mcp\scripts') -Force | Out-Null
    Check 'engine folder is rejected without imagen.mjs' (-not (Test-EngineDir $fake))
    Set-Content -LiteralPath (Join-Path $fake 'cli-mcp\scripts\imagen.mjs') -Value '//'
    $s.engineDir = $fake; Save-Settings $s
    Check 'engine folder is found from settings' ((Find-EngineDir (Get-Settings)) -eq (Resolve-Path $fake).Path)

    $text = Get-Content -LiteralPath (Join-Path $repo 'tray.ps1') -Raw -Encoding UTF8
    Check 'no Hangul in tray.ps1' ($text -notmatch '[\uAC00-\uD7A3]')
} finally {
    $env:APPDATA = $realAppData
    if ($sandbox -like '*gimt_test_*') { Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue }
}
if ($failed) { Write-Host "$failed failed"; exit 1 }
Write-Host 'all passed'
