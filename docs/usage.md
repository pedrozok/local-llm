# Using the models

This guide starts where the [README](../README.md) quick start ends: a model is installed and you want to work with it. Commands are written for the Mac. On Windows use `.\llm.ps1`, with options such as `-Mode` instead of `--mode`.

## Start and stop

```sh
./llm serve qwen4
```

The server is ready when the window shows `Ready` on the Mac, or `ready:` on Windows. Leave the window open while you work and press Ctrl+C to stop. One server runs one model, so to switch models stop it and start the other one.

`./llm list` shows what is installed and which build each mode uses.

## Choose a model and a build

Start with `qwen4` in its default mode. Change it when you have a reason to:

| You want | Use |
|---|---|
| Room for a browser, an editor and other apps | `./llm serve qwen4` |
| Better answers, with heavy apps closed (Mac) | `./llm serve qwen4 --mode focus` |
| Longer documents | `--context 128K`, which slows answers |
| Faster answers and less memory | `--context 32K` |
| Authorized security work that the stock model refuses | `./llm serve qwen4-uncensored` |

A build name such as `UD-IQ3_XXS` says how far the model was compressed: the number is roughly the bits per weight. More bits mean fewer mistakes, larger files and more memory. Each build and mode has to be installed once with `setup`.

On a 16 GB MacBook Air M4, the default mode writes 38 to 45 tokens a second and focus mode 30 to 33. Use the default mode there, for coding too: focus mode was slower and no more accurate in short tests, and leaves less memory free.

On the Windows PC, the default writes about 145 tokens a second for code and 115 for prose, and leaves about 11 GB of RAM free. There is no focus mode.

On a 24 GB MacBook Air M4, both modes write 35 to 52 tokens a second. The default mode leaves a third of the memory free, and focus mode, with its 4-bit build, leaves under a tenth, so use it only with everything else closed.

## Run it next to Docker

On a 16 GB Mac the default mode takes up to 10.4 GB, which leaves about 3 GB for Docker, an editor and a browser. In a test next to a program using 3 GB, that program never paused for more than 0.6 seconds. That should be enough for a database and a small API, but not for a large stack. These steps were not measured with Docker running:

1. Use the default mode, not focus mode.
2. Limit Docker's memory to 2 GB. In Docker Desktop this is under Settings, Resources.
3. Run only the database in Docker, and the API directly on the Mac, if you can.
4. Start Docker first, then the model. If memory is short, the engine refuses to start.
5. If the Mac still runs short, use a smaller context with `./llm serve qwen4 --context 32K` and lower opencode's limits to match, or give the model less memory with `./llm serve qwen4 -- --max-memory 9000M`, which makes it slower.

Memory pressure in Activity Monitor should stay green. For larger stacks, run the model on another machine and [use it over the network](#use-one-machines-model-from-another).

## Chat in the browser

Open http://localhost:8080. Conversations stay on your machine.

## Use it from code

The server speaks the OpenAI API, so any OpenAI client works with base URL `http://localhost:8080/v1` and any API key.

```sh
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen4-35b-a3b",
    "messages": [{"role": "user", "content": "Explain what a mutex is in two sentences."}]
  }'
```

The answer is in `choices[0].message.content`, and what the model thought before it in `reasoning_content`.

### How much it thinks

Models think before they answer, by default with high effort on every machine. More thinking helps with hard problems and takes longer. Set it in a request with `"reasoning_effort"`: `none`, `low`, `medium` or `high` (the default). Windows also has `xhigh`, and treats `medium` as `high`. For quicker answers in every app on the Mac, lower the default:

```sh
./llm serve qwen4 -- --default-reasoning-effort low
```

## Code with opencode

[opencode](https://opencode.ai) is a coding agent for the terminal. It reads and edits the files of a project and runs commands in it, using the local model.

1. Install it: `brew install opencode` on a Mac, or see [its site](https://opencode.ai) for Windows. Do this while you have internet.

2. Save this as `~/.config/opencode/opencode.json`. If you already have that file, add the `local` entry to its `providers`.

   ```json
   {
     "$schema": "https://opencode.ai/config.json",
     "model": "local/qwen4-35b-a3b",
     "providers": {
       "local": {
         "name": "Local",
         "package": "@opencode/ai/providers/openai-compatible",
         "settings": { "baseURL": "http://localhost:8080/v1", "apiKey": "none" },
         "models": {
           "qwen4-35b-a3b": {
             "capabilities": { "tools": true, "input": ["text"], "output": ["text"] },
             "limit": { "context": 65536, "input": 49152, "output": 16384 }
           }
         }
       }
     }
   }
   ```

   The model's name must be the one `serve` prints. For another model, add a second entry under `models` with its name. The limits must match the server: without them opencode assumes a far larger context, and with `--context 32K` they should be 32768, 24576 and 8192.

3. With the server running, start opencode in your project:

   ```sh
   cd my-project
   opencode
   ```

   Or give it one task without opening the interface:

   ```sh
   opencode run "The tests in test_stats.py fail. Find out why and fix stats.py."
   ```

`opencode models` should list `local/qwen4-35b-a3b`. If it does not, the config file is in the wrong place or is not valid JSON.

### Getting good results

- The first message is slow, about half a minute on a 16 GB Mac, while the model reads opencode's instructions. The next ones reuse them.
- Give one concrete task at a time, and name the files and the command that checks the result. A local model needs more direction than a large hosted one.
- Start a new session for a new task. A long conversation fills the context and slows every answer.
- To explore without changing anything, use the plan agent: `opencode run --agent plan "How does login work here?"`
- Work in a git repository and commit first, so you can review and undo what the agent did.
- `--auto` lets opencode run commands without asking. Leave it off unless the project is disposable.
- On Windows, the most recent conversations stay in memory, so their next message starts at once. Going back to an older one of 10,000 tokens takes about 2 seconds.
- The server answers one request at a time, so a second opencode session waits until the first is done. Closing opencode's window does not stop a session that is still working, because opencode's background service runs it. `opencode api session.active` lists the running sessions, and `opencode api session.interrupt --param sessionID=ID` stops one.

### Search the web

opencode can read a web page by itself when the model names its address. To let it search as well, add this to `~/.config/opencode/opencode.json`, next to `providers`:

```json
"websearch": { "provider": "exa" }
```

Exa works without an account. Searching needs internet, and every query goes to Exa's servers, so leave it out for work that has to stay on the machine. opencode also offers Firecrawl, Parallel, Tavily and TinyFish, which read an API key from an environment variable such as `TAVILY_API_KEY`.

Without this setting, opencode asks the first time the model wants to search, and its first option uses a provider picked at random, switching to another when it hits a rate limit. `opencode run` cannot ask, so the search fails there. To turn search off, use `"websearch": false`.

## Use one machine's model from another

On the machine with the model, start it with `--lan`. It prints its address and an API key:

```sh
./llm serve qwen4 --lan
```

On the other machine, put that address in opencode's `baseURL` and the key in `apiKey`. The key stays the same between starts. Use this only on a network you trust, since the traffic is not encrypted.

## Set up another machine from an external drive

This saves downloading the models again. The drive needs a copy made with `./llm mirror`; see [Offline use from an external drive](../README.md#offline-use-from-an-external-drive). Replace `/Volumes/Drive/AI` with your drive's folder.

1. Get the scripts from GitHub:

   ```sh
   git clone https://github.com/pedrozok/local-llm.git
   cd local-llm
   ```

   Without internet, use the copy on the drive instead: `cd /Volumes/Drive/AI/local-llm/files`.

2. Plug in the drive and install from it. The engine and the model are copied to the internal disk and checked:

   ```sh
   ./llm setup qwen4 --from /Volumes/Drive/AI
   ```

   Anything missing from the drive is downloaded. Add `--offline` to stop instead.

3. Eject the drive if you like, then start the model:

   ```sh
   ./llm serve qwen4
   ```

4. Set up opencode as described in [Code with opencode](#code-with-opencode).

On Windows, in PowerShell:

```powershell
git clone https://github.com/pedrozok/local-llm.git
cd local-llm
Set-ExecutionPolicy -Scope Process Bypass
.\llm.ps1 setup qwen4 -From E:\AI
.\llm.ps1 serve qwen4
```

Other models and modes install the same way, for example `./llm setup qwen4 --mode focus --from /Volumes/Drive/AI`.

Wait for `Mirror complete` before you unplug a drive that `mirror` is writing to, and eject it first. exFAT drives can lose data otherwise.
