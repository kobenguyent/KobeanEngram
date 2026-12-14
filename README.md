# KobeanEngram

> **A human-like persistent memory & plain-text Markdown logbook for every AI provider on your Mac.**

AI sessions normally suffer from amnesia the moment you start a new chat or switch between providers (Claude, Gemini, OpenAI, Ollama, Copilot CLI, OpenCode, etc.). **KobeanEngram** is a native SwiftUI macOS application (zero external dependencies, pure Apple SwiftPM) that acts as a shared cognitive brain across **every** AI provider configured on your machine.

---

## Research-Backed Three-Tier Cognitive Memory Architecture

Rather than hiding memories inside an opaque vector black box, KobeanEngram implements a **File-First Cognitive Memory Engine** stored as 100% human-readable, Git-friendly, Obsidian-compatible Markdown files in `~/KobeanEngramVault/`:

```text
~/KobeanEngramVault/
├── MEMORY.md                   # Tier 1: Curated Core Memory (pinned standing rules & topic index)
├── USER.md                     # Tier 1: Developer profile & preferences
├── logbook/
│   └── YYYY-MM-DD.md           # Tier 2: Episodic Memory (chronological logbook auto-written every turn)
├── topics/
│   └── <topic>.md              # Tier 3: Semantic Knowledge Base (distilled durable facts & decisions)
├── sessions/
│   └── YYYY-MM-DD-HHmm-<id>.md # Full readable Markdown transcripts
└── ENGRAM_CONTEXT.md           # Exportable bridge snapshot for external terminal AI CLIs
```

### How Human-Like Recall Works on Every Prompt
1. **Core Orientation:** Always injects compact `MEMORY.md` + `USER.md` within a strict token cap.
2. **Working Continuity:** Loads the tail of today's + yesterday's episodic logbook (`logbook/YYYY-MM-DD.md`).
3. **Cue-Triggered Hybrid Recall (BM25 + Exponential Temporal Decay + Importance):**
   - Developer-aware tokenizer splits `camelCase`, `snake_case`, `kebab-case`, file paths, `#tags`, and `[[wikilinks]]`.
   - Okapi BM25 scores multi-field matches (weighting titles, section headings, tags, and wikilinks higher than raw prose).
   - Exponential temporal decay favors recent decisions over stale history ($\text{Recency} = e^{-\frac{\ln 2}{H} \Delta t}$), while `pinned: true` core notes never decay.
   - Typed prefixes (`Rule:`, `Preference:`, `Decision:`, `Fix:`, `Fact:`, `Todo:`) boost durable signals over transient chatter.
4. **1-Hop Associative Spread Activation:** Top recalled memories activate linked `[[topic]]` notes and strongly shared `#tags`.
5. **Sleep / Distill Consolidation:** One-click **Distill** (or `/distill`) uses your active AI provider to consolidate raw daily logbooks into clean semantic `topics/*.md` notes and `MEMORY.md` rules.
6. **Automatic Sensitive Data Redaction (Privacy First):** Before ANY text is persisted to `MEMORY.md`, `logbook/*.md`, `topics/*.md`, `sessions/*.md`, `ENGRAM_CONTEXT.md`, or `sessions.json`, `SensitiveDataRedactor` strips API keys (OpenAI, Anthropic, Google/Gemini, OpenRouter, AWS, GitHub, GitLab, Slack, Stripe, Hugging Face, npm, PyPI), PEM private keys, JWTs, HTTP `Authorization` headers, embedded DB/URL passwords, `.env`/JSON/YAML/CLI secrets, Luhn-verified credit cards, SSNs, email addresses, phone numbers, and custom blocked terms.
7. **Full Explainability:** Every turn displays a **Recalled N Engrams** pill, a **Redacted N** privacy shield badge when sensitive data was scrubbed, and an interactive **Recall Inspector** showing BM25 score, temporal recency decay, token budget usage, and exact Markdown provenance.

---

## Multi-Provider Support (All Local CLIs + Cloud APIs)

Switch providers mid-conversation or across sessions — they all read and write the exact same Markdown logbook:

- **Local Authenticated CLI Auto-Discovery:** `gemini`, `claude`, `codex`, `copilot`, `opencode`, and any custom local CLI (with working-directory attachment and one-click *Authenticate in Terminal*).
- **Local Ollama:** Auto-discovers locally pulled models from `http://127.0.0.1:11434/api/tags` and streams natively via `/api/chat`.
- **Cloud & Custom APIs (macOS Keychain Auth + Env Var Fallback):** OpenAI, Anthropic Claude, Google Gemini API, OpenRouter, and Custom OpenAI-Compatible endpoints (LM Studio, DeepSeek, Groq, xAI, vLLM).

- **External AI Migration & Auto-Discovery (`⇧⌘I`):** Automatically locates, previews, redacts, and imports pre-existing memories, context files (`CLAUDE.md`, `GEMINI.md`, `AGENTS.md`, `QODER.md`, `.cursorrules`, `.windsurfrules`, `.github/copilot-instructions.md`), and historical chat sessions from **Gemini CLI**, **Antigravity CLI**, **GitHub Copilot CLI**, **OpenCode (`opencode.db`)**, **Claude Code**, **Codex CLI**, **LM Studio**, **Aider**, and manual **ChatGPT / Claude.ai `conversations.json`** exports — with SHA-256 fingerprint deduplication so re-scans never duplicate imports!

### Built-in Slash Commands
- `/remember <fact>` — Immediately pins a standing rule or fact into `MEMORY.md` (zero API tokens).
- `/recall <query>` — Previews ranked BM25 + temporal decay recall hits from your vault.
- `/distill` — Consolidates recent daily logbooks into `topics/*.md`.

---

## Installing Locally on MacBook Pro (No Apple Developer Account Required!)

```bash
# 1. Build release binary, assemble KobeanEngram.app, ad-hoc sign, strip quarantine, install to /Applications & launch
make install

# Optional: create a local self-signed cert once so macOS Keychain & folder permissions persist across rebuilds
make cert
make install
```

You can also run directly during development:
```bash
make test
make run
```

---

## Automatic Releases & In-App Self-Updating

### GitHub Actions Workflows
- **[.github/workflows/ci.yml](.github/workflows/ci.yml):** Runs `swift test --parallel`, builds release binary, and verifies `.app` / `.zip` / `.dmg` / `SHA256SUMS.txt` packaging on every push and PR.
- **[.github/workflows/release.yml](.github/workflows/release.yml):**
  - **Fully Automatic on Push to `main`:** Computes the next SemVer from Conventional Commits (`feat:` → minor, `fix:` → patch, `!:` / `BREAKING CHANGE:` → major; skips docs-only or `[skip release]` commits), builds Universal binaries (`arm64` + `x86_64`), packages `.dmg`, `.zip`, and `SHA256SUMS.txt`, tags `vX.Y.Z`, and publishes the GitHub Release!
  - **One-Command Local Release:** Run `make release-dry` to preview or `make release` to test, tag, and push.
  - **Manual Dispatch:** Trigger from GitHub Actions UI with custom bump, explicit tag, or prerelease flag.

### In-App Auto-Updater
1. Checks GitHub Releases (`kobenguyent/KobeanEngram`) automatically on launch or via **KobeanEngram → Check for Updates…** (`⇧⌘U`).
2. Downloads the release `.zip` (or `.dmg` fallback) with live progress and cryptographically verifies SHA-256 against `SHA256SUMS.txt`.
3. Clicking **Close App & Install Update Now** spawns a detached updater helper, quits the running app cleanly, extracts and replaces `KobeanEngram.app` (stripping Gatekeeper quarantine flags), and relaunches the new version automatically!
