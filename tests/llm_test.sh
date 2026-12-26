#!/bin/sh
# Tests ./llm against a small made-up catalog, without network or real models.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d "${TMPDIR:-/tmp}/llm-test.XXXXXX")
trap 'rm -rf "$t"' EXIT
pass=0 fail=0

ok() { pass=$((pass + 1)); echo "ok   $1"; }
no() { fail=$((fail + 1)); echo "FAIL $1"; sed 's/^/     /' "$t/out"; }
check() { name=$1; shift; if "$@"; then ok "$name"; else no "$name"; fi; }
run() { "$root/llm" "$@" > "$t/out" 2>&1; }
fails() { ! run "$@"; }
says() { grep -qF -- "$1" "$t/out"; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
size() { stat -f %z "$1"; }

# The "Hugging Face" the catalog points at is a folder read through file://.
hub=$t/hub
mkdir -p "$hub/org/model/resolve/main/A" "$hub/org/model/resolve/main/B" "$hub/org/draft/resolve/main" "$t/engine/strata-1" "$t/engine/splash-1/install"
printf 'core a' > "$hub/org/model/resolve/main/A/m-A-00001-of-00002.gguf"
printf 'core bb' > "$hub/org/model/resolve/main/B/m-B-00001-of-00002.gguf"
printf 'shared table' > "$hub/org/model/resolve/main/A/m-A-00002-of-00002.gguf"
cp "$hub/org/model/resolve/main/A/m-A-00002-of-00002.gguf" "$hub/org/model/resolve/main/B/m-B-00002-of-00002.gguf"
printf 'draft' > "$hub/org/draft/resolve/main/model.safetensors"
echo '#!/bin/sh' > "$t/engine/strata-1/strata"
echo 'pass' > "$t/engine/splash-1/install/launcher.py"
tar -czf "$t/strata.tar.gz" -C "$t/engine" strata-1
tar -czf "$t/splash.tar.gz" -C "$t/engine" splash-1

file() {
  f=$hub/$3/resolve/main/$4
  printf '{"model":"%s","build":"%s","repo":"%s","path":"%s","size":%s,"sha256":"%s"}' "$1" "$2" "$3" "$4" "$(size "$f")" "$(sha "$f")"
}
engine() {
  printf '{"id":"%s","version":"1","os":"%s","url":"file://%s","size":%s,"sha256":"%s"}' "$1" "$2" "$3" "$(size "$3")" "$(sha "$3")"
}
cat > "$t/catalog.json" <<JSON
{"engines":[$(engine splash mac "$t/splash.tar.gz"),$(engine strata windows "$t/strata.tar.gz")],
 "models":[{"id":"m","name":"M","served":"m-served","license":"MIT","about":"test",
  "splash":{"args":["--common","1"]},
  "profiles":[{"machine":"mac16","mode":"work","engine":"splash","build":"A","args":["--max-memory","10M"],"tested":true}]}],
 "files":[$(file m A org/model A/m-A-00001-of-00002.gguf),$(file m A org/model A/m-A-00002-of-00002.gguf),
  $(file m B org/model B/m-B-00001-of-00002.gguf),$(file m B org/model B/m-B-00002-of-00002.gguf),
  $(file m splash-draft org/draft model.safetensors)]}
JSON
export LLM_CATALOG="$t/catalog.json" HF_ENDPOINT="file://$hub"
export MODELS_DIR="$t/my models" DATA_DIR="$t/my data"

check "setup installs the engine, build and draft" run setup m --machine mac16
check "setup puts files under the models folder" test -f "$MODELS_DIR/org/model/A/m-A-00001-of-00002.gguf"
check "setup unpacks the engine under the data folder" test -f "$DATA_DIR/engines/splash-1/install/launcher.py"

mv "$hub/org/model/resolve/main/B/m-B-00002-of-00002.gguf" "$t/hidden"
check "a second build reuses the shared file it already has" run setup m:B --machine mac16
mv "$t/hidden" "$hub/org/model/resolve/main/B/m-B-00002-of-00002.gguf"

check "mirror copies the catalog" run mirror "$t/my drive"
check "mirror archives the engines" test -f "$t/my drive/Engines/strata/1/strata.tar.gz"
check "mirror stores a shared file once" test -L "$t/my drive/Models/org/model/B/m-B-00002-of-00002.gguf"
check "mirror's link reaches the shared file" grep -q "shared table" "$t/my drive/Models/org/model/B/m-B-00002-of-00002.gguf"

check "setup works offline from a mirror" run setup m:B --machine mac16 --from "$t/my drive" --offline --models-dir "$t/other" --data-dir "$t/other data"
check "the offline copy is complete" test -f "$t/other/org/model/B/m-B-00002-of-00002.gguf"
check "offline setup without a source fails" fails setup m --machine mac16 --offline --models-dir "$t/none"
check "and says why" says "--offline is set"

check "serve uses the profile" run serve m --machine mac16 --dry-run
check "with the profile's flags" says "--max-memory 10M"
check "and the first file of the split" says "A/m-A-00001-of-00002.gguf"
check "on this machine only" says "--host 127.0.0.1"
run serve m --machine mac16 --dry-run -- --max-memory 5M
check "the user's engine flags come last" grep -qE -- '--max-memory 10M .*--max-memory 5M$' "$t/out"
run serve m:B --machine mac16 --dry-run
check "another build drops the profile's flags" sh -c '! grep -q -- --max-memory "$1"' _ "$t/out"
run serve m --machine mac16 --lan --dry-run
check "--lan listens on the network with a key" grep -qE -- '--api-key [0-9a-f]{48}' "$t/out"
check "serve from the mirror finds its files" run serve m:B --machine mac16 --dry-run --models-dir "$t/my drive/Models"
check "serve refuses a build that is not installed" fails serve m --machine mac16 --models-dir "$t/none"
check "a machine without a profile needs a build" fails serve m --machine mac24 --dry-run
check "an unknown build is refused" fails serve m:C --machine mac16 --dry-run

check "verify passes on good files" run verify
printf 'core x' > "$MODELS_DIR/org/model/A/m-A-00001-of-00002.gguf"
check "verify finds a changed file" fails verify
check "setup replaces a changed file" run setup m --machine mac16
check "with the right content" grep -q "core a" "$MODELS_DIR/org/model/A/m-A-00001-of-00002.gguf"

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
