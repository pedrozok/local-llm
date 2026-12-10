# Installs llama.cpp (CUDA 13.5 build) and downloads Qwen4-35B-A3B into
# C:\models\qwen4 ($env:MODELS_DIR to change it). Safe to rerun: finished files
# are checked, partial ones resume.
#   .\setup.ps1                      UD-IQ4_XS, the default
#   .\setup.ps1 -Quant UD-Q4_K_XL    another build
param([string]$Quant = "UD-IQ4_XS")
$ErrorActionPreference = "Stop"
$dir = if ($env:MODELS_DIR) { $env:MODELS_DIR } else { "C:\models\qwen4" }
New-Item -ItemType Directory -Force $dir | Out-Null

$builds = @{
    "UD-IQ3_XXS" = @(17214963808, "baf836c679dd4613b4a91948a70e9aa7ca7ce4f5195083f9e46b60b6c0cd9f30")
    "UD-Q3_K_XL" = @(19360743520, "8f74f0d5a9dda914c5dc2046249002d529cdbb84155559514921779d68b61810")
    "UD-IQ4_XS"  = @(20516282464, "9ac1d6d207656af457571f7acd06896f0af1a71c40cd14ea1c99d2c1d2bd1832")
    "UD-Q4_K_XL" = @(24719106144, "df7f699db92f4950ec820c89925eb40d912ea6a4c3f0388610b37ffe8a9421e6")
}
if (-not $builds.ContainsKey($Quant)) {
    throw "Quant must be one of: $($builds.Keys -join ', ')"
}

if (-not (Get-Command nvidia-smi -ErrorAction SilentlyContinue)) {
    throw "nvidia-smi not found: install the NVIDIA driver first (nvidia.com/drivers)."
}
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
$cuda = (nvidia-smi | Select-String "CUDA Version:\s*([\d.]+)").Matches[0].Groups[1].Value
if ([version]$cuda -lt [version]"13.5") {
    Write-Warning "The driver supports CUDA $cuda; this llama.cpp build needs 13.5 or newer. Update the NVIDIA driver."
}

function Get-Verified([string]$Url, [string]$Path, [long]$Size, [string]$Sha) {
    if (-not (Test-Path $Path) -or (Get-Item $Path).Length -ne $Size) {
        # Hugging Face and GitHub downloads sometimes stall without dropping the
        # connection, so a transfer under 1 MB/s for 30 s restarts where it stopped.
        for ($i = 1; ; $i++) {
            curl.exe -fL -C - --speed-limit 1000000 --speed-time 30 -o $Path $Url
            if ($LASTEXITCODE -eq 0) { break }
            if ($i -ge 20) { throw "Download of $Path kept failing." }
            Write-Host "Resuming $Path..."
        }
    }
    Write-Host "Checking $(Split-Path $Path -Leaf)..."
    $hash = (Get-FileHash $Path -Algorithm SHA256).Hash.ToLower()
    if ($hash -ne $Sha) { throw "Checksum mismatch for $Path; delete it and run setup.ps1 again." }
}

$tag = "b13077"
$gh = "https://github.com/ggml-org/llama.cpp/releases/download/$tag"
$zips = @(
    @("llama-$tag-bin-win-cuda-13.5-x64.zip", 235293162, "553194b3c8a9206aa686b2afe26b7f1ee8fe77194cd5ab6fb71888bcd37c4e09"),
    @("cudart-llama-bin-win-cuda-13.5-x64.zip", 426314199, "c2bf4cc202bfbaaa7a0b75f5082457c3811326947bb216059b72839d844e9cba")
)
New-Item -ItemType Directory -Force "$dir\downloads", "$dir\llama.cpp" | Out-Null
foreach ($z in $zips) {
    Get-Verified "$gh/$($z[0])" "$dir\downloads\$($z[0])" $z[1] $z[2]
    Expand-Archive "$dir\downloads\$($z[0])" "$dir\llama.cpp" -Force
}
$server = Get-ChildItem "$dir\llama.cpp" -Recurse -Filter llama-server.exe | Select-Object -First 1
if (-not $server) { throw "llama-server.exe not found after extracting llama.cpp." }
& $server.FullName --version

$hf = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/$Quant"
$core = "Qwen4-35B-A3B-$Quant-00001-of-00002.gguf"
$table = "Qwen4-35B-A3B-$Quant-00002-of-00002.gguf"
Get-Verified "$hf/$core" "$dir\$core" $builds[$Quant][0] $builds[$Quant][1]

# Every build's second file is the same n-gram table, so an existing copy is
# linked rather than downloaded again.
$existing = Get-ChildItem "$dir\Qwen4-35B-A3B-*-00002-of-00002.gguf" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not (Test-Path "$dir\$table") -and $existing) {
    New-Item -ItemType HardLink -Path "$dir\$table" -Target $existing.FullName | Out-Null
}
Get-Verified "$hf/$table" "$dir\$table" 11520258240 "419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4"

Write-Host ""
Write-Host "Done. Start it with:  .\serve.ps1 -Quant $Quant"
