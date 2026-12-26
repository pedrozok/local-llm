# Measured speeds

What to expect from each build, in tokens (word pieces) a second. A coding agent feels comfortable from about 25.

## MacBook Air M4, 16 GB

Splash 1.9.2, 64K context, December 2026:

| Build | Mode | Prose | Code | Reading | Tool calls | Memory left |
|---|---|---|---|---|---|---|
| `qwen4` UD-IQ2_S | default | 38 | 45 | 414 | 5 of 5 | 28% |
| `qwen4` UD-IQ3_XXS | focus | 30 | 33 | 404 | 5 of 5 | 16% |

## MacBook Air M4 15", 24 GB

Splash 1.9.2, 64K context, December 2026:

| Build | Mode | Prose | Code | Reading | Tool calls | Memory left |
|---|---|---|---|---|---|---|
| `qwen4` UD-IQ3_XXS | default | 36 | 49 | 450 | 5 of 5 | 33% |
| `qwen4` UD-Q4_K_M | focus | 35 | 52 | 437 | 5 of 5 | 9% |
| `qwen4-uncensored` UD-IQ3_XXS | default | 38 | 47 | 428 | 5 of 5 | 36% |

The default mode has a budget of 13,648 MB, and focus mode the most Splash takes on this Mac, about 20 GB. These rows were measured with the 8-bit conversation memory, before the 4-bit one became the default. With the default mode's budget, the 4-bit build keeps only a third of its experts in memory and reads the rest from the SSD, which halves its speed.

## Windows PC: RTX 4070 SUPER 12 GB, 32 GB of RAM, Ryzen 7 5700X3D

Strata 0.2.44, 64K context, December 2026:

| Build | Mode | Prose | Code | Reading | Tool calls | GPU memory left |
|---|---|---|---|---|---|---|
| `qwen4` UD-IQ4_XS | default | 117 | 152 | 4707 | 5 of 5 | 2074 MiB |
| `qwen4-uncensored` UD-IQ4_XS | default | 121 | 154 | 4716 | 5 of 5 | 2091 MiB |

The default runs with the DFlash2 draft model. With high effort and longer answers than in the table above, one run gave 128 tokens a second for prose, 153 for code and 294 for repeating a file with small edits.

The default leaves 10.5 GB of RAM free. At 12 GB, part of the model no longer fits in RAM beside its draft model and is read from the SSD for every long prompt: reading a new prompt fell to about 3,100 tokens a second, and free RAM to 0.3 GB while another program used 6 GB.

With the default settings under constant load:

- 11 GB of RAM was free once loaded, about 10 GB during long chats, and 3.4 GB while another program used 6 GB. The model did not slow down.
- Switching between three chats of up to 27,000 tokens, all 28 requests worked. The slowest took 8 seconds.
- The GPU reached 64 °C and about 200 W, with no slowdown from heat. The CPU's temperature was not measured.
- Strata wrote nothing to the SSD. With its disk cache for conversations on, it wrote 1.3 GB in a test of nine conversations.
- Windows raised its memory limit from 38 to 45 GB by itself, without using the page file more.

## How it is measured

Each row is one run. Repeating a run gave speeds about 10% apart, depending on what else was open.

- Prose and code: the median of three 300-token answers with thinking off.
- Reading: how fast it takes in a prompt of about 9,900 tokens, the size of a coding agent's first request.
- Tool calls: five simple requests, one of which needs no tool. This checks that tools work, not how good the answers are.

## Measure your Mac

Install the model first. Close heavy apps, then run this from the repository:

```sh
sudo purge
"$HOME/Library/Application Support/local-llm/engines/splash-1.9.2/python/bin/python3" tools/speed.py qwen4
```

Add serve options after the model, such as `--mode focus`. It takes a few minutes and prints a table row: build, prose, code, reading, tool calls and memory left. The full record is added to `bench/speed.jsonl` in the data folder, outside the repository. The script uses the Python that comes with Splash.

## Measure your Windows PC

Install the model first, and Python with `winget install Python.Python.3.13`. Close heavy apps, then run this from the repository. `wsl --shutdown` also stops Docker Desktop:

```powershell
wsl --shutdown
py tools\speed.py qwen4
```

It starts the server, measures it, stops it and prints a table row. Engine flags go after `--` and are shown in the row:

```powershell
py tools\speed.py qwen4 -- --vram-reserve-mib 2048
```

Serve options go before `--`, written as for `llm.ps1`, such as `-Context 32K`. The last column is the GPU memory left. The server's log is `bench\last-server.log` in the data folder.

To measure a server that is already running, give its address and a label for the row:

```powershell
py tools\speed.py --url http://127.0.0.1:8080 "qwen4 default"
```
