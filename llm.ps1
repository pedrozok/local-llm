# Installs and serves the local models listed in catalog.json on a Windows PC
# with an NVIDIA GPU. .\llm.ps1 help lists the commands.
param(
    [Parameter(Position = 0)][string]$Command = "help",
    [Parameter(Position = 1)][string]$Target,
    [Parameter(Position = 2, ValueFromRemainingArguments = $true)][string[]]$Rest = @(),
    [string]$ModelsDir = $(if ($env:MODELS_DIR) { $env:MODELS_DIR } else { "C:\models" }),
    [string]$DataDir = $(if ($env:DATA_DIR) { $env:DATA_DIR } else { Join-Path $env:LOCALAPPDATA "local-llm" }),
    [string]$From,
    [switch]$Offline,
    [string]$Mode = "work",
    [string]$Machine = "pc",
    [string]$Context = "64K",
    [int]$Port = 8080,
    [switch]$Lan,
    [switch]$DryRun,
    [string[]]$EngineArgs = @()
)
$ErrorActionPreference = "Stop"
$usage = @"
Usage: .\llm.ps1 COMMAND [options]

Commands:
  list                      the models, what suits this PC and what is installed
  setup MODEL[:BUILD]       install Strata and the model, and prepare it
  serve MODEL[:BUILD]       start the model's server; Ctrl+C stops it
  mirror DEST [MODEL...]    copy the catalog's files and engines to DEST,
                            e.g. a folder on an external drive
  verify [MODEL...]         check installed files against their checksums

Options:
  -ModelsDir DIR   model files (default: MODELS_DIR, else C:\models)
  -DataDir DIR     engines, caches and logs (default: DATA_DIR, else
                   %LOCALAPPDATA%\local-llm)
  -From DIR        setup, mirror: copy from a folder made by mirror first
  -Offline         setup, mirror: never download
  -Mode MODE       the catalog profile to use (default: work)
  -Context TOKENS  serve: context size, e.g. 32K (default: 64K)
  -Port PORT       serve: port (default: 8080)
  -Lan             serve: listen on the network, with an API key
  -DryRun          serve: print the command instead of running it
  -EngineArgs ...  serve: extra Strata engine flags, e.g. '--ram-keep-gib','8'
"@

$catalogPath = if ($env:LLM_CATALOG) { $env:LLM_CATALOG } else { Join-Path $PSScriptRoot "catalog.json" }
$hf = if ($env:HF_ENDPOINT) { $env:HF_ENDPOINT } else { "https://huggingface.co" }
$catalog = Get-Content $catalogPath -Raw -Encoding UTF8 | ConvertFrom-Json
$ledger = Join-Path $DataDir "verified.tsv"
$curl = if (Get-Command curl.exe -ErrorAction SilentlyContinue) { "curl.exe" } else { "curl" }

function Get-Size([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) { (Get-Item -LiteralPath $Path -Force).Length } else { -1 }
}

function Get-LedgerLine([string]$Path, [string]$Sha) {
    $f = Get-Item -LiteralPath $Path -Force
    "$($f.FullName)`t$($f.Length)`t$($f.LastWriteTimeUtc.Ticks)`t$Sha"
}

function Test-Verified([string]$Path, [string]$Sha) {
    (Test-Path $ledger) -and ((Get-Content $ledger) -ccontains (Get-LedgerLine $Path $Sha))
}

function Test-Sum([string]$Path, [string]$Sha) {
    Write-Host "Checking $(Split-Path $Path -Leaf)..."
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Sha) { return $false }
    New-Item -ItemType Directory -Force $DataDir | Out-Null
    Add-Content $ledger (Get-LedgerLine $Path $Sha)
    return $true
}

function Get-Download([string]$Url, [string]$Path) {
    $name = Split-Path $Path -Leaf
    if ($Offline) { throw "$name is not available locally and -Offline is set" }
    Write-Host "Downloading $name..."
    # Windows PowerShell turns a program's redirected messages into errors.
    $ErrorActionPreference = "Continue"
    # Downloads sometimes stall without dropping the connection, so a transfer
    # under 1 MB/s for 30 s is restarted from where it stopped.
    for ($i = 1; ; $i++) {
        & $curl -fL -C - --speed-limit 1000000 --speed-time 30 -o $Path $Url
        if ($LASTEXITCODE -eq 0) { return }
        if ($i -ge 20) { throw "download of $Url kept failing" }
        Write-Host "Resuming $name..."
        Start-Sleep 2
    }
}

function Get-FilePath([string]$Root, $File) {
    Join-Path (Join-Path $Root $File.repo) $File.path
}

# Puts a catalog file under a root folder, from a local copy with the same
# checksum if there is one, else from Hugging Face, and checks it.
function Install-File([string]$Root, $File) {
    $dest = Get-FilePath $Root $File
    $have = Get-Size $dest
    if ($have -eq $File.size) {
        if ((Test-Verified $dest $File.sha256) -or (Test-Sum $dest $File.sha256)) { return }
        Write-Host "$dest does not match its checksum; fetching it again."
        Remove-Item -LiteralPath $dest
    } elseif ($have -gt $File.size) {
        Remove-Item -LiteralPath $dest
    }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null

    $source = $null
    foreach ($same in $catalog.files | Where-Object { $_.sha256 -eq $File.sha256 }) {
        $places = @(Get-FilePath $ModelsDir $same)
        if ($From) { $places += Get-FilePath (Join-Path $From "Models") $same }
        $source = $places | Where-Object { $_ -ne $dest -and (Get-Size $_) -eq $File.size } | Select-Object -First 1
        if ($source) { break }
    }
    if ($source) {
        Write-Host "Copying $(Split-Path $dest -Leaf) from $(Split-Path $source)..."
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest }
        # A hard link costs no space, but needs both paths on one NTFS volume.
        try { New-Item -ItemType HardLink -Path $dest -Target $source | Out-Null }
        catch {
            Copy-Item -LiteralPath $source "$dest.part"
            Move-Item -LiteralPath "$dest.part" $dest
        }
    } else {
        Get-Download "$hf/$($File.repo)/resolve/main/$($File.path)" $dest
    }
    if (-not (Test-Sum $dest $File.sha256)) { throw "$dest does not match its checksum: delete it and run this again" }
}

function Install-Archive($Engine, [string]$Path) {
    $name = Split-Path $Path -Leaf
    if ((Get-Size $Path) -eq $Engine.size -and (Test-Verified $Path $Engine.sha256)) { return }
    if ((Get-Size $Path) -ne $Engine.size) {
        New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
        $archived = if ($From) { Join-Path $From "Engines/$($Engine.id)/$($Engine.version)/$name" }
        if ($archived -and (Test-Path -LiteralPath $archived)) { Copy-Item -LiteralPath $archived $Path }
        else { Get-Download $Engine.url $Path }
    }
    if (-not (Test-Sum $Path $Engine.sha256)) { throw "$Path does not match its checksum: delete it and run this again" }
}

$engines = @($catalog.engines | Where-Object { $_.id -eq "strata" -and $_.os -eq "windows" })
$strataDir = Join-Path $DataDir "engines/strata-$($engines[0].version)"
$strataCmd = Join-Path $strataDir "control/bin/strata.cmd"
# The server runs on Python itself: strata.cmd would ask to confirm Ctrl+C.
$python = Join-Path $strataDir "control/python/python.exe"
# Written once every part is in place, so an interrupted setup starts over.
$strataDone = Join-Path $strataDir "installed"

# Runs a block with the environment Strata needs, and puts the old one back.
function Invoke-WithStrata([hashtable]$Extra, [scriptblock]$Run) {
    $vars = @{
        # Strata keeps its settings and logs under these folders.
        LOCALAPPDATA = Join-Path $strataDir "data"; APPDATA = Join-Path $strataDir "data/roaming"
        # This script downloads and checks every file; Strata itself never does.
        STRATA_NO_ACQUIRE = "1"; STRATA_NO_AUTO_UPDATE = "1"; STRATA_UPDATE_CHECK = "0"
        PYTHONUTF8 = "1"; PYTHONUNBUFFERED = "1"; PYTHONNOUSERSITE = "1"; PYTHONHOME = $null; PYTHONPATH = $null
    }
    foreach ($name in $Extra.Keys) { $vars[$name] = $Extra[$name] }
    $old = @{}
    foreach ($name in $vars.Keys) {
        $old[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $vars[$name])
    }
    # As in Get-Download.
    $ErrorActionPreference = "Continue"
    try { & $Run }
    finally { foreach ($name in $old.Keys) { [Environment]::SetEnvironmentVariable($name, $old[$name]) } }
}

function Install-Strata {
    if (Test-Path $strataDone) { return }
    foreach ($e in $engines) {
        $archive = Join-Path $DataDir "downloads/$(Split-Path $e.url -Leaf)"
        Install-Archive $e $archive
        Write-Host "Installing $(Split-Path $archive -Leaf) in $strataDir"
        if ($archive -like "*.zip") {
            Expand-Archive -LiteralPath $archive (Join-Path $strataDir "control") -Force
        } else {
            New-Item -ItemType Directory -Force (Join-Path $strataDir "data") | Out-Null
            Invoke-WithStrata @{} { & $strataCmd components install-file $archive | Out-Host }
            if ($LASTEXITCODE -ne 0) { throw "Strata did not accept $(Split-Path $archive -Leaf)" }
        }
        Remove-Item -LiteralPath $archive
    }
    Set-Content $strataDone $engines[0].version
}

function Get-ModelFolder($Spec) { Split-Path (Get-FilePath $ModelsDir $Spec.Files[0]) }

# The settings Strata saved for these model files when setup prepared them.
function Find-SavedConfig($Spec) {
    $folder = [IO.Path]::GetFullPath((Get-ModelFolder $Spec))
    foreach ($file in Get-ChildItem (Join-Path $strataDir "data/Strata/install") -Filter "strata-*.json" -ErrorAction SilentlyContinue) {
        $config = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($config.own_gguf_dir -eq $folder) { return $config }
    }
}

# Strata reads part of the model from a copy in its own layout, which this
# writes next to the models. It takes about a minute, and less when repeated.
function Initialize-Model($Spec) {
    $strata = $Spec.Model.strata
    $flags = @("--yes", "--no-start", "--family", $strata.family, "--model", $Spec.Build, "--context", "65536", "--vision", "no",
        "--gguf-dir", (Get-ModelFolder $Spec), "--data-dir", (Join-Path $ModelsDir "strata/$($Spec.Model.id)"))
    # Files other than the publisher's own need a name, so Strata keeps them apart.
    if ($strata.custom) { $flags += @("--custom-label", "$($Spec.Model.id)-$($Spec.Build)") }
    Write-Host "Preparing the model for Strata. The first time takes a minute or more..."
    $log = Join-Path $strataDir "prepare.log"
    # STRATA_NO_ACQUIRE would also refuse the preparation, so a proxy that leads
    # nowhere keeps this step off the network instead.
    $nowhere = "http://127.0.0.1:9"
    Invoke-WithStrata @{ STRATA_NEED_ENGINE = "1"; STRATA_NO_ACQUIRE = $null; HTTP_PROXY = $nowhere; HTTPS_PROXY = $nowhere } { & $strataCmd install @flags *> $log }
    if ($LASTEXITCODE -ne 0 -or -not (Find-SavedConfig $Spec)) {
        Get-Content $log -Tail 20 | Write-Host
        throw "Strata could not prepare $($Spec.Model.id) $($Spec.Build); the full log is $log"
    }
}

function Get-DraftPack($Spec) { Join-Path $ModelsDir "strata/$($Spec.Model.id)/dflash2/$($Spec.Model.strata.draft.path)" }

# The small model that guesses the next words, which makes answers faster.
# Strata reads it in its own format, which its converter always writes the same.
function Install-Draft($Spec) {
    $pack = Get-DraftPack $Spec
    $want = $Spec.Model.strata.draft
    if ((Get-Size $pack) -eq $want.size -and ((Test-Verified $pack $want.sha256) -or (Test-Sum $pack $want.sha256))) { return }
    foreach ($f in $Spec.Draft) { Install-File $ModelsDir $f }
    Write-Host "Converting the draft model for Strata..."
    New-Item -ItemType Directory -Force (Split-Path $pack) | Out-Null
    $weights, $about = "model.safetensors", "config.json" | ForEach-Object { $name = $_; Get-FilePath $ModelsDir ($Spec.Draft | Where-Object { $_.path -eq $name }) }
    Invoke-WithStrata @{} { & $python (Join-Path $strataDir "control/tools/dflash2_pack.py") $weights $about $pack --q4_0 --q4_0-selector | Out-Host }
    if ((Get-Size $pack) -ne $want.size -or -not (Test-Sum $pack $want.sha256)) { throw "Strata could not convert the draft model of $($Spec.Model.id)" }
}

# Adds engine flags to a list. A flag given again replaces the earlier one.
function Merge-Flags([string[]]$Flags, [string[]]$More) {
    $result = [Collections.Generic.List[string]]@($Flags | Where-Object { $_ })
    $More = @($More | Where-Object { $_ })
    for ($i = 0; $i -lt $More.Count; $i++) {
        if ($More[$i] -notlike "--*") { $result.Add($More[$i]); continue }
        $at = $result.IndexOf($More[$i])
        if ($at -ge 0) {
            $result.RemoveAt($at)
            while ($at -lt $result.Count -and $result[$at] -notlike "--*") { $result.RemoveAt($at) }
        }
        $result.Add($More[$i])
    }
    $result
}

function Get-Model([string]$Id) {
    $found = $catalog.models | Where-Object { $_.id -eq $Id }
    if (-not $found) { throw "no model '$Id' in the catalog (.\llm.ps1 list shows them)" }
    $found
}

# The model, build and profile flags of MODEL[:BUILD] on this machine.
function Resolve-Spec {
    if (-not $Target) { throw "name a model (.\llm.ps1 list shows them)" }
    $id, $want = $Target -split ":", 2
    $model = Get-Model $id
    $prof = $model.profiles | Where-Object { $_.machine -eq $Machine -and $_.mode -eq $Mode -and $_.engine -eq "strata" } | Select-Object -First 1
    if (-not $prof -and -not $want) { throw "$id has no $Mode profile for $Machine; name a build to try it anyway (.\llm.ps1 list shows them)" }
    $build = if ($want) { $want } else { $prof.build }
    $files = @($catalog.files | Where-Object { $_.model -eq $id -and $_.build -eq $build })
    if (-not $files) { throw "$id has no build $build (.\llm.ps1 list shows them)" }
    [pscustomobject]@{
        Model = $model; Build = $build; Files = $files
        Draft = @($catalog.files | Where-Object { $_.model -eq $id -and $_.build -eq "strata-draft" })
        Flags = @(if ($prof -and $prof.build -eq $build) { $prof.args })
    }
}

function Get-ApiKey {
    if ($env:LLM_API_KEY) { return $env:LLM_API_KEY }
    $file = Join-Path $DataDir "api-key"
    if (-not (Test-Path $file)) {
        New-Item -ItemType Directory -Force $DataDir | Out-Null
        $bytes = New-Object byte[] 24
        $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
        $rng.GetBytes($bytes)
        Set-Content $file (($bytes | ForEach-Object { $_.ToString("x2") }) -join "") -NoNewline
    }
    Get-Content $file -Raw
}

function Show-List {
    "This PC: $Machine. Models in $ModelsDir"
    foreach ($m in $catalog.models) {
        ""
        "$($m.id) - $($m.name) ($($m.license))"
        "  $($m.about)"
        $profiles = @($m.profiles | Where-Object { $_.machine -eq $Machine })
        if (-not $profiles) { "  no profile for this PC" }
        foreach ($p in $profiles) {
            "  $($p.mode) mode: $($p.build) with $($p.engine)$(if (-not $p.tested) { ', untested' })"
        }
        foreach ($g in $catalog.files | Where-Object { $_.model -eq $m.id -and $_.build -notlike "*-draft" } | Group-Object build) {
            $missing = $g.Group | Where-Object { (Get-Size (Get-FilePath $ModelsDir $_)) -ne $_.size }
            "  {0,-12} {1,6:n1} GB{2}" -f $g.Name, (($g.Group | Measure-Object size -Sum).Sum / 1e9), $(if (-not $missing) { "  installed" })
        }
    }
}

function Invoke-Setup {
    $s = Resolve-Spec
    Write-Host "$Target ($($s.Build)) with strata, into $ModelsDir"
    Install-Strata
    foreach ($f in $s.Files) { Install-File $ModelsDir $f }
    Initialize-Model $s
    if ($s.Draft) { Install-Draft $s }
    Write-Host "`nReady: .\llm.ps1 serve $Target"
}

function Invoke-Serve {
    $s = Resolve-Spec
    $missing = $s.Files | Where-Object { (Get-Size (Get-FilePath $ModelsDir $_)) -ne $_.size } | Select-Object -First 1
    $saved = Find-SavedConfig $s
    if (-not $DryRun) {
        if ($missing) { throw "$($missing.path) is missing in ${ModelsDir}: run .\llm.ps1 setup $Target with the same -ModelsDir" }
        if (-not (Test-Path $strataDone) -or -not $saved -or ($s.Draft -and -not (Test-Path (Get-DraftPack $s)))) { throw "Strata is not set up for this build: run .\llm.ps1 setup $Target" }
    }
    $tokens = if ($Context -match "^(\d+)[Kk]$") { [int]$Matches[1] * 1024 } else { [int]$Context }
    $address = if ($Lan) { "0.0.0.0" } else { "127.0.0.1" }

    # Start from the settings setup saved, then the catalog's, then the user's.
    $config = if ($saved) { $saved } else { [pscustomobject]@{ args = @() } }
    $run = Join-Path $strataDir "run/$($s.Model.id)-$($s.Build)"
    $flags = Merge-Flags $config.args (@("--max-context", "$tokens") + @($s.Model.strata.args))
    $flags = Merge-Flags $flags $s.Flags
    $flags = Merge-Flags $flags $EngineArgs
    $settings = @{ args = @($flags); model_name = $s.Model.served; log = (Join-Path $run "engine.log") }
    foreach ($p in $s.Model.strata.config.PSObject.Properties) { $settings[$p.Name] = $p.Value }
    foreach ($name in $settings.Keys) { $config | Add-Member $name $settings[$name] -Force }
    $configPath = Join-Path $run "serve.json"
    $words = @((Join-Path $strataDir "control/strata.py"), "serve", "--config", $configPath, "--host", $address, "--port", $Port)

    Write-Host "$($s.Model.id) $($s.Build) ($Mode mode on $Machine) at http://${address}:$Port/v1, model name $($s.Model.served)"
    if ($Lan) { Write-Host "Other machines: http://<this PC's address>:$Port/v1 with API key $(Get-ApiKey)" }
    if ($DryRun) { "$python $words"; "Engine flags: $flags"; return }
    New-Item -ItemType Directory -Force $run | Out-Null
    [IO.File]::WriteAllText($configPath, ($config | ConvertTo-Json -Depth 20))
    $secret = @{}
    if ($Lan) { $secret.STRATA_API_KEY = Get-ApiKey }
    Invoke-WithStrata $secret { & $python @words }
}

function Invoke-Verify {
    $ids = @($Target) + $Rest | Where-Object { $_ }
    foreach ($id in $ids) { Get-Model $id | Out-Null }
    $bad = @()
    foreach ($f in $catalog.files | Where-Object { -not $ids -or $ids -contains $_.model }) {
        $path = Get-FilePath $ModelsDir $f
        if ((Test-Path -LiteralPath $path) -and -not ((Get-Size $path) -eq $f.size -and (Test-Sum $path $f.sha256))) { $bad += $path }
    }
    if ($bad) { throw "these files do not match their checksums; delete them and run setup again: $($bad -join ', ')" }
    Write-Host "All installed files match."
}

function Invoke-Mirror {
    if (-not $Target) { throw "name the destination folder, e.g. .\llm.ps1 mirror E:\AI" }
    foreach ($id in $Rest) { Get-Model $id | Out-Null }
    # A file several builds share is stored once; setup -From finds it by its
    # checksum.
    $files = $catalog.files | Where-Object { -not $Rest -or $Rest -contains $_.model } | Group-Object sha256 | ForEach-Object { $_.Group[0] }
    Write-Host ("Mirroring {0:n1} GB of models to {1}" -f (($files | Measure-Object size -Sum).Sum / 1e9), $Target)
    foreach ($f in $files) { Install-File (Join-Path $Target "Models") $f }
    foreach ($e in $catalog.engines) {
        Install-Archive $e (Join-Path $Target "Engines/$($e.id)/$($e.version)/$(Split-Path $e.url -Leaf)")
    }
    Write-Host "Mirror complete: $Target"
}

switch ($Command) {
    "list" { Show-List }
    "setup" { Invoke-Setup }
    "serve" { Invoke-Serve }
    "mirror" { Invoke-Mirror }
    "verify" { Invoke-Verify }
    "help" { $usage }
    default { throw "unknown command $Command (.\llm.ps1 help lists them)" }
}
