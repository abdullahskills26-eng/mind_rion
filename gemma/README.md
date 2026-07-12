# Gemma 4

Everything needed to run Mindrion's reasoning on a local Gemma 4. Nothing here
downloads a model until you run the setup script — clone onto the GPU machine,
run one command, and it configures itself.

## The one command

```bash
python backend/scripts/setup_gemma.py
```

Identical on **Windows, macOS and Linux**. It will:

1. find Ollama, or install it (`brew` / `winget` / the official script)
2. start the runtime if it is not already listening on `:11434`
3. measure the machine's usable VRAM and pick the Gemma 4 size that fits
4. pull the model
5. register `mindrion` — Gemma 4 with the tutoring system prompt baked in ([Modelfile](Modelfile))
6. send a real prompt through it and print the answer
7. write `LLM_PROVIDER=ollama` into `backend/.env`

Then start the API and every agent uses Gemma:

```bash
cd backend && uvicorn main:app --reload
```

Useful flags:

| Flag | What it does |
|---|---|
| `--check` | Report what is installed. Changes nothing, downloads nothing. |
| `--model gemma4:31b` | Force a size instead of auto-detecting. |
| `--yes` | Skip the "this is several GB" prompt. |

## Which model gets picked

Auto-detected from VRAM (NVIDIA via `nvidia-smi`, Apple silicon via unified
memory, otherwise system RAM and CPU inference).

| VRAM | Model | Size | Context | Notes |
|---|---|---|---|---|
| 22GB+ | `gemma4:31b` | 20GB | 256K | Strongest dense model |
| 20GB+ | `gemma4:26b` | 18GB | 256K | Mixture-of-experts |
| 9GB+ | `gemma4:12b` | 7.6GB | 256K | **The default. Best quality per GB.** |
| 7GB+ | `gemma4:e4b` | 9.6GB | 128K | Edge model |
| under 7GB | `gemma4:e2b` | 7.2GB | 128K | Runs almost anywhere |

Every variant is **multimodal** (text + image), which is what lets the AI
Whiteboard send a photo of handwritten notes straight to the model instead of
running OCR in front of it and throwing away the working.

## Verifying it

```bash
curl localhost:8000/health/model
```

Tells you whether the runtime is up, whether the model is actually pulled, and
gives the exact command to fix it if not.

In the app, anything Gemma produced carries a **Gemma 4** badge; anything the
deterministic engine produced carries an **Engine** badge. That line is never
blurred — a student is entitled to know what wrote their exam.

## No GPU?

Two options, both fully supported.

**Google AI Studio** — same model family, no hardware:

```env
LLM_PROVIDER=google
GOOGLE_API_KEY=...        # https://aistudio.google.com/apikey
GOOGLE_MODEL=gemma-4-12b-it
```

**Nothing at all** — leave `LLM_PROVIDER=heuristic`. Every feature still works.
Papers are still targeted at the student's measured weak concepts, the study plan
is still computed from their real mastery gaps, the forgetting curve is still
real Ebbinghaus maths over their actual recall history, and the teacher heatmap
is still a live aggregation.

What you lose without a model is the *writing*: freshly-authored questions, prose
explanations, the AI Classroom, and reading handwriting. What you do not lose is
any of the intelligence — because the intelligence is in the data model, not in
the prose. Gemma 4 upgrades the reasoning; it does not switch the product on.

## Manual setup

If you would rather not run the script:

```bash
# 1. Install Ollama — https://ollama.com/download
# 2. Pull a model
ollama pull gemma4:12b

# 3. (optional) Register the tuned variant.
#    Replace {{BASE_MODEL}} in gemma/Modelfile with gemma4:12b first.
ollama create mindrion -f gemma/Modelfile

# 4. Start the runtime
ollama serve

# 5. Point the backend at it — backend/.env
#    LLM_PROVIDER=ollama
#    GEMMA_MODEL=gemma4:12b
```

## Thinking mode

Gemma 4 ships a configurable thinking mode. It is **off** by default because a
tutor that takes eight seconds to answer is a worse tutor. Turn it on for harder
reasoning:

```env
GEMMA_THINKING=true
```

The provider strips the reasoning block before parsing, so enabling it never
breaks JSON output.
