#!/bin/sh
# Installs Splash and downloads Qwen4-35B-A3B into ~/models/qwen4-35b-a3b-gguf
# (MODELS_DIR to change it), with the DFlash2 draft beside it in
# qwen4-35b-a3b-dflash2. Safe to rerun: finished files are skipped, partial
# ones resume. By default it fetches the two builds serve.sh uses on this Mac
# (work and focus mode); QUANT fetches one other build, e.g.
# QUANT=UD-IQ4_XS ./setup.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
dir=${MODELS_DIR:-$HOME/models/qwen4-35b-a3b-gguf}
draft="$dir/../qwen4-35b-a3b-dflash2"
mkdir -p "$dir"
if [ -n "$QUANT" ]; then
  quants=$QUANT
elif [ "$(( $(sysctl -n hw.memsize) / 1048576 ))" -gt 16384 ]; then
  quants="UD-IQ3_XXS UD-Q3_K_XL"
else
  quants="UD-IQ2_S UD-IQ3_XXS"
fi
hf=https://huggingface.co

core_info() {
  case $1 in
    UD-IQ2_S) echo "14020075616 b3564a9210e118b22a3062d741ab28a8e1038f6a94ae9b8e0ae3217cb368f8c4" ;;
    UD-IQ3_XXS) echo "17214963808 baf836c679dd4613b4a91948a70e9aa7ca7ce4f5195083f9e46b60b6c0cd9f30" ;;
    UD-Q3_K_XL) echo "19360743520 8f74f0d5a9dda914c5dc2046249002d529cdbb84155559514921779d68b61810" ;;
    UD-IQ4_XS) echo "20516282464 9ac1d6d207656af457571f7acd06896f0af1a71c40cd14ea1c99d2c1d2bd1832" ;;
  esac
}
for quant in $quants; do
  [ -n "$(core_info "$quant")" ] || { echo "QUANT must be UD-IQ2_S, UD-IQ3_XXS, UD-Q3_K_XL or UD-IQ4_XS"; exit 1; }
done

[ "$(uname -m)" = arm64 ] || { echo "Needs an Apple Silicon Mac."; exit 1; }
command -v brew >/dev/null || { echo "Install Homebrew first: https://brew.sh"; exit 1; }

command -v splash >/dev/null || brew install incoai/tap/splash
splash --version

fetch() {
  url=$1 f=$2 size=$3 sha=$4
  if { [ -z "$size" ] && [ ! -f "$f" ]; } || { [ -n "$size" ] && [ "$(stat -f %z "$f" 2>/dev/null)" != "$size" ]; }; then
    # Hugging Face downloads sometimes stall without dropping the connection,
    # so a transfer under 1 MB/s for 30 s is restarted from where it stopped.
    i=0
    until curl -fL -C - --speed-limit 1000000 --speed-time 30 -o "$f" "$url"; do
      i=$((i + 1))
      [ $i -lt 20 ] || { echo "Download of $f kept failing."; exit 1; }
      echo "Resuming $f..."
    done
  fi
  [ -z "$sha" ] && return
  echo "Checking $(basename "$f")..."
  echo "$sha  $f" | shasum -a 256 -c -
}

mkdir -p "$draft"
for f in config.json README.md LICENSE; do
  fetch "$hf/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/$f" "$draft/$f" "" ""
done
fetch "$hf/RadixArk/Qwen4-35B-A3B-Dflash2/resolve/main/model.safetensors" "$draft/model.safetensors" \
  790326352 50dd263ecee4e8e8ec26c1a7c3d3b9630450305483c35cad2f4b60cb7ad3dc9d

for quant in $quants; do
  base=$hf/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/$quant
  core=Qwen4-35B-A3B-$quant-00001-of-00002.gguf
  table=Qwen4-35B-A3B-$quant-00002-of-00002.gguf
  set -- $(core_info "$quant")
  fetch "$base/$core" "$dir/$core" "$1" "$2"

  # Every build's second file is the same n-gram table, so an existing copy is
  # linked rather than downloaded again.
  existing=$(ls "$dir"/Qwen4-35B-A3B-*-00002-of-00002.gguf 2>/dev/null | head -1)
  if [ ! -f "$dir/$table" ] && [ -n "$existing" ]; then
    ln "$existing" "$dir/$table"
  fi
  fetch "$base/$table" "$dir/$table" 11520258240 \
    419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4
done

echo
echo "Done. Start it with (it asks for your password once per boot):"
echo "  $here/serve.sh              # work mode, leaves memory for other apps"
echo "  MODE=focus $here/serve.sh   # focus mode, the model takes all it can"
