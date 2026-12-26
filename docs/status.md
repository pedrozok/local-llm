# Status and next steps

Where the project stands, for picking it up on another machine. Last updated 2026-12-27. Update it when something here is settled.

## Goal

Good local models that work offline on three machines: a MacBook Air M4 with 16 GB, a MacBook Air M4 15" with 24 GB, and a Windows PC with an RTX 4070 SUPER (12 GB), 32 GB of RAM and a Ryzen 7 5700X3D. The main use is coding agents, with opencode first, so reliable tool calls and a 64K context matter most. Then come general chat and authorized security work.

## State

| Machine | State |
|---|---|
| MacBook Air M4, 16 GB | Done: measured, defaults chosen |
| MacBook Air M4, 24 GB | Defaults chosen, opencode works with web search. To be measured again with the 4-bit conversation memory. Docker not tried yet |
| Windows PC | Measured, defaults chosen. opencode and use from the Macs not tried yet |

An external exFAT drive holds a full `llm mirror` of the catalog: about 165 GB of models, both engines and a copy of this repository.

## Decisions

- Downloads come from the internet by default. The drive is a backup, used only with `--from`. Paths are always options, never fixed in the scripts.
- `catalog.json` is the only place that lists models, builds, engines and settings. Nothing large goes in git.
- Macs use Splash, and Windows uses Strata.
- Models think with high effort by default on every machine.
- On the Macs, Splash keeps the conversation in 4-bit (`--kv-format nvfp4`), which leaves more of its budget for the model.
- On Windows, the model leaves about 11 GB of RAM and 2 GB of GPU memory free when it loads, and writes no conversations to the SSD.
- On Windows, Qwen4 runs with the DFlash2 draft model, which makes it 40 to 50% faster at code without a measurable loss of quality.
- The drive keeps only what proves useful. Builds that lose on every machine are removed from the catalog and then from the drive, after the owner agrees to the list.
- Only `tools/speed.py` and the summary in [speeds.md](speeds.md) are published. Raw results stay on each machine.
- Uncensored models come from established publishers: huihui-ai for Qwen4.

## What the 16 GB Mac showed

- Qwen4 UD-IQ2_S is the default and UD-IQ3_XXS the focus mode. Speeds are in [speeds.md](speeds.md).
- opencode fixed a small bug and ran the tests by itself with the UD-IQ2_S build.
- Splash reads parts of a model from the SSD only for mixture-of-experts models such as Qwen4. A dense model has to fit in its memory budget, and on an Air it writes far slower, since it reads all its weights for every token.
- The default's budget is 10,400 MB. Next to a program using 3 GB, 10,800 MB froze that program for 26 to 53 seconds in each of three runs. 10,000 MB was slower and froze it once in three runs, for 17 seconds.
- Focus mode is only for when heavy apps are closed: next to the same program, it slowed that program to a crawl.
- Focus mode was no more accurate than the default: 39 against 41 of 50 maths and general knowledge questions, and 50 against 51 of 52 sums from a long prompt. Hard coding tasks were not compared.
- With the 4-bit conversation memory, the default found 12 of 12 facts in a 36,000-token chat, the same as with the 8-bit one.

## What the 24 GB Mac showed

The speeds here were measured with the 8-bit conversation memory. The catalog now uses the 4-bit one, which was faster on the 16 GB Mac, so these profiles count as untested until they are measured again.

- Qwen4 UD-IQ3_XXS stays the default, with its 13,648 MB budget: 36 to 49 tokens a second, with a third of the memory free. Speeds are in [speeds.md](speeds.md).
- Qwen4 UD-Q4_K_M is the focus mode, on Splash's automatic budget of about 20 GB: as fast as the default, but it leaves under a tenth of the memory free.
- On the default's budget, UD-Q4_K_M fell to 25 to 28 tokens a second, so 4-bit needs the focus budget.
- The uncensored Qwen4's default runs as fast as the stock one. Its focus build was not run, so that profile is still untested.
- opencode 2.5.1 fixed a small bug and ran the tests by itself with the default build, in about a minute. With `"websearch": { "provider": "exa" }` it searched the web and answered from the sources it found, without an Exa account.

## What the Windows PC showed

- Qwen4 UD-IQ4_XS on Strata is the default: about 145 tokens a second for code, with about 11 GB of RAM free. Speeds, heat and memory use are in [speeds.md](speeds.md).
- `--ram-keep-gib 10.5` is a narrow choice. Without it, Strata takes more RAM when more is free, and then has none left to keep conversations in. At 12, the model with its draft no longer fits, as [speeds.md](speeds.md) explains.
- With high effort it got 8 of 8 questions about a long file right.
- Qwen4 sometimes writes an end marker in the middle of its thinking, and the answer stays empty. Strata's `think_eos_ban` setting, on in the catalog, makes it carry on. An answer can still lose its last line this way; ask for the rest if it does. This is [Strata issue 9245](https://github.com/Niko1221/Strata/issues/9245).
- Stock Qwen4 answered 12 of 12 ordinary security questions, such as auditing one's own password hashes, so the uncensored model is only for what it refuses.
- Qwen4 needs Strata's `q4-lite` engine package. The one named `strata-engine` is for other models.
- Contexts of 32K and 128K start and answer. Their speed was not measured.

## Next

1. Measure both modes on the 24 GB Mac with the 4-bit conversation memory, as [speeds.md](speeds.md#measure-your-mac) explains, and mark them as tested. Then try a larger budget for the default, which left a third of the memory free.
2. Try the 24 GB Mac's default next to Docker with a database and an API running, and add measured figures to [usage.md](usage.md#run-it-next-to-docker).
3. Run opencode on the 24 GB Mac with the focus build.
4. Run opencode on the Windows PC.
5. Try `-Lan` from the Macs, so they can use the PC's model. The key check works on the PC itself.
6. When a new Strata version comes out, check whether [issue 9245](https://github.com/Niko1221/Strata/issues/9245) is fixed for good, and [issue 11933](https://github.com/Niko1221/Strata/issues/11933), a DFlash2 crash in very long agent sessions that did not happen here.
