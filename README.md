# local-llm

Run good open-weight models on your own Mac or Windows PC, online or fully offline. One command downloads the engine and the model and checks both; another serves the model at `http://localhost:8080` for coding agents, chat apps and your browser.

It is set up for three machines, and works on others like them:

| Machine | Engine | Default model |
|---|---|---|
| Mac, Apple Silicon, 16 GB | [Splash](https://github.com/incoai/splash) | Qwen4-35B-A3B, 2-bit |
| Mac, Apple Silicon, 24 GB or more | Splash | Qwen4-35B-A3B, 3-bit |
| Windows PC, NVIDIA GPU with 12 GB, 32 GB of RAM | [Strata](https://github.com/Niko1221/Strata) | Qwen4-35B-A3B, 4-bit |

These models are larger than the memory they run in: the engine keeps the most used parts in memory and reads the rest from the SSD or system RAM. The default writes 38 to 45 tokens a second on a 16 GB MacBook Air M4, 36 to 49 on a 24 GB one, and 115 to 145 on the Windows PC. `list` marks every setup that has not been measured as untested.

## Quick start

### Mac

Needs macOS 26.4 or newer and about 30 GB of free disk. Git is the only other requirement; macOS offers to install it the first time you run it.

```sh
git clone https://github.com/pedrozok/local-llm.git
cd local-llm
./llm setup qwen4
./llm serve qwen4
```

The first `serve` after each restart asks for your password, to let the GPU use more of the memory. macOS resets that limit at every boot.

### Windows

Needs Windows 11, about 56 GB of free disk and an NVIDIA driver that supports CUDA 13 (`nvidia-smi` shows the version at the top right). The model itself is 32 GB, and Strata writes a 20 GB copy of part of it in its own layout. A small draft model, a 0.8 GB download, makes answers faster. In PowerShell:

```powershell
git clone https://github.com/pedrozok/local-llm.git
cd local-llm
Set-ExecutionPolicy -Scope Process Bypass
.\llm.ps1 setup qwen4
.\llm.ps1 serve qwen4
```

Leave the page file on its default, managed by Windows: with Strata running, programs reserve about 38 GB of memory in all, more than the PC's RAM.

Run it on Windows itself, not inside WSL, so the model gets all of the PC's memory. To reach it from WSL, put this in `C:\Users\<you>\.wslconfig` and run `wsl --shutdown`:

```ini
[wsl2]
networkingMode=mirrored
memory=8GB
```

## Commands

The Mac and Windows scripts have the same commands. Options are written `--models-dir` on the Mac and `-ModelsDir` on Windows.

| Command | What it does |
|---|---|
| `llm list` | Shows the models, the defaults for this machine and what is installed |
| `llm setup MODEL` | Installs the engine and the model. Safe to repeat: it resumes downloads and skips finished files |
| `llm serve MODEL` | Starts the server. Ctrl+C stops it |
| `llm mirror FOLDER` | Copies every model and engine to a folder, for offline use |
| `llm verify` | Checks installed files against their checksums |

Add a build to choose another size, for example `./llm setup qwen4:UD-Q4_K_M`. Larger builds answer better and need more memory for the same speed.

On a Mac, `--mode focus` uses a larger build and more memory, for when heavy apps are closed. Run `setup` with the same `--mode` first. Flags after `--` go to the engine:

```sh
./llm setup qwen4 --mode focus
./llm serve qwen4 --mode focus --context 32K -- --default-reasoning-effort low
```

On Windows, engine flags go in `-EngineArgs`, and replace the ones in the catalog. These matter most:

| Flag | Default here | What it does |
|---|---|---|
| `--ram-keep-gib` | 10.5 | RAM left free for Windows and your apps when the model loads. With more, part of the model is read from the SSD again and again, which slows long prompts and fills the RAM anyway |
| `--vram-reserve-mib` | 1536 | GPU memory left free. Raise it if other programs run out; 1024 is at most about 5% faster |
| `--conversation-cache-mib` | 1792 | RAM that keeps recent conversations, so their next message starts at once |
| `--conversation-spill-mib` | 0 | Disk space for older conversations. 0 writes none, which spares the SSD |

For example, to leave more of the GPU to other programs:

```powershell
.\llm.ps1 serve qwen4 -EngineArgs '--vram-reserve-mib','2048'
```

## Models

| Name | Model | Use it for |
|---|---|---|
| `qwen4` | [Qwen4-35B-A3B](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) | Coding agents and general use |
| `qwen4-uncensored` | [Huihui's abliterated Qwen4-35B-A3B](https://huggingface.co/huihui-ai/Huihui-Qwen4-35B-A3B-abliterated-GGUF) | Authorized security work that the stock model refuses |

Uncensored models also follow malicious instructions hidden in files and web pages more readily. Do not point an agent running one at a repository you do not trust.

## Where files go

Nothing large is stored in this repository. Two folders hold everything:

| What | Mac default | Windows default | Change it with |
|---|---|---|---|
| Models | `~/models` | `C:\models` | `--models-dir` or `MODELS_DIR` |
| Engines, caches, API key | `~/Library/Application Support/local-llm` | `%LOCALAPPDATA%\local-llm` | `--data-dir` or `DATA_DIR` |

The environment variables make a choice permanent, for example `export MODELS_DIR=/Volumes/Drive/models` in `~/.zshrc`. Keep the data folder on the internal disk. On the Mac, Splash also keeps up to 2 GB of temporary conversation cache in the system's temporary folder while it runs. On Windows, `strata\` in the models folder holds the model copies and the draft model Strata prepares; `setup` makes them again if you delete them.

## Offline use from an external drive

With internet, copy everything to the drive once. About 165 GB for the whole catalog, or name only the models you want:

```sh
./llm mirror /Volumes/Drive/AI
./llm mirror /Volumes/Drive/AI qwen4 qwen4-uncensored
```

The drive then holds `Models/`, `Engines/` (for both Mac and Windows) and, when made on a Mac, `local-llm/files/`, a copy of this repository. Format it as exFAT if both systems need to read it.

On a machine without internet, install from the drive:

```sh
cd /Volumes/Drive/AI/local-llm/files
./llm setup qwen4 --from /Volumes/Drive/AI --offline
./llm serve qwen4
```

```powershell
cd E:\AI\local-llm\files
.\llm.ps1 setup qwen4 -From E:\AI -Offline
.\llm.ps1 serve qwen4
```

`setup` only uses a drive when you pass `--from`; otherwise it downloads from Hugging Face and GitHub.

A Mac can also run a model straight from the drive with `./llm serve qwen4 --models-dir /Volumes/Drive/AI/Models`, once its engine is installed. Expect slower answers: the engine reads the model from the disk while it writes, and a USB drive is slower than the internal one.

## Connecting apps

Any app that works with the OpenAI API can use the server, and `http://localhost:8080` in a browser is a chat page.

| Setting | Value |
|---|---|
| Base URL | `http://localhost:8080/v1` |
| Model | the name `serve` prints, such as `qwen4-35b-a3b` |
| API key | anything, unless you use `--lan` |

[docs/usage.md](docs/usage.md) explains daily use: choosing a build, thinking levels, calling the API, setting up opencode as a coding agent, and installing on another machine from an external drive. [docs/speeds.md](docs/speeds.md) has measured speeds and how to measure your own machine. [docs/status.md](docs/status.md) lists what is decided, what is untested and what comes next.

### Other machines on your network

The server only accepts connections from its own machine. `--lan` opens it to your network and requires an API key, which it creates once and prints:

```sh
./llm serve qwen4 --lan
```

Set `LLM_API_KEY` to choose the key yourself. Windows asks whether to let the server through the firewall. The connection is not encrypted, so use this only on a network you trust.

## Troubleshooting

| Problem | Fix |
|---|---|
| `not enough free memory to start` (Mac) | Close other apps or run `sudo purge`. If it persists, lower the budget: `./llm serve qwen4 -- --max-memory 9600M` |
| Slow answers (Mac) | Check that `sysctl iogpu.wired_limit_mb` is not 0. If it is, start `serve` in a terminal where you can type your password |
| CUDA out of memory (Windows) | Raise `--vram-reserve-mib`, as shown under Commands |
| The PC runs short of memory (Windows) | Stop the model while you use heavy apps, and check that Windows manages the page file |
| `Strata is not set up for this build` (Windows) | Run `setup` for it, with the same `-ModelsDir`. After an update of this repository it may need a new file |
| Missing `VCRUNTIME140.dll` (Windows) | `winget install Microsoft.VCRedist.2015+.x64` |
| Port 8080 is taken | `--port 8081` |
| A checksum does not match | Run `setup` again: it replaces the file |

## Adding a model

Everything the scripts know is in `catalog.json`: engines, models, the profile for each machine and mode, and every file with its size and SHA-256. Hugging Face shows a file's SHA-256 on its page. After a change, run the tests, which need no network or models:

```sh
tests/llm_test.sh
```

```powershell
powershell -File tests\llm_test.ps1
```
