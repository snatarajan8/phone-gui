#!/usr/bin/env python3
"""Idempotently merge the PhoneGUI `ollama-local` provider into opencode's config.

Adds (or refreshes) the provider entry in ~/.config/opencode/opencode.jsonc,
preserving every other key (plugins, etc.). Backs the original up once, to
opencode.jsonc.bak-pre-phonegui. See docs/adr/0002-model-backend-ollama.md —
opencode's registry has no local `ollama` provider (only hosted `ollama-cloud`),
so we register a custom OpenAI-compatible provider pointed at local Ollama.

Uses the deprecated-but-honoured `provider` config key (verified against
opencode 1.18.27). If a future opencode drops it, migrate to the `providers`
key shape (schema: https://opencode.ai/config.json).
"""
import json
import re
import sys
from pathlib import Path

CFG = Path.home() / ".config" / "opencode" / "opencode.jsonc"
BACKUP = CFG.with_name(CFG.name + ".bak-pre-phonegui")
PROVIDER_ID = "ollama-local"

# Local Ollama models exposed to opencode. Keep in sync with what's pulled
# (`ollama list`); extra entries are harmless.
MODELS = {
    "qwen4:35b-a3b": {"name": "Qwen4 35B A3B (Ollama local)"},
    "qwen3.6:35b-a3b": {"name": "Qwen3.6 35B A3B (Ollama local)"},
    "qwen2.5-coder:14b": {"name": "Qwen2.5 Coder 14B (Ollama local)"},
}

PROVIDER = {
    "npm": "@ai-sdk/openai-compatible",
    "name": "Ollama Local",
    "options": {"baseURL": "http://127.0.0.1:11434/v1", "apiKey": "ollama"},
    "models": MODELS,
}


def load_jsonc(path: Path) -> dict:
    """Load opencode's .jsonc config tolerating comments/trailing commas."""
    if not path.exists():
        return {}
    text = path.read_text(encoding="utf-8")
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
        text = re.sub(r"(?m)//[^\n]*", "", text)
        text = re.sub(r",\s*([}\]])", r"\1", text)
        return json.loads(text)


def main() -> int:
    cfg = load_jsonc(CFG)

    section = cfg.get("provider")
    if not isinstance(section, dict):
        section = {}
    if section.get(PROVIDER_ID) == PROVIDER:
        print(f"{CFG}: '{PROVIDER_ID}' provider already present — nothing to do")
        return 0

    if CFG.exists() and not BACKUP.exists():
        BACKUP.write_text(CFG.read_text(encoding="utf-8"), encoding="utf-8")
        print(f"backed up {CFG} -> {BACKUP}")

    section[PROVIDER_ID] = PROVIDER
    cfg["provider"] = section

    CFG.parent.mkdir(parents=True, exist_ok=True)
    CFG.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
    print(f"merged '{PROVIDER_ID}' provider ({len(MODELS)} models) into {CFG}")
    return 0


if __name__ == "__main__":
    sys.exit(main())