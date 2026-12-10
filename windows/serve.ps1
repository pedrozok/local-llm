# Starts Qwen4-35B-A3B with llama.cpp on an NVIDIA GPU. All experts stay in
# system memory and the GPU keeps the most used ones in a cache, which Unsloth
# measured about 2x faster than a fixed split. Reads llama.cpp and the models
# setup.ps1 put in C:\models\qwen4 ($env:MODELS_DIR to change it). WSL reaches
# it at http://localhost:8080 with mirrored networking (see README.md).
#   .\serve.ps1                                   UD-IQ4_XS, 7000 MB expert cache
#   .\serve.ps1 -Quant UD-Q4_K_XL                 the best build, if RAM allows
#   .\serve.ps1 -Cache 8000                       a bigger expert cache
#   .\serve.ps1 -CpuMoe 28                        a fixed split instead: the experts
#                                                 of 28 layers in system memory
#   .\serve.ps1 -Context 65536                    longer context
#   .\serve.ps1 -Extra '--port','8081'            other llama-server flags
param(
    [string]$Quant = "UD-IQ4_XS",
    [int]$Cache = 7000,
    [int]$CpuMoe = -1,
    [int]$Context = 32768,
    [string[]]$Extra = @()
)
$ErrorActionPreference = "Stop"
$dir = if ($env:MODELS_DIR) { $env:MODELS_DIR } else { "C:\models\qwen4" }

# 7000 MB is an untested starting point for a 12 GB card: about 1.5 GB of
# non-expert weights, 0.6 GB of MTP head and 2 to 3 GB of KV cache, buffers
# and the Windows desktop leave roughly that much. Raise it in 500 MB steps
# until the start fails with out of memory, and keep the last that started.
if ($CpuMoe -ge 0) {
    $placement = @("--n-cpu-moe", $CpuMoe)
    $what = "the experts of $CpuMoe layers in system memory"
} else {
    $placement = @("--cpu-moe", "--moe-cache-mib", $Cache)
    $what = "a $Cache MB expert cache on the GPU"
}

$server = Get-ChildItem "$dir\llama.cpp" -Recurse -Filter llama-server.exe | Select-Object -First 1
if (-not $server) { throw "llama-server.exe not found: run .\setup.ps1 first." }
$model = "$dir\Qwen4-35B-A3B-$Quant-00001-of-00002.gguf"
if (-not (Test-Path $model)) { throw "$model not found: run .\setup.ps1 -Quant $Quant first." }

# Windows PowerShell strips the quotes of a JSON argument to a native program,
# so the thinking level goes through llama-server's environment variable.
$env:LLAMA_ARG_CHAT_TEMPLATE_KWARGS = '{"reasoning_effort":"low"}'

Write-Host "$Quant with $what, $Context tokens of context"
& $server.FullName `
    -m $model `
    --alias qwen4-35b-a3b `
    --host 127.0.0.1 --port 8080 `
    -ngl 99 @placement -t 8 `
    --load-mode mmap --lazy-mode on `
    -ot per_layer_token_embd=CPU `
    --no-mmproj `
    -c $Context -np 1 `
    -fa on -ctk q8_0 -ctv q8_0 `
    --spec-type draft-mtp --spec-draft-n-max 2 `
    --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 `
    @Extra
