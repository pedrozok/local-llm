#!/usr/bin/env python3
"""Measures a running OpenAI-compatible server the same way whatever the engine
(Splash, Strata or another), so engines and machines can be compared. The same
prompts, request and arithmetic as windows/bench.ps1, so rows from a Mac and
from the PC belong in one table:
  prose, code  decode speed of a 300-token answer, and time to first token
  long         prefill speed of an 8K-token prompt (what coding agents wait on)
Every request starts with a unique id, so a prompt cache cannot help.
Thinking is turned off with llama.cpp's keys; Splash wants --extra (below).
Python 3.9 or newer, standard library only (macOS's /usr/bin/python3 works).
  ./bench.py                                      the server on port 8080
  ./bench.py --label splash --csv results.csv     also append the medians to a CSV
  ./bench.py --extra '{"reasoning_effort":"none"}'   Splash's way to turn thinking off
  ./bench.py --tests prose,code --runs 5          fewer tests, more runs
  ./bench.py --temperature 0                      greedy, as engines' own benchmarks
                                                  often are (drafts guess it best)
"""
import argparse
import csv
import json
import os
import platform
import statistics
import subprocess
import sys
import time
import urllib.request
import uuid

PROMPTS = {
    "prose": "Write a long story, at least 800 words, about a lighthouse keeper who finds a message in a bottle. Plain paragraphs, no title.",
    "code": "Write a complete Python module, at least 200 lines, with an LRU cache class (get, put, delete, resize, stats), type hints, docstrings and unittest tests. Code only.",
}
COLUMNS = ["Label", "Machine", "Temperature", "Test", "Runs", "PromptTokens", "Tokens", "TtftS",
           "DecodeTokS", "DecodeRange", "PrefillTokS", "ServerTokS", "ThinkingChunks", "Counted"]

# The server is on this machine: no system proxy in the way.
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def long_prompt(n):
    lines = [
        f"Item {i:04d}: the delivery to warehouse {i % 17} left at {i % 24:02d}:{i * 7 % 60:02d} "
        f"carrying {i * 13 % 90} boxes of parts."
        for i in range(1, n + 1)
    ]
    return "\n".join(lines) + "\n\nWhich warehouse did item 0007 go to? Answer with the number only."


def machine():
    def sysctl(key):
        return subprocess.run(["sysctl", "-n", key], capture_output=True, text=True).stdout.strip()
    if sys.platform == "darwin":
        mem = round(int(sysctl("hw.memsize")) / 2**30)
        return f"{sysctl('machdep.cpu.brand_string')}, {mem} GB, macOS {platform.mac_ver()[0]}"
    return platform.platform()


def bench_one(args, model, prompt, max_tokens):
    """Streams one answer and times it on this side: the first token and the rest."""
    body = {
        "model": model,
        "messages": [{"role": "user", "content": f"Request {uuid.uuid4()}.\n{prompt}"}],
        "max_tokens": max_tokens,
        "temperature": args.temperature,
        "top_p": 0.8,
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    # The Qwen4 template in llama.cpp needs both keys to turn thinking off.
    if not args.thinking:
        body["chat_template_kwargs"] = {"enable_thinking": False, "reasoning_effort": "off"}
    if args.extra:
        body.update(json.loads(args.extra))
    req = urllib.request.Request(f"{args.url}/chat/completions", data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    start = time.perf_counter()
    first = None
    chunks = thought = 0
    usage = timings = None
    with opener.open(req, timeout=1800) as resp:
        for raw in resp:
            line = raw.decode("utf-8", "replace").strip()
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            obj = json.loads(data)
            usage = obj.get("usage") or usage
            timings = obj.get("timings") or timings
            for c in obj.get("choices") or []:
                d = c.get("delta") or {}
                r = (d.get("reasoning_content") or "") + (d.get("reasoning") or "")
                if r or d.get("content"):
                    if first is None:
                        first = time.perf_counter() - start
                    chunks += 1
                    if r:
                        thought += 1
    end = time.perf_counter() - start
    if first is None:
        raise SystemExit("The server sent no tokens.")
    # Without usage in the stream, one chunk is counted as one token.
    counted = bool(usage and usage.get("completion_tokens"))
    n = int(usage["completion_tokens"]) if counted else chunks
    return {
        "prompt": int(usage.get("prompt_tokens") or 0) if usage else 0,
        "tokens": n,
        "counted": counted,
        "thought": thought,
        "ttft": first,
        "decode": (n - 1) / (end - first) if n > 1 and end > first else 0.0,
        "server": float((timings or {}).get("predicted_per_second") or 0),
    }


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--url", default="http://127.0.0.1:8080/v1")
    p.add_argument("--model", default="")
    p.add_argument("--tests", default="prose,code,long")
    p.add_argument("--runs", type=int, default=3)
    p.add_argument("--tokens", type=int, default=300)
    p.add_argument("--long-lines", type=int, default=400)
    p.add_argument("--temperature", type=float, default=0.7)
    p.add_argument("--thinking", action="store_true", help="leave thinking on")
    p.add_argument("--extra", default="", help="JSON fields added to every request")
    p.add_argument("--label", default="")
    p.add_argument("--csv", default="")
    args = p.parse_args()
    args.url = args.url.rstrip("/")
    tests = [t.strip() for t in args.tests.split(",") if t.strip()]
    if any(t not in ("prose", "code", "long") for t in tests):
        raise SystemExit("--tests must be prose, code or long.")
    prompts = dict(PROMPTS, long=long_prompt(args.long_lines))
    model = args.model
    if not model:
        with opener.open(f"{args.url}/models", timeout=30) as r:
            model = json.load(r)["data"][0]["id"]
    host = machine()

    print(f"Model {model} at {args.url}, temperature {args.temperature:g}, "
          f"{args.runs} runs per test after one warm-up\n{host}")
    bench_one(args, model, prompts["prose"], 32)
    rows = []
    for t in tests:
        rs = []
        for i in range(1, args.runs + 1):
            r = bench_one(args, model, prompts[t], 16 if t == "long" else args.tokens)
            if t == "long":
                print(f"  {t} {i}: {r['prompt']} prompt tokens, first token {r['ttft']:.2f} s")
            else:
                print(f"  {t} {i}: {r['tokens']} tokens, first token {r['ttft']:.2f} s, {r['decode']:.1f} tok/s")
            rs.append(r)
        decode = [r["decode"] for r in rs]
        server = [r["server"] for r in rs if r["server"] > 0]
        prefill = [r["prompt"] / r["ttft"] for r in rs if r["prompt"] > 0]
        rows.append({
            "Label": args.label,
            "Machine": host,
            "Temperature": f"{args.temperature:g}",
            "Test": t,
            "Runs": args.runs,
            "PromptTokens": int(statistics.median(r["prompt"] for r in rs)),
            "Tokens": int(statistics.median(r["tokens"] for r in rs)),
            "TtftS": round(statistics.median(r["ttft"] for r in rs), 2),
            "DecodeTokS": "" if t == "long" else round(statistics.median(decode), 1),
            "DecodeRange": "" if t == "long" else f"{min(decode):.1f}-{max(decode):.1f}",
            "PrefillTokS": round(statistics.median(prefill)) if t == "long" and prefill else "",
            "ServerTokS": round(statistics.median(server), 1) if t != "long" and server else "",
            "ThinkingChunks": int(statistics.median(r["thought"] for r in rs)),
            "Counted": "usage" if all(r["counted"] for r in rs) else "chunks",
        })

    shown = COLUMNS[3:]
    widths = {c: max(len(c), *(len(str(r[c])) for r in rows)) for c in shown}
    print()
    print("  ".join(c.rjust(widths[c]) for c in shown))
    print("  ".join("-" * widths[c] for c in shown))
    for r in rows:
        print("  ".join(str(r[c]).rjust(widths[c]) for c in shown))
    print()
    if any(r["Counted"] == "chunks" for r in rows):
        print("Warning: the server sent no token count, so stream chunks were counted as tokens; "
              "an engine that sends several tokens per chunk reads slower than it is.", file=sys.stderr)
    if any(r["ThinkingChunks"] > 0 for r in rows):
        print("Warning: the model thought before answering; the speeds still count every token, but --extra "
              "may be needed to turn thinking off on this engine (Splash: '{\"reasoning_effort\":\"none\"}').",
              file=sys.stderr)
    if args.csv:
        new = not os.path.exists(args.csv) or os.path.getsize(args.csv) == 0
        with open(args.csv, "a", newline="") as f:
            w = csv.DictWriter(f, fieldnames=COLUMNS, quoting=csv.QUOTE_ALL)
            if new:
                w.writeheader()
            w.writerows(rows)


if __name__ == "__main__":
    main()
