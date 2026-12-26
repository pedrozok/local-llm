"""Measures how fast a model served by llm loads, reads and writes.

Usage: speed.py MODEL[:BUILD] [serve options] [-- engine options]
       speed.py --url http://127.0.0.1:8080 LABEL
The first form starts and stops the server itself. The second measures one that
is already running, and LABEL names the run in the results.
docs/speeds.md explains how to run it. Appends the full record of each run to
bench/speed.jsonl in the data folder and prints a row for docs/speeds.md.
"""
import json
import os
import pathlib
import re
import shutil
import signal
import statistics
import subprocess
import sys
import time
import urllib.request

REPO = pathlib.Path(__file__).resolve().parent.parent
WINDOWS = sys.platform == "win32"
if WINDOWS:
    DEFAULT_DATA = pathlib.Path(os.environ["LOCALAPPDATA"]) / "local-llm"
else:
    DEFAULT_DATA = pathlib.Path.home() / "Library/Application Support/local-llm"
DATA = pathlib.Path(os.environ.get("DATA_DIR") or DEFAULT_DATA)
PORT = 8097
BASE = f"http://127.0.0.1:{PORT}"
PROSE = "Write a detailed article about the history of the city of Lisbon."
CODE = "Write a Python class for an LRU cache with expiry times, with type hints and unit tests."
NO_THINKING = {"reasoning_effort": "none"}
TOOLS = [
    {"type": "function", "function": {
        "name": "read_file", "description": "Read a text file",
        "parameters": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}}},
    {"type": "function", "function": {
        "name": "search", "description": "Search the project for text",
        "parameters": {"type": "object", "properties": {"text": {"type": "string"}, "folder": {"type": "string"}},
                       "required": ["text"]}}},
]
TOOL_CASES = [
    ("Open src/app.py and tell me what it does.", "read_file", {"path": "src/app.py"}),
    ("Show me the contents of README.md.", "read_file", {"path": "README.md"}),
    ("Where is the text TODO used in the src folder?", "search", {"text": "TODO", "folder": "src"}),
    ("Find every use of parse_config in the project.", "search", {"text": "parse_config"}),
    ("What is 2 + 2? Answer directly.", None, None),
]


def ask(body, timeout=900):
    request = urllib.request.Request(
        BASE + "/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


def ready(server, limit=600):
    start = time.time()
    while time.time() - start < limit:
        if server.poll() is not None:
            return None
        try:
            # Nothing answers, or with 503, until the model is loaded: both are an OSError here.
            with urllib.request.urlopen(BASE + ("/health" if WINDOWS else "/ready"), timeout=5) as response:
                # Strata's /health also says whether the model is in memory.
                if not WINDOWS or json.load(response).get("loaded"):
                    return round(time.time() - start, 1)
        except OSError:
            pass
        time.sleep(1)
    return None


def shell(command):
    return subprocess.run(command, shell=True, capture_output=True, text=True).stdout.strip()


def gpu_memory():
    """Used and total MiB of the first NVIDIA GPU, or None without one."""
    try:
        out = subprocess.run(["nvidia-smi", "--query-gpu=memory.used,memory.total", "--format=csv,noheader,nounits"],
                             capture_output=True, text=True, check=True).stdout
        used, total = out.splitlines()[0].split(",")
        return int(used), int(total)
    except (OSError, subprocess.CalledProcessError, IndexError, ValueError):
        return None


def tool_ok(reply, name, wanted):
    calls = reply["choices"][0]["message"].get("tool_calls") or []
    if name is None:
        return not calls
    if len(calls) != 1 or calls[0]["function"]["name"] != name:
        return False
    given = json.loads(calls[0]["function"]["arguments"])
    return all(str(given.get(key, "")).strip("./") == value for key, value in wanted.items())


def measure():
    def rate(prompt):
        reply = ask({"messages": [{"role": "user", "content": prompt}], "max_tokens": 300, **NO_THINKING})
        return reply["timings"]["predicted_per_second"]

    rate("Say hello.")
    result = {}
    for name, prompt in (("prose", PROSE), ("code", CODE)):
        rates = [rate(f"{prompt} Version {i}.") for i in range(3)]
        result[name] = round(statistics.median(rates), 1)
        result[name + "_runs"] = [round(r, 1) for r in rates]
    # About 10,000 tokens, the size of a coding agent's first request.
    text = "\n".join(f"def step_{i}(value):\n    return value * {i} + {i % 7}\n" for i in range(480))
    reply = ask({"messages": [{"role": "user", "content": text + "\nWhat does step_300 return for value 2?"}],
                 "max_tokens": 60, **NO_THINKING})
    result["prompt_tokens"] = reply["usage"]["prompt_tokens"]
    result["read"] = round(reply["timings"]["prompt_per_second"])
    result["long_answer"] = reply["choices"][0]["message"]["content"]
    result["tool_calls"] = []
    for question, name, wanted in TOOL_CASES:
        reply = ask({"messages": [{"role": "user", "content": question}], "tools": TOOLS, "max_tokens": 2000})
        result["tool_calls"].append({"passed": tool_ok(reply, name, wanted), "reply": reply["choices"][0]["message"]})
    return result


def serve_command(spec, options, engine):
    if not WINDOWS:
        return [str(REPO / "llm"), "serve", spec, "--port", str(PORT), *options, "--", *engine]

    def quote(text):
        return "'" + text.replace("'", "''") + "'"

    # -Command, because -File cannot pass the list that -EngineArgs takes.
    words = ["&", quote(str(REPO / "llm.ps1")), "serve", quote(spec), "-Port", str(PORT)]
    words += [word if re.fullmatch(r"-[A-Za-z]+", word) else quote(word) for word in options]
    if engine:
        words += ["-EngineArgs", ",".join(map(quote, engine))]
    shell_exe = shutil.which("pwsh") or "powershell"
    return [shell_exe, "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", " ".join(words)]


def stop(server):
    if server.poll() is not None:
        return
    if WINDOWS:
        # The server is a child of PowerShell, so end the whole tree.
        subprocess.run(["taskkill", "/PID", str(server.pid), "/T", "/F"], capture_output=True)
    else:
        server.send_signal(signal.SIGINT)
    try:
        server.wait(30)
    except subprocess.TimeoutExpired:
        server.kill()


def gpu_left(record):
    memory = record["gpu_memory_mib"] = gpu_memory()
    return f"{memory[1] - memory[0]} MiB GPU" if memory else "?"


def save(record, label, memory_left):
    results = DATA / "bench"
    results.mkdir(parents=True, exist_ok=True)
    with open(results / "speed.jsonl", "a", encoding="utf-8") as out:
        out.write(json.dumps(record) + "\n")
    passed = sum(call["passed"] for call in record["tool_calls"])
    print(f"| {label} | {record['prose']:.0f} | {record['code']:.0f} | {record['read']} "
          f"| {passed} of {len(TOOL_CASES)} | {memory_left} |")


def measure_running(url, label):
    global BASE
    BASE = url.rstrip("/")
    try:
        with urllib.request.urlopen(BASE + "/v1/models", timeout=10) as response:
            served = json.load(response)["data"][0]["id"]
    except OSError as error:
        sys.exit(f"no server is ready at {BASE} ({error}): start one with serve and wait until it is listening")
    record = {"time": time.strftime("%Y-%m-%d %H:%M"), "spec": label, "url": BASE, "served": served}
    record.update(measure())
    save(record, label, gpu_left(record))


def measure_own(spec, options):
    results = DATA / "bench"
    results.mkdir(parents=True, exist_ok=True)
    log = results / "last-server.log"
    cut = options.index("--") if "--" in options else len(options)
    options, engine = options[:cut], options[cut + 1:]
    record = {"time": time.strftime("%Y-%m-%d %H:%M"), "spec": spec, "options": [*options, "--", *engine]}
    if not WINDOWS:
        record["mac"] = shell("sysctl -n hw.model hw.memsize").split()
        record["swap_before"] = shell("sysctl -n vm.swapusage")
    with open(log, "w") as out:
        server = subprocess.Popen(serve_command(spec, options, engine), stdin=subprocess.DEVNULL if WINDOWS else None,
                                  stdout=out, stderr=subprocess.STDOUT)
    try:
        record["load_seconds"] = ready(server)
        if record["load_seconds"] is None:
            sys.exit(f"the server did not start:\n{log.read_text(encoding='utf-8', errors='replace')[-1500:]}")
        record.update(measure())
        if WINDOWS:
            left = gpu_left(record)
        else:
            left = record["free_percent"] = shell("memory_pressure | tail -1").rsplit(" ", 1)[-1]
            record["swap_after"] = shell("sysctl -n vm.swapusage")
    finally:
        stop(server)
    # On Windows the engine options are what a run usually changes, so show them.
    save(record, " ".join([spec, *options, *(engine if WINDOWS else [])]), left)


def main():
    args = sys.argv[1:]
    if args[:1] == ["--url"] and len(args) == 3:
        measure_running(args[1], args[2])
    elif not args or args[0].startswith("-"):
        sys.exit(__doc__)
    else:
        measure_own(args[0], args[1:])


main()
