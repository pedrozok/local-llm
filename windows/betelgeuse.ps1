# Starts Qwen4-35B-A3B with Betelgeuse 0.10.0 (a llama.cpp fork tuned for
# 12 GB cards) and its Sagittarius-A DFlash2 draft, on the UD-IQ4_XS files
# setup.ps1 put in C:\models\qwen4 ($env:MODELS_DIR to change it). The first
# run downloads Betelgeuse (0.5 GB) and the draft (0.2 GB), checking each SHA-256.
# An experiment beside serve.ps1: same port, model name and thinking level, so
# bench.ps1 measures both the same way. Run one at a time.
#   .\betelgeuse.ps1                      draft on, 2800 MB expert cache, 32K context
#   .\betelgeuse.ps1 -NoDraft             ordinary decode, to measure the draft's gain
#   .\betelgeuse.ps1 -Cache 3300          a bigger expert cache
#   .\betelgeuse.ps1 -Extra '--port','8081'   other bel-server flags
#
# Betelgeuse publishes Windows builds for SM86 (RTX 30) only, compile-tested and
# never run on a GPU by its developer. They carry PTX, which the driver compiles
# for this RTX 5070 (SM120) on first use: the first start and first answers can
# take minutes, and Blackwell-specific kernels are not used. A source build with
# -DCMAKE_CUDA_ARCHITECTURES=120 would have them.
param(
    [string]$Quant = "UD-IQ4_XS",
    [int]$Cache = 2800,
    [int]$CpuMoe = 25,
    [int]$Context = 32768,
    [switch]$NoDraft,
    [string[]]$Extra = @()
)
$ErrorActionPreference = "Stop"
$dir = if ($env:MODELS_DIR) { $env:MODELS_DIR } else { "C:\models\qwen4" }

function Get-Verified([string]$Url, [string]$Path, [long]$Size, [string]$Sha) {
    if (-not (Test-Path $Path) -or (Get-Item $Path).Length -ne $Size) {
        for ($i = 1; ; $i++) {
            curl.exe -fL -C - --speed-limit 1000000 --speed-time 30 -o $Path $Url
            if ($LASTEXITCODE -eq 0) { break }
            if ($i -ge 20) { throw "Download of $Path kept failing." }
            Write-Host "Resuming $Path..."
        }
    }
    $hash = (Get-FileHash $Path -Algorithm SHA256).Hash.ToLower()
    if ($hash -ne $Sha) { throw "Checksum mismatch for $Path; delete it and run again." }
}

# Its installer picks CUDA 13.5 from driver 620 and CUDA 12.4 below; so does this.
$driver = (nvidia-smi --query-gpu=driver_version --format=csv,noheader | Select-Object -First 1).Trim()
$cuda = if ([version]$driver -ge [version]"620.0") { "cuda13" } else { "cuda12" }
$version = "0.10.0"
$zips = @{
    cuda13 = @(491695067, "73e229cd4c0fe68d58cd44fc83b61b4e65a313f99d05c76b06a4b527709db11e")
    cuda12 = @(517889294, "670a01559ecb82303341969655f90af24f0b095cbfab3922e205df70b1bdc553")
}
$install = "$dir\betelgeuse-$version-$cuda"
$server = "$install\bin\bel-server.exe"
if (-not (Test-Path $server)) {
    $zip = "betelgeuse-$version-windows-x86_64-$cuda.zip"
    New-Item -ItemType Directory -Force "$dir\downloads" | Out-Null
    Write-Host "Downloading Betelgeuse $version ($cuda)..."
    Get-Verified "https://github.com/Betelgeuse-AI/Betelgeuse/releases/download/v$version/$zip" `
        "$dir\downloads\$zip" $zips[$cuda][0] $zips[$cuda][1]
    Expand-Archive "$dir\downloads\$zip" $install -Force
}

$draft = "$dir\Qwen4-35B-A3B-DFlash2-MXFP4.gguf"
if (-not $NoDraft -and -not (Test-Path $draft)) {
    Write-Host "Downloading the Sagittarius-A draft..."
    Get-Verified "https://huggingface.co/Betelgeuse-AI/sagittarius-a/resolve/main/Qwen4-35B-A3B-DFlash2-MXFP4.gguf" `
        $draft 221253280 "98f618f2a6a0483f091bf52c821af20cecca4f6077b85152c9fc5141f96dff68"
}

$model = "$dir\Qwen4-35B-A3B-$Quant-00001-of-00002.gguf"
$table = "$dir\Qwen4-35B-A3B-$Quant-00002-of-00002.gguf"
if (-not (Test-Path $model)) { throw "$model not found: run .\setup.ps1 -Quant $Quant first." }

# The developer's settings for a 12 GB RTX 3060 with 16 GB of RAM (GPU-resident
# KV, the profile of its fastest numbers): the experts of the first 25 layers
# and the up/down experts of layer 25 pinned in system memory, run on the CPU,
# the rest on the GPU with a 2800 MB cache of the most used experts; the n-gram
# table read from the SSD row by row. Windows keeps part of the card for the
# desktop, so the cache may need lowering here.
$placement = @(
    "--n-cpu-moe", $CpuMoe,
    "-ot", "blk\.$CpuMoe\.ffn_(up|down)_exps\.weight=CPU,per_layer_token_embd\.weight=CPU",
    "--moe-cache-mib", $Cache, "--moe-cache-cpu-share", "0"
)
$spec = @()
if (-not $NoDraft) {
    $spec = @(
        "--spec-type", "draft-dflash2", "-md", $draft, "-ngld", "99", "-ctkd", "bf16", "-ctvd", "bf16",
        "--spec-draft-n-ubatch", "64", "--spec-draft-n-max", "7", "--spec-draft-n-min", "1",
        "--spec-draft-p-min", "0", "--spec-draft-adaptive", "--spec-verify", "batched",
        "--cuda-graph-min-free-mib", "96"
    )
}

# Keeps the kernels the driver compiles from PTX (4 GB is the most it allows),
# so later starts skip the compilation.
$env:CUDA_CACHE_MAXSIZE = "4294967296"
$env:LLAMA_ARG_CHAT_TEMPLATE_KWARGS = '{"reasoning_effort":"low"}'

$what = if ($NoDraft) { "no draft" } else { "the DFlash2 draft" }
Write-Host "Betelgeuse $version ($cuda): $Quant with a $Cache MB expert cache, $what, $Context tokens of context"
& $server `
    -m $model --ple $table `
    --alias qwen4-35b-a3b `
    --host 127.0.0.1 --port 8080 `
    -c $Context -b 512 -ub 512 --prefill-ubatch 4096 -np 1 `
    -ngl 99 -fa on -ctk q4_0 -ctv q4_0 -kvu -t 8 `
    --load-mode none --lazy-mode on --cache-ram 0 --no-warmup --fit off `
    @placement @spec `
    --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 `
    @Extra
