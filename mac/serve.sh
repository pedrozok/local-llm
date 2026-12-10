#!/bin/sh
# Qwen4-35B-A3B with Splash, sized to the Mac's memory, from the models
# setup.sh downloaded to ~/models/qwen4-35b-a3b-gguf (MODELS_DIR to change it).
# Raises the GPU memory limit when it is not set, which asks for the password
# once per boot.
# Work mode (the default) leaves memory for other apps; MODE=focus ./serve.sh
# gives the model all it can take. Pick another build with QUANT, e.g.
# QUANT=UD-Q3_K_XL ./serve.sh
# Extra splash serve flags can be appended, e.g. ./serve.sh --max-context 64K
# Measured on the M4 Air at 8K context: UD-IQ2_S 38 to 54 tok/s, UD-IQ3_XXS
# 26 to 39, UD-Q3_K_XL 21 to 33; 32K costs about 2 tok/s on prose, 64K about 5.
# Thinking defaults to low: on 60 MATH-500 and MMLU-Pro questions UD-IQ3_XXS
# scored 90% at low, 88% at medium and 80% with thinking off.
dir=${MODELS_DIR:-$HOME/models/qwen4-35b-a3b-gguf}

# Only the 16 GB values are measured (a 16 GB MacBook Air M4): focus mode's
# 11600M is the most Splash starts with (12000M is refused), and work mode's
# UD-IQ2_S at 10000M runs as fast as UD-IQ3_XXS at 11600M (25 tok/s prose,
# 37 code) with 1.6 GB more left to other apps. Larger Macs keep the same 3072
# MB for macOS and 1712 MB of margin, and work mode 6 GB more for other apps:
# an untested starting point; if Splash refuses, append a smaller --max-memory.
mem=$(( $(sysctl -n hw.memsize) / 1048576 ))
limit=$((mem - 3072))
mode=${MODE:-work}
budget=
case "$mode/$mem" in
  focus/16384) budget=11600 build=UD-IQ3_XXS ;;
  work/16384) budget=10000 build=UD-IQ2_S ;;
  focus/*) budget=$((mem - 4784)) build=UD-Q3_K_XL ;;
  work/*) budget=$((mem - 4784 - 6144)) build=UD-IQ3_XXS ;;
esac
[ -n "$budget" ] || { echo "MODE must be work or focus"; exit 1; }
budget=${budget}M
quant=${QUANT:-$build}
echo "$mode mode: $quant with a $budget budget"

if [ "$(sysctl -n iogpu.wired_limit_mb)" != "$limit" ]; then
  echo "Raising the GPU memory limit to $limit MB (macOS asks for your password once per boot)."
  sudo sysctl iogpu.wired_limit_mb=$limit >/dev/null ||
    echo "Could not raise the GPU memory limit; Splash may refuse the $budget budget."
fi

# The experts that do not fit stream from the SSD through a fixed store, so the
# budget decides how many stay in memory, and the n-gram table row cache is
# kept small to leave that memory to the experts.
exec splash serve \
  --model "unsloth/Qwen4-35B-A3B-GGUF:$quant" \
  --model-dir "$dir/Qwen4-35B-A3B-$quant-00001-of-00002.gguf" \
  --draft-model "$dir/../qwen4-35b-a3b-dflash2" \
  --served-model-name qwen4-35b-a3b --announce-served-name \
  --host 127.0.0.1 --port 8080 \
  --max-memory "$budget" --ple-memory 64M --max-cache-disk 2G \
  --max-concurrent-requests 1 --max-context 32K \
  --default-reasoning-effort low \
  "$@"
