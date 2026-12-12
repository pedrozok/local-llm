# Qwen4-35B-A3B on a Windows PC with an NVIDIA GPU

Runs Qwen4-35B-A3B with llama.cpp on Windows, for a PC with a 12 GB RTX 5070, 32 GB of RAM and a Ryzen 7 5700X3D, used from WSL 2, following Unsloth's recommendations (https://unsloth.ai/docs/models/qwen4). Nothing here has run on that PC yet: the speeds are estimates and the cache size is a starting point to tune.

The model is too big for the GPU's 12 GB. The GPU holds the parts every token uses (attention, the shared expert, the multi-token prediction head) plus a cache of the most used experts; all experts stay in system memory, and the ones missing from the cache are copied in as needed. The 11.5 GB n-gram table stays on the SSD and is read row by row. Unsloth measured this expert cache at about 2x the speed of a fixed split between GPU and system memory (127 against 70 tok/s with 16 GB of VRAM, 95 against 53 with 8 GB, on a GPU they do not name).

| File | What it is |
|---|---|
| `setup.ps1` | Installs llama.cpp b13077 (CUDA 13.5 build) and downloads one build and the n-gram table, checking each SHA-256 |
| `serve.ps1` | Starts the server with the settings below |
| `bench.ps1` | Measures whichever server is running, the same way for every engine ([Comparing engines](#comparing-engines)) |
| `betelgeuse.ps1` | Installs Betelgeuse and its draft model on first run, then starts it on the same files ([Alternative: Betelgeuse](#alternative-betelgeuse)) |

The scripts keep everything large outside the repository, in `C:\models\qwen4` (set `$env:MODELS_DIR` for another folder):

| In `C:\models\qwen4` | What it is |
|---|---|
| `llama.cpp\` | The llama.cpp programs, which `setup.ps1` extracts |
| `downloads\` | The llama.cpp and Betelgeuse zips, kept so a rerun can check them |
| `Qwen4-35B-A3B-<build>-0000N-of-00002.gguf` | The model: a core file per build, plus the n-gram table shared by every build |
| `betelgeuse-0.10.0-cuda13\`, `Qwen4-35B-A3B-DFlash2-MXFP4.gguf` | Betelgeuse and its draft model, which `betelgeuse.ps1` downloads |

## Builds

| Build | Bits | Core | Experts held in system memory | Pick it for |
|---|---|---|---|---|
| UD-Q4_K_XL | 4 | 24.7 GB | about 23 GB | Best quality: 95.0% on Unsloth's tests against 95.3% for the full model; Unsloth's pick for 32 GB machines, when little else runs |
| UD-IQ4_XS (default) | 4 | 20.5 GB | about 19 GB | 4-bit that leaves about 13 GB for Windows, WSL and Docker; Unsloth's pick for 24 GB |
| UD-Q3_K_XL | 3 | 19.4 GB | about 18 GB | |
| UD-IQ3_XXS | 3 | 17.2 GB | about 16 GB | The most RAM left; the build the Mac runs in focus mode |

With 32 GB of RAM, UD-Q4_K_XL would leave about 9 GB for Windows, WSL and Docker, too little beside a working WSL, so UD-IQ4_XS is the default. For more room, use UD-IQ3_XXS, or the fixed split (`-CpuMoe`, below), which holds only the experts of the layers it keeps off the GPU: about 16 GB for UD-Q4_K_XL with 28 of 40 layers. Expert pages Windows has to drop are read again from the SSD, which slows answers rather than failing them.

Expected speed is roughly 40 to 60 tok/s. That is an estimate, not a measurement: it scales Unsloth's figures for an RTX 5070's memory bandwidth (672 GB/s, against 1,792 GB/s for an RTX 5090), and reports for the previous Qwen3.6-35B-A3B with llama.cpp on 12 GB cards give 28 to 41 tok/s on an RTX 3060 or 4070, both slower cards. The same reports show the GPU/RAM split matters: one doubled speed from 17 to 34 tok/s by changing it, and all experts in RAM still held 28 tok/s.

## Alternative: Unsloth Desktop

The scripts here are the main route. Unsloth's own app runs the same llama.cpp underneath with automatic settings, and has web search and code execution built in. On the 16 GB Mac its automatic setup ran at 4 to 6 tok/s against 26 to 36 for Splash, because it treats the Mac's shared memory as separate GPU memory; on this PC the memory really is separate, so it may do better. Install it with `winget install --id UnslothAI.Unsloth -e`, download `unsloth/Qwen4-35B-A3B-GGUF` UD-IQ4_XS in its model hub, and chat in the app, or serve an API with `unsloth run --model unsloth/Qwen4-35B-A3B-GGUF:UD-IQ4_XS`. Not tested on this PC either; the scripts here are the hand-tuned route.

## Alternative: Strata

[Strata](https://github.com/Niko1221/Strata) (MIT) is an engine built for MoE models on cards too small to hold them, and it runs on Windows 10 and 11 with an RTX 20 to 50 series card. Its developer works on a 12 GB RTX 5070. It has three packs of its own for Qwen4-35B-A3B: Compact (11.49 GB) for a 12 GB card, Balanced (22.64 GB) for 24 GB and Ultra (28.08 GB) for 32 GB. It also runs Unsloth's UD-Q4_K_XL, UD-IQ4_XS and UD-IQ3_XXS builds.

Install it with its Windows installer (`Strata-0.2.29-windows-x64-setup.exe` from its [releases](https://github.com/Niko1221/Strata/releases/latest); no administrator rights needed), or for the terminal:

```powershell
irm -TimeoutSec 120 https://github.com/Niko1221/Strata/releases/latest/download/install.ps1 | iex
strata launch           # in a new terminal: pick the model, the context and where to store it
```

On first start it downloads the engine for the card; its CUDA 13 engine needs NVIDIA driver 580 or newer. It serves on `http://127.0.0.1:8080` by default, the same port as `serve.ps1`, so run one at a time. `strata launch --plan` shows what it would download before it does.

The one Qwen4 measurement on this card in [Strata's community benchmarks](https://github.com/Niko1221/Strata/blob/main/docs/bench-results/2026-12-06-community-rtx-5070-12gb-qwen4-ultra-loop/README.md) gave 21 tok/s answering and read a 16K prompt at 728 tok/s. That PC had 126 GB of RAM and ran a third-party Ultra file at 262K context, the wrong pack for the card: Strata itself recommended Compact there, and Compact was not measured. Strata has not been tried on this PC; [Comparing engines](#comparing-engines) shows how to measure it against llama.cpp.

## Alternative: Betelgeuse

[Betelgeuse](https://github.com/Betelgeuse-AI/Betelgeuse) is a fork of llama.cpp tuned for 12 GB cards; version 0.10.0 added Qwen4-35B-A3B. It recommends UD-IQ4_XS, the default build here, so it runs on the files `setup.ps1` downloaded, plus Sagittarius-A, its 212 MB DFlash2 draft model, which guesses up to 7 tokens ahead for the model to check in one pass.

Its developer measured on an RTX 3060 12 GB with an i5-12400 and 16 GB of single-channel DDR4, on Linux, with UD-IQ4_XS and ISTA-DASLab's GSQ-RCO IQ3_XXS:

| | Speed |
|---|---|
| No draft | 63 to 69 tok/s |
| With the draft, prose | 105 to 149 tok/s |
| With the draft, code, at its peak | 151 to 195 tok/s |
| Reading a 16K-token prompt | about 2,300 tok/s |

Its pages disagree on which build gave the top figures, so they are given here as ranges. Those runs used a 4K context and temperature 0, where a draft guesses best: on the coding test 110 of its 112 guesses were right. On a chat with thinking on, 393 of 559 were, at 98.9 tok/s. Its long-context mode is validated for 512K tokens of capacity, with generation checked up to 64K.

Windows is not where it was measured. Its Windows builds target RTX 30 cards (SM86) only, and its developer has compiled them but never run them on a GPU; its installer refuses other cards. The builds also carry PTX, which the driver compiles for the RTX 5070 on first use, so they should run here, but without kernels made for this card. The first start and the first answers can take minutes while that compiles. A build from source with `-DCMAKE_CUDA_ARCHITECTURES=120` would have those kernels; it needs Visual Studio and the CUDA Toolkit.

`betelgeuse.ps1` downloads Betelgeuse 0.10.0 into `C:\models\qwen4` on its first run (the CUDA 13.5 build from driver 620, else the CUDA 12.4 one) with the draft model, checking each SHA-256. It then starts `bel-server` with the developer's settings for a 12 GB card, at 32K tokens of context and 8 threads:

```powershell
.\betelgeuse.ps1                  # with the draft
.\betelgeuse.ps1 -NoDraft         # without, to see what the draft adds
.\betelgeuse.ps1 -Cache 2300      # a smaller expert cache, if it runs out of GPU memory
```

Those settings were made on a Linux machine with no desktop on the card. Windows keeps part of the card for the desktop, so if the start fails with out of memory, lower `-Cache` by 250. If it starts, try 250 more. It serves on port 8080 with the same model name as `serve.ps1`, so run one at a time. The script has only been checked with a stand-in for the server; none of it has run on this PC.

## Requirements

| Item | Needed |
|---|---|
| Windows | Windows 11 22H2 or newer (for WSL mirrored networking) |
| NVIDIA driver | One that supports CUDA 13.5 or newer: `nvidia-smi` shows "CUDA Version" top right |
| Disk | About 35 GB free for UD-IQ4_XS, the table and llama.cpp (40 GB for UD-Q4_K_XL), on a local drive, not a OneDrive folder |
| Visual C++ Redistributable (x64) | Most likely installed already (games ship it). If `serve.ps1` fails with a missing `VCRUNTIME140.dll` or `MSVCP140.dll`: `winget install Microsoft.VCRedist.2015+.x64` |

Everything else the scripts use is part of Windows: PowerShell 5.1, `curl.exe`, `Expand-Archive` and `Get-FileHash`. No CUDA Toolkit, Python or compiler is needed: `setup.ps1` downloads llama.cpp's CUDA runtime beside it.

## Setting it up

The scripts can run straight from the repository cloned in WSL, since the models go to `C:\models\qwen4` on the Windows drive either way (Windows programs read WSL's disk slowly, so the models stay off it). In PowerShell, with your distribution and path in place of the example:

```powershell
Set-ExecutionPolicy -Scope Process Bypass    # lets this window run the scripts
cd \\wsl.localhost\Ubuntu\home\<you>\local-llm\windows
.\setup.ps1                                  # UD-IQ4_XS
.\setup.ps1 -Quant UD-Q4_K_XL                # another build, if wanted
```

Running scripts from a `\\wsl.localhost` path has not been tried on this PC; if PowerShell refuses it, copy the `windows` folder to a Windows folder and run them from there.

It downloads about 33 GB for the default build. Rerunning it is safe: finished files are checked, not downloaded again. The `.gguf` files from a Mac set up with the Mac scripts are the same files and can be copied instead.

## Starting it

```powershell
Set-ExecutionPolicy -Scope Process Bypass
cd \\wsl.localhost\Ubuntu\home\<you>\local-llm\windows
.\serve.ps1                       # UD-IQ4_XS with a 7000 MB expert cache
.\serve.ps1 -Quant UD-Q4_K_XL     # the best build, if RAM allows
.\serve.ps1 -Cache 8000           # a bigger expert cache
.\serve.ps1 -CpuMoe 28            # a fixed split instead of the cache
```

Other llama-server flags go in `-Extra`, for example `.\serve.ps1 -Extra '--port','8081'`. It is ready when the log shows `listening on http://127.0.0.1:8080`. Ctrl+C stops it. If it fails at start with a CUDA "out of memory" error, lower `-Cache` by 500.

## Using it from WSL

With mirrored networking, WSL and Windows share `localhost`. In Windows, create or edit `C:\Users\<you>\.wslconfig`:

```ini
[wsl2]
networkingMode=mirrored
memory=8GB
```

`memory=8GB` caps WSL's virtual machine (by default half the PC's memory, 16 GB), so WSL, Docker and the model's experts do not compete for the same RAM. Raise it if your containers need more, and use a lighter build or the fixed split. Apply it with `wsl --shutdown` in PowerShell, then open WSL again and check:

```sh
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model": "qwen4-35b-a3b", "messages": [{"role": "user", "content": "Hello"}]}'
```

Any OpenAI-compatible app, in WSL or Windows, works with base URL `http://localhost:8080/v1`, model `qwen4-35b-a3b` and no API key. The browser chat is at http://localhost:8080.

## Thinking

Thinking is on at `low` by default, as on the Mac, where it scored 90% against 80% with thinking off at the same token speed (Unsloth's and Qwen's default is `high`, which thinks much longer). This model's template knows `low`, `high` and `xhigh` (no `medium`), set per request:

| Thinking | In the request body |
|---|---|
| low (default) | nothing |
| high | `"reasoning_effort": "high"` |
| off | `"chat_template_kwargs": {"reasoning_effort": "off", "enable_thinking": false}` |

Both keys are needed for off: either one alone makes the template refuse the request ("Conflicting thinking settings"). These were tested with llama.cpp 1.1.1 on the Mac. With thinking off, Unsloth recommends `temperature` 0.7, `top_p` 0.8 and `presence_penalty` 1.5 in the request.

## The settings

| Flag | Why |
|---|---|
| `-ngl 99 --cpu-moe --moe-cache-mib 7000` | Every layer on the GPU except the experts, which stay in system memory with a 7000 MB GPU cache of the most used ones (Unsloth: about 2x a fixed split) |
| `-ngl 99 --n-cpu-moe N` (with `-CpuMoe N`) | The fixed split: the experts of the first N layers in system memory, run on the CPU, the rest on the GPU |
| `-t 8` | One thread per core of the Ryzen 7 5700X3D |
| `--load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU` | Keeps the 11.5 GB n-gram table on the SSD and reads only the rows each token needs (Unsloth's command) |
| `--no-mmproj` | No vision encoder; text only |
| `-c 32768 -np 1` | 32K tokens of context, one chat at a time (`-Context 65536` for 64K) |
| `-fa on -ctk q8_0 -ctv q8_0` | Flash attention and an 8-bit KV cache, half the memory of the default |
| `--spec-type draft-mtp --spec-draft-n-max 2` | The model's built-in multi-token prediction at Unsloth's recommended depth: on an RTX 5090 depth 2 was 1.2 to 1.3x faster, and depth 3 barely helped prose |
| `--temp 1.0 --top-p 0.95 --top-k 20 --min-p 0` | Qwen's sampling for thinking mode (Unsloth's command) |
| `LLAMA_ARG_CHAT_TEMPLATE_KWARGS={"reasoning_effort":"low"}` | The default thinking level, set as an environment variable because Windows PowerShell strips the quotes from a JSON argument |

Unsloth also offers a higher-precision n-gram table (Q8_0, 21.8 GB, `--ple`), about 6% lower error with UD-Q4_K_XL; it does not fit beside the experts and a working WSL in 32 GB, so it is left out.

Two things learned on the Mac: keeping the table on the SSD (`-ot`) turned off llama.cpp's automatic fitting in build 12977, so the placement is set by hand; and llama.cpp builds before Qwen4 support fail with "unknown pre-tokenizer type: 'qwen4'", which the pinned b13077 is well past.

## Tuning it on the PC

With your usual apps open (WSL, Docker, browser):

1. Start `.\serve.ps1`. If it starts, raise `-Cache` by 500 and start again, until it fails with out of memory; keep the last that started and leaves about 1 GB free in `nvidia-smi` while answering.
2. With that cache, measure the speed with `.\bench.ps1` (below), and watch Task Manager's memory while it answers.
3. If memory runs short, try UD-IQ3_XXS, then the fixed split (`-CpuMoe 28`, lowered by 2 until the GPU runs out of memory), and compare.
4. Write the best cache size or split into `serve.ps1`, and the measured speeds into this README, and commit both.

## Comparing engines

`bench.ps1` measures whichever server is answering on port 8080 (or `-Url`), the same way for every engine, so llama.cpp, Betelgeuse, Strata or any other OpenAI-compatible server can be compared on this PC. Start one engine in one window, measure it from another, stop it with Ctrl+C, then start the next:

```powershell
.\serve.ps1                       # then: .\bench.ps1 -Label llama.cpp -Csv results.csv
.\betelgeuse.ps1 -NoDraft         # then: .\bench.ps1 -Label betelgeuse-nodraft -Csv results.csv
.\betelgeuse.ps1                  # then: .\bench.ps1 -Label betelgeuse -Csv results.csv
                                  #  and: .\bench.ps1 -Label betelgeuse -Csv results.csv -Temperature 0
strata launch                     # then: .\bench.ps1 -Label strata-compact -Csv results.csv
```

| Test | What it measures |
|---|---|
| `prose`, `code` | Answering speed of a 300-token answer (tok/s after the first token) and the time to the first token |
| `long` | Reading speed of an 8K-token prompt (prompt tokens over the time to the first token): what a coding agent waits on |

Each test runs 3 times after one warm-up and prints the median and range; every request starts with a unique id, so a prompt cache cannot help. The times are taken on the client, from the streamed answer, so every engine is timed the same way; `ServerTokS` is the engine's own figure, where it reports one. Sampling is Unsloth's for thinking off (temperature 0.7, top-p 0.8). `-Temperature 0` repeats how Betelgeuse measured its draft. The gap between the two runs shows how much a draft's speed depends on predictable text, and `serve.ps1`'s own MTP draft is affected the same way.

Thinking is turned off with llama.cpp's keys for this template. Thinking does not change the speed, but it spends the answer's 300 tokens on thinking; the table counts the thinking chunks, and an engine that wants other fields gets them with `-Extra`, for example `-Extra '{"reasoning_effort":"none"}'`. `-Thinking` leaves thinking on. Only the speed is measured, not the answers.

Each row records the machine (GPU and RAM). `mac/bench.py` does the same on the Macs with the same prompts, so the CSV files from every machine share one header and can be joined into one table.

The script has run against a test server on Linux only, under PowerShell 7, not yet on this PC.
