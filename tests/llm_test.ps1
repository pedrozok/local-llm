# Tests llm.ps1 against a small made-up catalog, without network or real models.
$ErrorActionPreference = "Stop"
$llm = Join-Path (Split-Path $PSScriptRoot) "llm.ps1"
$t = Join-Path ([IO.Path]::GetTempPath()) "llm-test-$PID"
$script:failed = 0

function Check([string]$Name, [scriptblock]$Test) {
    $ok = try { [bool](& $Test) } catch { Write-Host "     $_"; $false }
    if ($ok) { Write-Host "ok   $Name" } else { Write-Host "FAIL $Name"; $script:failed++ }
}
function Fails([scriptblock]$Run, [string]$Message) {
    try { & $Run *> $null; $false } catch { "$_" -like "*$Message*" }
}
function Put([string]$Path, [string]$Text) {
    New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
    Set-Content $Path $Text -NoNewline
}
function Url([string]$Path) { "file://" + ((Get-Item $Path).FullName -replace "\\", "/" -replace "^(?=[A-Za-z]:)", "/") }
function Entry([string]$Build, [string]$Path, [string]$Model = "m") {
    $f = "$t/hub/org/model/resolve/main/$Path"
    @{ model = $Model; build = $Build; repo = "org/model"; path = $Path; size = (Get-Item $f).Length; sha256 = (Get-FileHash $f).Hash.ToLower() }
}

try {
    Put "$t/hub/org/model/resolve/main/A/m-A-00001-of-00002.gguf" "core a"
    Put "$t/hub/org/model/resolve/main/A/m-A-00002-of-00002.gguf" "shared table"
    Put "$t/hub/org/model/resolve/main/B/m-B-00001-of-00002.gguf" "core bb"
    Put "$t/hub/org/model/resolve/main/B/m-B-00002-of-00002.gguf" "shared table"
    # A stand-in for Strata: it notes how it was called, and "install" saves
    # settings for the model folder, as the real one does.
    Put "$t/engine/bin/strata.cmd" (@'
@echo off
echo %* data=%LOCALAPPDATA% blocked=%STRATA_NO_ACQUIRE% proxy=%HTTPS_PROXY%>> "TEST\calls.txt"
if not "%1"=="install" exit /b 0
if exist "TEST\refuse" echo the reason& exit /b 3
:next
if "%~1"=="--model" set "build=%~2"
if "%~1"=="--gguf-dir" set "folder=%~2"
shift
if not "%~1"=="" goto next
set "install=%LOCALAPPDATA%\Strata\install"
if not exist "%install%" mkdir "%install%"
echo {"args":["--pack","p","--max-context","65536","--vram-reserve-mib","512"],"own_gguf_dir":"%folder:\=\\%"}> "%install%\strata-%build%.json"
'@ -replace "TEST", $t -replace "(?<!\r)\n", "`r`n")
    # Any program that fails will do for Strata's Python: it stands for a draft
    # model that could not be converted.
    New-Item -ItemType Directory "$t/engine/python" | Out-Null
    Copy-Item "$env:SystemRoot/System32/where.exe" "$t/engine/python/python.exe"
    Put "$t/hub/org/model/resolve/main/model.safetensors" "draft"
    Put "$t/hub/org/model/resolve/main/config.json" "about"
    Put "$t/pack" "converted"
    Compress-Archive "$t/engine/bin", "$t/engine/python" "$t/control.zip"
    Put "$t/engine.tar.gz" "engine"
    @{
        engines = @("$t/control.zip", "$t/engine.tar.gz" | ForEach-Object { @{ id = "strata"; version = "1"; os = "windows"; url = (Url $_); size = (Get-Item $_).Length; sha256 = (Get-FileHash $_).Hash.ToLower() } })
        models  = @(@{ id = "m"; name = "M"; served = "m-served"; license = "MIT"; about = "test"
                strata = @{ family = "fam"; args = @("--vram-reserve-mib", "1024", "--spill", "0"); config = @{ effort = "high" } }
                profiles = @(@{ machine = "pc"; mode = "work"; engine = "strata"; build = "A"; args = @("--from-profile", "7"); tested = $true }) },
            @{ id = "d"; name = "D"; served = "d-served"; license = "MIT"; about = "with a draft model"
                strata = @{ family = "fam"; args = @(); config = @{ drafting = "x" }; draft = @{ path = "d.pack"; size = 9; sha256 = (Get-FileHash "$t/pack").Hash.ToLower() } }
                profiles = @(@{ machine = "pc"; mode = "work"; engine = "strata"; build = "A"; args = @(); tested = $true }) })
        files   = @((Entry "A" "A/m-A-00001-of-00002.gguf"), (Entry "A" "A/m-A-00002-of-00002.gguf"), (Entry "B" "B/m-B-00001-of-00002.gguf"), (Entry "B" "B/m-B-00002-of-00002.gguf"),
            (Entry "A" "A/m-A-00001-of-00002.gguf" "d"), (Entry "strata-draft" "config.json" "d"), (Entry "strata-draft" "model.safetensors" "d"))
    } | ConvertTo-Json -Depth 6 | Set-Content "$t/catalog.json"
    $env:LLM_CATALOG = "$t/catalog.json"
    $env:HF_ENDPOINT = (Url "$t/hub")
    $env:MODELS_DIR = "$t/my models"
    $env:DATA_DIR = "$t/my data"

    Check "setup installs the engine and the build" { & $llm setup m *> $null; (Test-Path "$t/my models/org/model/A/m-A-00001-of-00002.gguf") -and (Test-Path "$t/my data/engines/strata-1/installed") }
    $calls = Get-Content "$t/calls.txt"
    Check "the engine comes from its archive, without downloads" { $calls[0] -like "components install-file *engine.tar.gz*blocked=1 *" }
    Check "the model is prepared off the network" { $calls[1] -like "install *--family fam --model A *my models*A*" -and $calls[1] -like "*blocked= proxy=http://127.0.0.1:9" }
    Check "Strata keeps its files in the data folder" { @($calls -like "*my data*engines*strata-1*data blocked=*").Count -eq 2 }
    Check "setup leaves the environment as it was" { $env:LOCALAPPDATA -notlike "*my data*" -and -not $env:HTTPS_PROXY -and -not $env:STRATA_NO_ACQUIRE }
    Remove-Item "$t/my data/engines/strata-1/installed", "$t/my data/engines/strata-1/control/bin/strata.cmd"
    Check "setup finishes an engine install that was interrupted" { & $llm setup m *> $null; (Test-Path "$t/my data/engines/strata-1/installed") -and (Test-Path "$t/my data/engines/strata-1/control/bin/strata.cmd") }
    Rename-Item "$t/hub/org/model/resolve/main/B/m-B-00002-of-00002.gguf" "hidden"
    Check "a second build reuses the shared file it already has" { & $llm setup m:B *> $null; (Get-Content "$t/my models/org/model/B/m-B-00002-of-00002.gguf") -eq "shared table" }
    Check "mirror stores a shared file once" { & $llm mirror "$t/drive" *> $null; (Test-Path "$t/drive/Models/org/model/A/m-A-00002-of-00002.gguf") -and -not (Test-Path "$t/drive/Models/org/model/B/m-B-00002-of-00002.gguf") }
    Check "setup works offline from a mirror" { & $llm setup m:B -From "$t/drive" -Offline -ModelsDir "$t/other" -DataDir "$t/other data" *> $null; (Test-Path "$t/other/org/model/B/m-B-00002-of-00002.gguf") -and (Test-Path "$t/other data/engines/strata-1/installed") }
    Check "offline setup without a source fails" { Fails { & $llm setup m -Offline -ModelsDir "$t/none" } "-Offline is set" }

    $line = & $llm serve m -DryRun -Context 32K -EngineArgs "--spill", "5" 6> $null | Out-String
    Check "serve uses the profile, on this machine only" { $line -like "*--from-profile 7*" -and $line -like "*--host 127.0.0.1*" }
    Check "the context is given in tokens" { $line -like "*--max-context 32768 *" -and $line -notlike "*65536*" }
    Check "the settings Strata saved are kept" { $line -like "*--pack p *" }
    Check "the catalog's flags replace Strata's own" { $line -like "*--vram-reserve-mib 1024*" -and $line -notlike "*512*" }
    Check "the user's flags replace the catalog's" { $line -like "*--spill 5*" -and $line -notlike "*--spill 0*" }
    Check "-Lan listens on the network with a key" { (& $llm serve m -DryRun -Lan 6>&1 | Out-String) -match "(?s)API key [0-9a-f]{48}.*--host 0\.0\.0\.0" }
    Check "serve refuses a build that is not installed" { Fails { & $llm serve m -ModelsDir "$t/none" } "is missing" }
    Check "serve refuses models Strata was not set up for" { Copy-Item -Recurse "$t/my models" "$t/moved"; Fails { & $llm serve m -ModelsDir "$t/moved" } "not set up for this build" }
    Put "$t/refuse" ""
    Check "setup reports a failed preparation" { Fails { & $llm setup m } "could not prepare m A" }
    Remove-Item "$t/refuse"
    Check "setup reports a draft model it could not convert" { (Fails { & $llm setup d } "could not convert the draft model of d") -and (Test-Path "$t/my models/org/model/model.safetensors") }
    Check "serve refuses a model without its draft" { Fails { & $llm serve d } "not set up for this build" }
    Put "$t/my models/strata/d/dflash2/d.pack" "converted"
    Check "setup keeps a draft model that is already converted" { & $llm setup d *> $null; $true }
    Check "list leaves the draft files out" { (& $llm list | Out-String) -notlike "*strata-draft*" }
    Check "an unknown build is refused" { Fails { & $llm serve m:C -DryRun } "no build C" }

    Check "verify passes on good files" { & $llm verify *> $null; $true }
    Set-Content "$t/my models/org/model/A/m-A-00001-of-00002.gguf" "core x" -NoNewline
    Check "verify finds a changed file" { Fails { & $llm verify } "do not match" }
    Check "setup replaces a changed file" { & $llm setup m *> $null; (Get-Content "$t/my models/org/model/A/m-A-00001-of-00002.gguf") -eq "core a" }
} finally {
    Remove-Item -Recurse -Force $t -ErrorAction SilentlyContinue
}
if ($script:failed) { Write-Host "$script:failed failed"; exit 1 }
Write-Host "all passed"
