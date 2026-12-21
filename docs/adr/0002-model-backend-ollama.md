# ADR-0002: Model backend — Ollama on the lab machine, wired differently per agent

- **Status:** Accepted
- **Date:** 2026-12-20

## Context

Both agents must run against local Ollama models on the lab machine (no cloud API keys,
data stays in the lab). The two agents speak different protocols:

- **Claude Code** speaks the Anthropic Messages API.
- **opencode** speaks provider-agnostic AI SDK providers sourced from models.dev.

## Findings (verified empirically on amd-halo, 2026-12-20)

1. **Ollama 0.40.25 exposes a native Anthropic-compatible API.**
   `POST http://127.0.0.1:11434/v1/messages` with an Anthropic-format body returns a
   real Anthropic-format response (model `qwen4:35b-a3b`). Claude Code therefore needs
   only: `ANTHROPIC_BASE_URL=http://127.0.0.1:11434` plus
   `ANTHROPIC_DEFAULT_{SONNET,OPUS,HAIKU}_MODEL=<model>` to pin what each alias maps
   to. No proxy (litellm etc.) required. No API key needed for local Ollama.
2. **opencode's registry has no local `ollama` provider.** `opencode models` lists only
   `opencode/*` built-ins; `-m ollama/<model>` fails with
   `ProviderModelNotFoundError: Model not found … Did you mean: ollama-cloud?`.
   models.dev contains `ollama-cloud` (hosted, `https://ollama.com/v1`) — not local.
   A **custom provider** fixes this:
   ```jsonc
   "provider": {
     "ollama-local": {
       "npm": "@ai-sdk/openai-compatible",
       "name": "Ollama Local",
       "options": { "baseURL": "http://127.0.0.1:11434/v1", "apiKey": "ollama" },
       "models": { "qwen4:35b-a3b": {…}, "qwen3.6:35b-a3b": {…}, "qwen2.5-coder:14b": {…} }
     }
   }
   ```
   Verified: models list shows `ollama-local/*` and a live completion round-trips
   (`opencode run -m ollama-local/qwen4:35b-a3b` → model replied).

## Decision

- Claude wiring lives in `server/env/agent.env` (mirrors the env the working desktop
  session already uses).
- opencode wiring is merged into the user's live `~/.config/opencode/opencode.jsonc`
  by `server/merge_opencode_config.py` (backup kept; idempotent).
- The custom provider uses opencode's **deprecated `provider` key** (still honoured in
  1.18.27 — proven empirically). The current schema also exposes a `providers` key
  (`Config.ProviderEncoded` with `settings`/`discovery` fields); its exact shape for
  local Ollama is unverified, so we use the proven one.
- Model pinning for opencode happens at launch (`lab-opencode` execs
  `opencode -m ollama-local/qwen4:35b-a3b`), *not* via a global default-model change,
  so desktop opencode usage is unaffected.

## Consequences

- **Positive:** zero cloud dependencies; both agents verified working against local
  models; user's existing opencode config/plugins preserved (merge is additive).
- **Negative:** two different wirings to learn/maintain; `provider` key is deprecated —
  on an opencode upgrade that drops it, migrate the merge script to the `providers` key
  shape (schema is fetchable from https://opencode.ai/config.json).
- Model choice (`qwen4:35b-a3b` default) is a one-line change in two files; agent
  quality with local models depends on the model's tool-calling (see TROUBLESHOOTING §6).