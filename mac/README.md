# Qwen4-35B-A3B on a Mac

Runs Qwen4-35B-A3B locally with Splash and Unsloth's dynamic GGUF builds on a MacBook Air M4 with 16 GB (macOS 27.2, Splash 1.7.8), in two modes:

- Work mode (the default) leaves memory for Chrome, Docker and the rest: the 2-bit UD-IQ2_S at 27 tok/s on prose and 33 to 37 on code.
- Focus mode (`MODE=focus`) gives the model all it can take: the 3-bit UD-IQ3_XXS at 25 to 27 tok/s on prose and 32 to 36 on code, more accurate.

The model is larger than the Mac's memory: Splash keeps about a third of its experts in memory and streams the rest from the SSD.

| File | What it is |
|---|---|
| `setup.sh` | Installs Splash and downloads the builds both modes use, the DFlash2 draft and the n-gram table, checking each SHA-256 |
| `serve.sh` | Starts the server with the settings below |
| `bench.py` | Measures whichever server is running, the same way for every engine and machine ([Comparing engines](#comparing-engines)) |

The models stay outside the repository (set `MODELS_DIR` for another folder than the first):

| Outside the repository | What it is |
|---|---|
| `~/models/qwen4-35b-a3b-gguf/Qwen4-35B-A3B-<build>-0000N-of-00002.gguf` | The model: a core file per build, plus the n-gram table, one file shared by every build |
| `~/models/qwen4-35b-a3b-dflash2/` | The DFlash2 draft model Splash uses to guess tokens ahead |

## Builds

| Build | Bits | Core | Speed on the M4 Air (prose / code) | For |
|---|---|---|---|---|
| UD-IQ2_S | 2 | 14.0 GB | 34 to 38 / 51 to 54 tok/s at an 11,600 MB budget; 27 / 33 to 37 at 10,000 MB | Work mode on 16 GB |
| UD-IQ3_XXS | 3 | 17.2 GB | 25 to 27 / 32 to 36 tok/s at 11,600 MB; 16 / 22 at 10,000 MB | Focus mode on 16 GB, work mode on larger Macs |
| UD-Q3_K_XL | 3 | 19.4 GB | 20 to 21 / 26 to 27 tok/s at 11,600 MB | The most accurate build at 20+ on 16 GB; focus mode on larger Macs |
| UD-IQ4_XS | 4 | 20.5 GB | not measured | For 24 GB and up; Unsloth's pick for 24 GB |

Larger builds answer better, mostly on hard reasoning and code, but need more memory for the same speed: with 10,000 MB the 2-bit build runs as fast as the 3-bit one with 11,600 MB. Every build shares the 11.5 GB n-gram table, so a second build costs only its core.

## Modes and memory sizes

`serve.sh` and `setup.sh` read the Mac's memory. Work mode leaves memory for other apps, focus mode gives the model all it can take. Only 16 GB is measured; larger Macs keep the same 3,072 MB for macOS and 1,712 MB of margin, and work mode 6 GB more for other apps, which is a starting point to tune:

| Memory | GPU limit | Work mode | Focus mode | Status |
|---|---|---|---|---|
| 16 GB | 13,312 MB | UD-IQ2_S, 10,000 MB | UD-IQ3_XXS, 11,600 MB | Measured |
| 24 GB | 21,504 MB | UD-IQ3_XXS, 13,648 MB | UD-Q3_K_XL, 19,792 MB | Untested |
| 32 GB | 29,696 MB | UD-IQ3_XXS, 21,840 MB | UD-Q3_K_XL, 27,984 MB | Untested |

On 16 GB, work mode leaves 1.6 GB more than focus mode, which still leaves only about 3 to 4 GB for everything else (an estimate: 16 GB less the budget, macOS and Splash's own processes): enough for Chrome, tight for Chrome and Docker together. Splash also gives its memory back after 10 minutes without a request (`--idle-release`), and the next request reloads the model in seconds.

More memory keeps more of the experts in memory, and on 16 GB that share decided the speed (60% in memory gave 42 tok/s on prose, 31% gave 21), so a 24 GB Mac should run the 3-bit builds well above the speeds here even in work mode (an estimate).

To tune a new Mac, with nothing else running and after `sudo purge`:

1. Run `./setup.sh` (the work and focus builds), then `QUANT=UD-IQ4_XS ./setup.sh` to have the 4-bit candidate too.
2. Start `MODE=focus ./serve.sh`. If Splash refuses the budget ("not enough free memory to start"), lower it with `--max-memory <size>` in steps of 400M until it starts; if it starts, try 400M more until it refuses, and keep the last size that started.
3. With that budget, measure each build's speed on prose and code and the share of experts in memory (the "Routed experts stream" line of the log), as in Measured speeds below. Do the same with the work mode budget, with Chrome and Docker open as you normally use them.
4. Pick the most accurate build at 30+ tok/s for each mode, and write the measured budgets and builds into `serve.sh` for that memory size.

## Setting it up

From the repository:

```sh
cd local-llm/mac
./setup.sh                      # the work and focus builds for this Mac's memory
QUANT=UD-Q3_K_XL ./setup.sh     # another build, if wanted
```

It needs macOS 26.4 or newer, Homebrew and 44 to 49 GB of free disk for the two builds, the shared table and the draft. Rerunning it is safe: finished files are checked, not downloaded again. Copying the `.gguf` files and the draft folder from another Mac works too; `setup.sh` then only checks them.

## Starting it

In a terminal tab you leave open:

```sh
cd local-llm/mac
./serve.sh                       # work mode
MODE=focus ./serve.sh            # focus mode
QUANT=UD-Q3_K_XL ./serve.sh      # another build in work mode's budget
```

It prints the mode, build and budget it starts with. The first start after each restart of the Mac asks for your password: `serve.sh` runs `sudo sysctl iogpu.wired_limit_mb=13312` on 16 GB (the value for other sizes is in Modes and memory sizes), which lets the GPU use 13 GB of the 16 GB, and macOS resets it at boot. Splash caps its budget at the GPU's working set less a margin, and the macOS default of about 11.8 GB likely leaves less than the 11.6 GB used here (all measurements ran with this setting; none without it).

It is ready after 20 to 60 seconds, when http://127.0.0.1:8080 answers. Ctrl+C stops it. Close heavy apps first: when memory is short, Splash refuses to start ("not enough free memory to start") rather than slow the Mac down.

## Using it

Chat in the browser at http://127.0.0.1:8080.

Any OpenAI-compatible app or library works with:

| Setting | Value |
|---|---|
| Base URL | `http://127.0.0.1:8080/v1` |
| Model | `qwen4-35b-a3b` |
| API key | none (any value if the app insists) |

```sh
curl http://127.0.0.1:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model": "qwen4-35b-a3b", "messages": [{"role": "user", "content": "Hello"}]}'
```

Thinking is on at `low` unless a request asks otherwise: add `"reasoning_effort": "none"` (off), `"medium"` or `"high"` to the request body. Thinking does not slow the tokens; it adds thinking time before the answer, usually seconds, minutes on very hard problems.

## The settings

| Flag | Why |
|---|---|
| `--model-dir ...-00001-of-00002.gguf` | Serves the local files; Splash links them instead of copying them |
| `--draft-model ~/models/qwen4-35b-a3b-dflash2` | The DFlash2 draft guesses tokens ahead and the model checks them in one pass |
| `--served-model-name qwen4-35b-a3b --announce-served-name` | One model name for apps, whatever the build |
| `--max-memory` (10000M in work mode, 11600M in focus mode on 16 GB) | Splash's memory budget. More of it keeps more experts in memory: with UD-IQ3_XXS, 8,600 MB gave 11.5 tok/s on prose, 10,000 MB 16, 11,100 MB 25 and 11,600 MB 26 to 27; 12,000 MB is refused at start |
| `--ple-memory 64M` | Keeps the n-gram table's row cache small, leaving that memory to the experts |
| `--max-cache-disk 2G` | Caps the SSD cache of conversation state |
| `--max-concurrent-requests 1` | One chat at a time; every lane costs memory |
| `--max-context 32K` | 32K tokens of context; costs about 2 tok/s on prose against 8K |
| `--default-reasoning-effort low` | Thinks briefly before answering: 90% on the test below against 80% with thinking off, and faster than `medium` (88%) |
| `--host 127.0.0.1 --port 8080` | Reachable from this Mac only |

Flags given to `serve.sh` are added at the end and override these: `./serve.sh --max-context 64K` for long documents (about 5 tok/s slower on prose than 8K), `./serve.sh --default-reasoning-effort none` to turn thinking off, `./serve.sh --port 8081`.

## Measured speeds

MacBook Air M4, 16 GB, 300-token answers, thinking off, 8K context, after `sudo purge`:

| Engine and build | Prose | Code | Long reply (1,500 tokens) |
|---|---|---|---|
| oMLX, oQ3e MLX build | 2.8 tok/s | | |
| Unsloth Studio 2026.12.5 (its llama.cpp, automatic fit), UD-IQ3_XXS | 4.3 tok/s | 4.2 tok/s | |
| llama.cpp, UD-IQ3_XXS, best expert cache | 9.5 tok/s | 11.6 tok/s | |
| llama.cpp, UD-IQ2_XXS (2-bit, fits whole) | 29 tok/s | 43 tok/s | |
| Splash, UD-IQ2_XXS | 42 tok/s | 69 tok/s | |
| Splash, UD-IQ2_S | 38 tok/s | 54 tok/s | 45 tok/s |
| Splash, UD-Q2_K_XL | 28 tok/s | 40 tok/s | |
| Splash, UD-IQ3_XXS | 26 tok/s | 36 tok/s | 30 tok/s |
| Splash, UD-Q3_K_XL | 21 tok/s | 27 tok/s | 23 tok/s |

With thinking on, UD-IQ3_XXS, 60 questions (30 from MATH-500, 30 from MMLU-Pro, a fixed random sample), each answer capped at 8,000 tokens and answers graded by hand where the format differed:

| Thinking | MATH-500 | MMLU-Pro | Total | Typical answer time | Speed |
|---|---|---|---|---|---|
| Off | 27/30 | 21/30 | 48/60 (80%) | 16 to 17 s | 27 to 32 tok/s |
| Low (default) | 30/30 | 24/30 | 54/60 (90%) | 12 to 13 s | 27 to 35 tok/s |
| Medium | 29/30 | 24/30 | 53/60 (88%) | 14 to 21 s | 28 to 36 tok/s |

Low and medium each ran past the cap on two engineering calculations (counted wrong). With 60 questions every score is about plus or minus 5 points. On one hard counting problem `high` thought for 6.5 minutes before a correct answer, and past 16,000 tokens without answering on a second try.

At 64K context (`--max-context 64K`), a 56,460-token document took 3.5 minutes to read (273 tok/s), the answers came at 23 to 25 tok/s, and three facts hidden at 10%, 50% and 90% of it were all found. A follow-up question started in 1.8 s, since the document stays cached.

Speed held through the 1,500-token replies, so the fanless Air did not throttle in that time. Splash is faster than llama.cpp here because it streams the experts that do not fit through a fixed store in memory, where llama.cpp relies on macOS paging the file in and out. Unsloth's automatic fit placed 11.8 GB as if the GPU had its own memory and swapped 2.8 GB; on a Mac the GPU and the CPU share the same 16 GB. nanoattention (a Zig and Metal engine) was not run: it loads the 32 GB MLX 4-bit build whole and asks for 48 GB of memory. Every build answered the same known-answer question correctly; that checks little of quality.

## Comparing engines

`bench.py` measures whichever server is answering on port 8080 (or `--url`), the same way for every engine. It uses the same prompts, requests and arithmetic as `windows/bench.ps1`, so the rows from every Mac and from the PC go in one table. Each row records the machine (chip, memory and macOS version). It needs only the `python3` that comes with the Command Line Tools, which Homebrew installs.

| Test | What it measures |
|---|---|
| `prose`, `code` | Answering speed of a 300-token answer (tok/s after the first token) and the time to the first token |
| `long` | Reading speed of an 8K-token prompt (prompt tokens over the time to the first token): what a coding agent waits on |

Each test runs 3 times after one warm-up and prints the median and range. Every request starts with a unique id, so a prompt cache cannot help. The times are taken on the client, from the streamed answer. The bench turns thinking off with llama.cpp's keys. Splash needs `--extra '{"reasoning_effort":"none"}'` instead, or the table shows thinking chunks. `--temperature 0` repeats how engines usually measure their drafts, which guess predictable text best.

The engines worth comparing on a Mac:

| Engine | On a Mac |
|---|---|
| Splash (`serve.sh`) | The engine here |
| [Strata](https://github.com/Niko1221/Strata) | Has its own Metal engine (macOS 15 or newer; it reads prompts about 10x slower before macOS 26). Its Qwen4 packs start on 16 GB: Compact (11.49 GB) on a 16 GB Mac, the larger Balanced (22.64 GB) or Ultra (28.08 GB) with more memory. On an M5 Max with 128 GB, Compact answered at 79 to 80 tok/s. Compact gives up the most quality: on Strata's test it picked the same next word as the full model 89.3% of the time, against 96.8% for Balanced and 97.6% for Ultra. That makes it closer to work mode's 2-bit build than to focus mode's 3-bit one |
| [Betelgeuse](https://github.com/Betelgeuse-AI/Betelgeuse) | Not worth it: it has no Mac build, and on Apple Silicon it is plain llama.cpp, because its Qwen4 speedups are NVIDIA-only. llama.cpp is in Measured speeds above |

With nothing else running, and `sudo purge` before each engine, as in Measured speeds, start one engine in a terminal tab, measure it from another, then stop it with Ctrl+C:

```sh
./serve.sh               # then: ./bench.py --label splash-work --csv results.csv --extra '{"reasoning_effort":"none"}'
MODE=focus ./serve.sh    # then: ./bench.py --label splash-focus --csv results.csv --extra '{"reasoning_effort":"none"}'
strata launch            # Qwen4-35B-A3B, then the pack it recommends; then: ./bench.py --label strata-compact --csv results.csv
```

Install Strata with its Mac app (`.dmg` from its [releases](https://github.com/Niko1221/Strata/releases/latest)), or for the terminal:

```sh
curl -fsSL --connect-timeout 15 --max-time 120 https://github.com/Niko1221/Strata/releases/latest/download/install.sh -o install.sh && sh install.sh
```

Strata also serves on port 8080, so run one engine at a time. `serve.sh` raises the GPU memory limit until the next restart, so Strata gets the same limit if `serve.sh` ran since the Mac started. Nothing here has been run with Strata on these Macs, and `bench.py` has run only against a test server. Each Mac writes its own `results.csv`; the files share one header, so they can be joined into one table.

## When something goes wrong

| Symptom | Fix |
|---|---|
| `not enough free memory to start` | Close other apps, or run `sudo purge`; if it persists, lower the budget: `./serve.sh --max-memory 11100M` |
| Very slow answers | Check `sysctl iogpu.wired_limit_mb` prints 13312; if `serve.sh` said it could not raise the limit, start it again in a terminal where you can type the password |
| `splash: command not found` | `brew install incoai/tap/splash` |
| Port 8080 taken | `./serve.sh --port 8081` |
| A download stops moving | Run `setup.sh` again: it resumes |
| `FAILED` from a checksum | Delete that file and run `setup.sh` again |
