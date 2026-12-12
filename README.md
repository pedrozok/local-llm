# local-llm

Run Qwen4-35B-A3B, a capable 35-billion-parameter model, entirely on your own computer: a 16 GB MacBook or a Windows PC with an NVIDIA graphics card. Nothing is sent anywhere. The model runs as a local server that any OpenAI-compatible app, or your browser, can talk to at `http://localhost:8080`.

The model is larger than a 16 GB Mac's memory. The scripts here make it fit by keeping the most used parts in memory and reading the rest from the SSD, and they pick settings for your machine's memory.

## What you need

| | Mac | Windows |
|---|---|---|
| Hardware | Apple Silicon (M1 or newer), 16 GB of memory or more | NVIDIA graphics card with 12 GB or more, 32 GB of RAM |
| System | macOS 26.4 or newer | Windows 11 22H2 or newer, with WSL 2 if you use it |
| Software | [Homebrew](https://brew.sh) | An NVIDIA driver that supports CUDA 13.5 or newer |
| Free disk | About 45 GB | About 35 GB |
| Download | About 44 GB, once | About 33 GB, once |

## Mac

Open Terminal and run these one at a time.

1. Get the repository:

   ```sh
   git clone https://github.com/pedrozok/local-llm.git
   cd local-llm/mac
   ```

2. Install the engine and download the model (once; it takes a while, and running it again resumes or just checks the files):

   ```sh
   ./setup.sh
   ```

   It installs [Splash](https://github.com/incoai/splash) with Homebrew (Homebrew itself you install first) and downloads into `~/models`, checking every file against its published checksum:

   | What | Size |
   |---|---|
   | The two model builds `serve.sh` uses on this Mac: UD-IQ2_S and UD-IQ3_XXS on 16 GB, UD-IQ3_XXS and UD-Q3_K_XL with more memory | 31 to 37 GB |
   | The n-gram table every build shares | 11.5 GB |
   | The small draft model that speeds up writing | 0.8 GB |

   Other builds download only on request, for example `QUANT=UD-Q3_K_XL ./setup.sh`.

3. Start the model:

   ```sh
   ./serve.sh
   ```

   The first start after each restart of the Mac asks for your password: it lets the graphics chip use more of the memory, a setting macOS resets at every boot. The model is ready after 20 to 60 seconds, when the window shows it is serving. Leave this window open; press Control+C to stop the model.

4. Use it: open http://localhost:8080 for a chat page, or see [Using it](#using-it) below.

`./serve.sh` starts in work mode, which leaves memory for your other apps. For better answers when you can close heavy apps such as Docker, start it with `MODE=focus ./serve.sh` instead. On a 16 GB MacBook Air M4 work mode writes about 27 tokens (word pieces) a second on prose and 33 to 37 on code, focus mode 25 to 27 and 32 to 36. All settings, measurements and fixes are in [mac/README.md](mac/README.md).

## Windows

Run the model on Windows itself, not inside WSL: Windows gives it all of the PC's memory and direct access to the graphics card, and WSL still reaches it at `localhost`.

1. Check the graphics driver: in PowerShell run `nvidia-smi` and look at "CUDA Version" at the top right. It must be 13.5 or newer; if not, update the driver from the NVIDIA app or nvidia.com/drivers.

2. Get the repository, in WSL or with Git for Windows:

   ```sh
   git clone https://github.com/pedrozok/local-llm.git
   ```

3. In PowerShell, go to the `windows` folder of the repository and run the setup (once). From a clone in WSL the folder is under `\\wsl.localhost`; replace `Ubuntu` and `<you>` with your distribution and user name:

   ```powershell
   Set-ExecutionPolicy -Scope Process Bypass
   cd \\wsl.localhost\Ubuntu\home\<you>\local-llm\windows
   .\setup.ps1
   ```

   It downloads into `C:\models\qwen4`, checking every file against its published checksum: llama.cpp with its CUDA runtime (0.7 GB), the UD-IQ4_XS model build (20.5 GB) and the n-gram table it uses (11.5 GB). It does not install the NVIDIA driver; it checks it and warns if it is too old. Other builds download only on request, for example `.\setup.ps1 -Quant UD-Q4_K_XL`.

4. Start the model, in the same PowerShell window or a new one (repeat the first two lines there):

   ```powershell
   .\serve.ps1
   ```

   It is ready when the log shows `listening on http://127.0.0.1:8080`. Leave the window open; Ctrl+C stops it.

5. To reach it from WSL, add these lines to `C:\Users\<you>\.wslconfig` (create the file if it does not exist), then run `wsl --shutdown` in PowerShell and reopen WSL:

   ```ini
   [wsl2]
   networkingMode=mirrored
   memory=8GB
   ```

The Windows setup follows Unsloth's recommendations but has not been run on that PC yet, so the expected speed (about 40 to 60 tokens a second) is an estimate and the memory settings may need tuning; [windows/README.md](windows/README.md) has the settings and how to tune them.

## Using it

Open http://localhost:8080 in a browser to chat. Any app or library that works with the OpenAI API can use the model with these settings:

| Setting | Value |
|---|---|
| Base URL | `http://localhost:8080/v1` |
| Model | `qwen4-35b-a3b` |
| API key | none (type anything if the app requires one) |

From a terminal:

```sh
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model": "qwen4-35b-a3b", "messages": [{"role": "user", "content": "Hello"}]}'
```

The model thinks briefly before answering (thinking effort `low`). On a test of 60 math and knowledge questions that scored 90%, against 80% with thinking off, at the same speed. A request can ask for more with `"reasoning_effort": "high"`; on Windows, turning thinking off is in [windows/README.md](windows/README.md), on the Mac it is `"reasoning_effort": "none"`.

## How it compares

On the 16 GB Mac, with the same 3-bit model and thinking off:

| Engine | Prose | Code |
|---|---|---|
| Splash (used here) | 26 tokens/s | 36 tokens/s |
| llama.cpp, tuned | 9.5 tokens/s | 11.6 tokens/s |
| Unsloth Studio | 4.3 tokens/s | 4.2 tokens/s |
| oMLX | 2.8 tokens/s | |

To compare engines on your own machines, each platform has a benchmark that measures any OpenAI-compatible server the same way, with the same prompts, so the results from every Mac and the PC go in one table: [mac/README.md](mac/README.md#comparing-engines) (Splash against Strata) and [windows/README.md](windows/README.md#comparing-engines) (llama.cpp against Betelgeuse and Strata).

For model quality, Artificial Analysis rates Qwen4-35B-A3B at 25 on its Intelligence Index with full thinking, close to OpenAI's GPT-6 Luna (23 to 28) and below Claude Haiku 5.5 (37).

## Sources

- [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) and [Unsloth's Qwen4 guide](https://unsloth.ai/docs/models/qwen4): the model files, their checksums and the recommended settings
- [RadixArk/Qwen4-35B-A3B-Dflash2](https://huggingface.co/RadixArk/Qwen4-35B-A3B-Dflash2): the small draft model Splash uses to speed up writing
- [Splash](https://github.com/incoai/splash), and [its issue 1033](https://github.com/incoai/splash/issues/1033) with the 16 GB measurements the Mac settings started from
- [llama.cpp](https://github.com/ggml-org/llama.cpp)
- [Artificial Analysis: Qwen4-35B-A3B](https://artificialanalysis.ai/models/qwen4-35b-a3b)
