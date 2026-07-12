#!/usr/bin/env python3
"""
One command to bring Gemma 4 online.

    python backend/scripts/setup_gemma.py

Works the same on Windows, macOS and Linux. It:

    1. finds or installs the Ollama runtime
    2. starts it if it is not already listening
    3. picks the right Gemma 4 size for the machine it is running on
       (checks GPU VRAM, falls back to system RAM)
    4. pulls the model
    5. registers the tuned `mindrion` model from the Modelfile
    6. writes LLM_PROVIDER=ollama into backend/.env
    7. sends a real prompt through and prints the answer

Nothing here downloads anything until you run it. Cloning this repo onto the GPU
machine and running this one command is the whole setup.

    --model gemma4:31b   force a specific size instead of auto-detecting
    --check              report what is installed and change nothing
    --yes                do not prompt before the (multi-GB) download
"""

from __future__ import annotations

import argparse
import json
import platform
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

BACKEND = Path(__file__).resolve().parent.parent
ENV_FILE = BACKEND / ".env"
MODELFILE = BACKEND.parent / "gemma" / "Modelfile"

OLLAMA_HOST = "http://127.0.0.1:11434"

# Real Ollama tags. Gemma 4 is multimodal (text + image), which is what lets
# Mindrion send a photo of handwritten notes straight to the model.
#
#   e2b  ~7.2GB  128K ctx  — edge / laptop, also takes audio
#   e4b  ~9.6GB  128K ctx  — edge, stronger
#   12b  ~7.6GB  256K ctx  — the sweet spot for a single consumer GPU
#   26b  ~18GB   256K ctx  — MoE, needs a big card
#   31b  ~20GB   256K ctx  — strongest dense model
TIERS = [
    (22, "gemma4:31b", "31B dense — the strongest Gemma 4"),
    (20, "gemma4:26b", "26B mixture-of-experts"),
    (9, "gemma4:12b", "12B — best quality/VRAM trade-off"),
    (7, "gemma4:e4b", "E4B — edge model, runs on modest hardware"),
    (0, "gemma4:e2b", "E2B — smallest, will run almost anywhere"),
]

GREEN, YELLOW, RED, DIM, BOLD, RESET = (
    "\033[32m",
    "\033[33m",
    "\033[31m",
    "\033[2m",
    "\033[1m",
    "\033[0m",
)
if platform.system() == "Windows":
    # Older Windows terminals render the escapes literally.
    GREEN = YELLOW = RED = DIM = BOLD = RESET = ""


def say(message: str, kind: str = "info") -> None:
    prefix = {
        "ok": f"{GREEN}[ok]{RESET}",
        "warn": f"{YELLOW}[!]{RESET}",
        "err": f"{RED}[x]{RESET}",
        "info": f"{DIM}[·]{RESET}",
        "step": f"{BOLD}==>{RESET}",
    }[kind]
    print(f"{prefix} {message}")


# ---------------------------------------------------------------------------
# Ollama runtime
# ---------------------------------------------------------------------------


def ollama_path() -> str | None:
    found = shutil.which("ollama")
    if found:
        return found
    # Ollama's installers do not always put it on PATH straight away.
    candidates = {
        "Darwin": ["/usr/local/bin/ollama", "/opt/homebrew/bin/ollama",
                   "/Applications/Ollama.app/Contents/Resources/ollama"],
        "Windows": [
            str(Path.home() / "AppData/Local/Programs/Ollama/ollama.exe"),
            "C:/Program Files/Ollama/ollama.exe",
        ],
        "Linux": ["/usr/local/bin/ollama", "/usr/bin/ollama"],
    }.get(platform.system(), [])
    return next((c for c in candidates if Path(c).exists()), None)


def install_ollama() -> str | None:
    system = platform.system()
    say(f"Ollama is not installed. Installing for {system}...", "step")

    if system == "Darwin":
        if shutil.which("brew"):
            subprocess.run(["brew", "install", "ollama"], check=False)
        else:
            say("Homebrew not found.", "warn")
            print("\n  Download Ollama for macOS:  https://ollama.com/download/mac")
            print("  Then re-run this script.\n")
            return None

    elif system == "Linux":
        say("Running the official install script...", "info")
        subprocess.run(
            "curl -fsSL https://ollama.com/install.sh | sh", shell=True, check=False
        )

    elif system == "Windows":
        if shutil.which("winget"):
            subprocess.run(
                ["winget", "install", "--id", "Ollama.Ollama", "-e",
                 "--accept-source-agreements", "--accept-package-agreements"],
                check=False,
            )
        else:
            say("winget not found.", "warn")
            print("\n  Download Ollama for Windows:  https://ollama.com/download/windows")
            print("  Then re-run this script.\n")
            return None
    else:
        say(f"Unsupported platform: {system}", "err")
        return None

    return ollama_path()


def server_is_up() -> bool:
    try:
        with urllib.request.urlopen(f"{OLLAMA_HOST}/api/tags", timeout=2) as response:
            return response.status == 200
    except (urllib.error.URLError, OSError, TimeoutError):
        return False


def start_server(binary: str) -> bool:
    if server_is_up():
        say("Ollama is already running", "ok")
        return True

    say("Starting the Ollama server...", "step")
    creation_flags = 0x00000008 if platform.system() == "Windows" else 0  # DETACHED_PROCESS
    subprocess.Popen(
        [binary, "serve"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        creationflags=creation_flags,  # type: ignore[arg-type]
        start_new_session=platform.system() != "Windows",
    )

    for _ in range(30):
        if server_is_up():
            say("Ollama is listening on 127.0.0.1:11434", "ok")
            return True
        time.sleep(1)

    say("Ollama did not come up. Try running `ollama serve` in another terminal.", "err")
    return False


# ---------------------------------------------------------------------------
# Choosing a model that will actually fit
# ---------------------------------------------------------------------------


def detect_vram_gb() -> tuple[float, str]:
    """Best-effort VRAM detection. Falls back to system RAM."""
    # NVIDIA, on any platform
    if shutil.which("nvidia-smi"):
        try:
            output = subprocess.run(
                ["nvidia-smi", "--query-gpu=memory.total", "--format=csv,noheader,nounits"],
                capture_output=True, text=True, timeout=10, check=True,
            ).stdout.strip()
            largest = max(float(line) for line in output.splitlines() if line.strip())
            return largest / 1024, "NVIDIA GPU"
        except (subprocess.SubprocessError, ValueError):
            pass

    # Apple silicon: unified memory, the GPU can address most of it.
    if platform.system() == "Darwin" and platform.machine() == "arm64":
        try:
            total = int(
                subprocess.run(
                    ["sysctl", "-n", "hw.memsize"],
                    capture_output=True, text=True, timeout=5, check=True,
                ).stdout.strip()
            )
            # Leave headroom for the OS; Metal will not get all of it.
            return (total / 1024**3) * 0.65, "Apple silicon (unified memory)"
        except (subprocess.SubprocessError, ValueError):
            pass

    # Fall back to system RAM -- CPU inference works, it is just slow.
    try:
        if platform.system() == "Windows":
            output = subprocess.run(
                ["wmic", "computersystem", "get", "TotalPhysicalMemory"],
                capture_output=True, text=True, timeout=10, check=True,
            ).stdout
            total = int("".join(c for c in output if c.isdigit()))
            return (total / 1024**3) * 0.5, "system RAM (no GPU detected — CPU inference)"
        import os

        total = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
        return (total / 1024**3) * 0.5, "system RAM (no GPU detected — CPU inference)"
    except (subprocess.SubprocessError, ValueError, AttributeError, OSError):
        return 8.0, "unknown (assuming 8GB)"


def pick_model() -> tuple[str, str, float, str]:
    vram, source = detect_vram_gb()
    for minimum, tag, description in TIERS:
        if vram >= minimum:
            return tag, description, vram, source
    return TIERS[-1][1], TIERS[-1][2], vram, source


# ---------------------------------------------------------------------------
# Pull, register, verify
# ---------------------------------------------------------------------------


def installed_models(binary: str) -> list[str]:
    try:
        output = subprocess.run(
            [binary, "list"], capture_output=True, text=True, timeout=20, check=True
        ).stdout
    except subprocess.SubprocessError:
        return []
    return [
        line.split()[0]
        for line in output.splitlines()[1:]
        if line.strip()
    ]


def pull(binary: str, model: str) -> bool:
    say(f"Pulling {model} — this is the multi-GB download", "step")
    print()
    result = subprocess.run([binary, "pull", model])
    print()
    if result.returncode != 0:
        say(f"Could not pull {model}", "err")
        return False
    say(f"{model} is installed", "ok")
    return True


def register_modelfile(binary: str, base_model: str) -> bool:
    """Register `mindrion`: Gemma 4 with the tutoring system prompt baked in."""
    if not MODELFILE.exists():
        say(f"No Modelfile at {MODELFILE} — skipping", "warn")
        return False

    content = MODELFILE.read_text(encoding="utf-8")
    # The Modelfile ships with a placeholder so it is not pinned to one size.
    content = content.replace("{{BASE_MODEL}}", base_model)

    temporary = MODELFILE.parent / ".Modelfile.resolved"
    temporary.write_text(content, encoding="utf-8")

    say("Registering the tuned `mindrion` model...", "step")
    result = subprocess.run(
        [binary, "create", "mindrion", "-f", str(temporary)],
        capture_output=True, text=True,
    )
    temporary.unlink(missing_ok=True)

    if result.returncode != 0:
        say(f"Could not register: {result.stderr.strip()[:200]}", "warn")
        return False

    say("`mindrion` registered (Gemma 4 + the tutoring system prompt)", "ok")
    return True


def smoke_test(model: str) -> bool:
    """Send a real prompt. An installed model that cannot answer is not set up."""
    say("Sending a test prompt through the model...", "step")

    payload = json.dumps({
        "model": model,
        "messages": [{
            "role": "user",
            "content": (
                "A student thinks velocity and speed are the same thing. "
                "In one sentence, what is the single question you would ask to "
                "make them see the difference?"
            ),
        }],
        "stream": False,
        "options": {"temperature": 0.7, "num_predict": 120},
    }).encode()

    request = urllib.request.Request(
        f"{OLLAMA_HOST}/api/chat",
        data=payload,
        headers={"Content-Type": "application/json"},
    )

    try:
        started = time.perf_counter()
        with urllib.request.urlopen(request, timeout=180) as response:
            data = json.loads(response.read())
        elapsed = time.perf_counter() - started
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        say(f"The model did not respond: {exc}", "err")
        return False

    answer = (data.get("message") or {}).get("content", "").strip()
    if not answer:
        say("The model returned an empty response", "err")
        return False

    print()
    print(f"  {DIM}Gemma 4 says:{RESET}")
    for line in answer.splitlines():
        print(f"  {BOLD}{line}{RESET}")
    print()
    say(f"Model answered in {elapsed:.1f}s", "ok")
    return True


# ---------------------------------------------------------------------------
# .env
# ---------------------------------------------------------------------------


def update_env(model: str) -> None:
    updates = {
        "LLM_PROVIDER": "ollama",
        "GEMMA_MODEL": model,
        "OLLAMA_HOST": OLLAMA_HOST,
    }

    lines = ENV_FILE.read_text(encoding="utf-8").splitlines() if ENV_FILE.exists() else []
    seen: set[str] = set()

    for index, line in enumerate(lines):
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        key = stripped.split("=", 1)[0].strip()
        if key in updates:
            lines[index] = f"{key}={updates[key]}"
            seen.add(key)

    missing = [f"{k}={v}" for k, v in updates.items() if k not in seen]
    if missing:
        if lines and lines[-1].strip():
            lines.append("")
        lines.append("# Written by scripts/setup_gemma.py")
        lines.extend(missing)

    ENV_FILE.write_text("\n".join(lines) + "\n", encoding="utf-8")
    say(f"backend/.env updated — LLM_PROVIDER=ollama, GEMMA_MODEL={model}", "ok")


# ---------------------------------------------------------------------------


def main() -> int:
    parser = argparse.ArgumentParser(description="Set up Gemma 4 for Mindrion")
    parser.add_argument("--model", help="Force a tag, e.g. gemma4:31b")
    parser.add_argument("--check", action="store_true", help="Report status, change nothing")
    parser.add_argument("--yes", "-y", action="store_true", help="Skip the download prompt")
    args = parser.parse_args()

    print()
    print(f"{BOLD}  Mindrion — Gemma 4 setup{RESET}")
    print(f"  {DIM}{platform.system()} {platform.machine()} · Python {platform.python_version()}{RESET}")
    print()

    binary = ollama_path()

    if args.check:
        say(f"Ollama binary: {binary or 'not installed'}", "ok" if binary else "err")
        say(f"Server: {'running' if server_is_up() else 'not running'}",
            "ok" if server_is_up() else "warn")
        if binary:
            models = installed_models(binary)
            say(f"Installed models: {', '.join(models) if models else 'none'}",
                "ok" if models else "warn")
        vram, source = detect_vram_gb()
        tag, description, _, _ = pick_model()
        say(f"Detected {vram:.1f}GB via {source}", "info")
        say(f"Recommended: {tag} — {description}", "info")
        return 0

    if not binary:
        binary = install_ollama()
        if not binary:
            return 1
        say(f"Ollama installed at {binary}", "ok")

    if not start_server(binary):
        return 1

    if args.model:
        model, description = args.model, "requested explicitly"
        vram, source = detect_vram_gb()
    else:
        model, description, vram, source = pick_model()
        say(f"Detected {vram:.1f}GB of usable memory via {source}", "info")

    say(f"Selected {BOLD}{model}{RESET} — {description}", "info")

    if model in installed_models(binary):
        say(f"{model} is already installed", "ok")
    else:
        if not args.yes:
            print()
            answer = input(f"  Download {model}? This is several GB. [Y/n] ").strip().lower()
            if answer and answer not in ("y", "yes"):
                say("Cancelled. Nothing was downloaded.", "warn")
                return 0
        if not pull(binary, model):
            return 1

    registered = register_modelfile(binary, model)

    if not smoke_test(model):
        return 1

    # Prefer the tuned tag when registration succeeded.  Pointing the API at
    # the base Gemma tag silently bypasses Mindrion's baked-in system prompt.
    update_env("mindrion" if registered else model)

    print()
    say("Gemma 4 is live. Start the API and every agent will use it:", "step")
    print(f"    {BOLD}cd backend && uvicorn main:app --reload{RESET}")
    print()
    print(f"  {DIM}Verify at any time:  curl localhost:8000/health/model{RESET}")
    print()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print()
        say("Cancelled.", "warn")
        sys.exit(130)
