<p align="center">
  <img src="docs/assets/app-icon.png" width="104" height="104" alt="KobeanEngram App Icon" />
</p>

<h1 align="center">KobeanEngram</h1>

<p align="center">
  <strong>One human-like Markdown brain for every AI on your Mac.</strong><br />
  Switch freely between Claude, Gemini, Antigravity, Codex, Copilot, OpenCode, Ollama &amp; cloud APIs — without ever re-explaining your work.
</p>

<p align="center">
  <a href="https://github.com/kobenguyent/KobeanEngram/releases/latest">
    <img src="https://img.shields.io/github/v/release/kobenguyent/KobeanEngram?style=flat-square&color=3675F5&label=release" alt="Latest Release" />
  </a>
  <a href="https://kobenguyent.github.io/KobeanEngram/">
    <img src="https://img.shields.io/badge/website-GitHub%20Pages-8A45EB?style=flat-square&logo=githubpages&logoColor=white" alt="Website & Docs" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20Universal-16171E?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Universal" />
  <img src="https://img.shields.io/badge/SwiftUI-Zero%20Dependencies-F05138?style=flat-square&logo=swift&logoColor=white" alt="Pure SwiftUI" />
  <a href="https://github.com/kobenguyent/KobeanEngram/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/kobenguyent/KobeanEngram/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/kobenguyent/KobeanEngram?style=flat-square&color=29C285" alt="MIT License" />
  </a>
</p>

<p align="center">
  <a href="https://kobenguyent.github.io/KobeanEngram/"><strong>Explore Website</strong></a> &nbsp;·&nbsp;
  <a href="https://kobenguyent.github.io/KobeanEngram/architecture.html"><strong>Cognitive Architecture</strong></a> &nbsp;·&nbsp;
  <a href="https://kobenguyent.github.io/KobeanEngram/guide.html"><strong>Setup Guide</strong></a> &nbsp;·&nbsp;
  <a href="https://github.com/kobenguyent/KobeanEngram/releases/latest"><strong>Download macOS App</strong></a>
</p>

<br />

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/workspace-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/workspace-light.png" />
    <img src="docs/screenshots/workspace-dark.png" alt="KobeanEngram AI Workspace with live Cognitive Recall Inspector" width="100%" />
  </picture>
  <sub><b>AI Workspace &amp; Live Recall Inspector</b> — Switch providers mid-session while watching BM25 + temporal decay recall, token budget usage, logbook writes, and secret redaction happen in real time. Automatically adapts to macOS Dark &amp; Light appearances.</sub>
</p>

---

## Why KobeanEngram?

| Pillar | What you get |
| :--- | :--- |
| **Shared Cross-Provider Brain** | Claude Code, Antigravity CLI, Gemini CLI, Codex, Copilot, OpenCode, local Ollama, and cloud APIs all read and write the **same** memory vault. |
| **100% Plain Markdown Vault** | Zero vector black boxes. Everything lives in `~/KobeanEngramVault/` — human-readable, Git-versionable, and Obsidian-compatible. |
| **Explainable Cognitive Recall** | Combines Okapi BM25, exponential temporal decay, typed importance boosts (`Rule:`, `Decision:`, `Fix:`), and 1-hop `[[wikilink]]` spreading with per-turn provenance. |
| **Privacy-First Redaction Shield** | Automatically scrubs API keys, PEM private keys, JWTs, auth headers, DB passwords, credit cards, SSNs, emails, and custom blocked terms **before** anything touches disk. |
| **Pure Native macOS Speed** | Built in Swift 5.9+ &amp; SwiftUI with **zero third-party dependencies** — instant launch, Keychain-backed secrets, and in-app SHA-256 verified self-updates. |

---

## Product Tour

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/vault-explorer-dark.png" alt="Memory Logbook and Markdown Vault Explorer" width="100%" />
      <p><b>Memory Logbook &amp; Vault Explorer (<code>⌘2</code>)</b><br /><sub>Browse, search, simulate recall, and edit <code>MEMORY.md</code>, daily logbooks, semantic topics, and transcripts with live Markdown preview and <code>[[wikilink]]</code> pills.</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/import-migration-dark.png" alt="Auto-Discover and Import Past AI History" width="100%" />
      <p><b>Auto-Discover &amp; Migrate History (<code>⌘3</code>)</b><br /><sub>Scans Claude Code, Antigravity, Gemini CLI, OpenCode, Copilot, Ollama Desktop, ChatGPT/Claude exports &amp; repo rules with SHA-256 deduplication and secret scrubbing.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/providers-dark.png" alt="Multi-Provider Hub for Local CLIs, Ollama, and Cloud APIs" width="100%" />
      <p><b>13 AI Providers Unified (<code>⌘4</code>)</b><br /><sub>Auto-detects installed local CLIs and pulled Ollama models alongside Keychain-secured OpenAI, Anthropic, Gemini, OpenRouter, and OpenAI-compatible APIs.</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/settings-brain-dark.png" alt="Privacy Shield and Cognitive Recall Settings" width="100%" />
      <p><b>Privacy Shield &amp; Brain Tuning (<code>⌘5</code>)</b><br /><sub>Configure vault location, live redaction sandbox, token budget, episodic/semantic half-lives, associative spreading, and one-click GitHub updates.</sub></p>
    </td>
  </tr>
</table>

<details>
  <summary><b>Preview Native macOS Light Appearance</b></summary>
  <br />
  <img src="docs/screenshots/workspace-light.png" alt="KobeanEngram Light Appearance" width="100%" />
</details>

---

## How Three-Tier Cognitive Memory Works

```text
~/KobeanEngramVault/
├── MEMORY.md                   # Tier 1 · Pinned standing rules & topic index (never decays)
├── USER.md                     # Tier 1 · Developer profile & communication preferences
├── logbook/YYYY-MM-DD.md       # Tier 2 · Episodic memory auto-recorded every turn (14d half-life)
├── topics/<topic>.md           # Tier 3 · Distilled semantic knowledge & decisions (90d half-life)
├── sessions/<timestamp>-<id>.md# Full searchable Markdown session transcripts
└── ENGRAM_CONTEXT.md           # Exportable snapshot for external terminal AI CLIs
```

On every prompt, KobeanEngram assembles a strict **token-budgeted** (default `2,400` tokens) context block in five steps:

1. **Core Orientation** — Injects compact `MEMORY.md` + `USER.md` (capped at 30% of budget).
2. **Working Continuity** — Loads today's + yesterday's episodic logbook tail (capped at 20%).
3. **Hybrid Cue Recall** — Ranks chunks with developer-aware Okapi BM25 (`camelCase`, `snake_case`, paths, `#tags`) blended with exponential recency decay $e^{-\frac{\ln 2}{H}\Delta t}$, typed importance boosts (`Rule:`, `Decision:`, `Fix:`, `Preference:`), and `1.25×` active-project boost.
4. **1-Hop Associative Spread** — Activates linked `[[wikilink]]` notes and strongly shared `#tags` from the top 3 hits.
5. **Sleep / Distill Consolidation** — Run `/distill` (or `⇧⌘D`) to compress raw daily logbooks into clean `topics/*.md` notes.

> Dive deeper and experiment with the live interactive decay calculator on the [**Cognitive Architecture page →**](https://kobenguyent.github.io/KobeanEngram/architecture.html)

---

## Providers & Historical Sources

| Category | Supported Integrations |
| :--- | :--- |
| **Local Authenticated CLIs** | Claude Code (`claude`), Antigravity CLI (`agy`, with live tool-step streaming), Gemini CLI (`gemini`), OpenAI Codex (`codex`), GitHub Copilot (`copilot`), OpenCode (`opencode`), Custom CLI |
| **Local & Cloud APIs** | Local Ollama (`/api/tags` auto-discovery + `/api/chat` streaming), OpenAI, Anthropic Claude, Google Gemini API, OpenRouter, Custom OpenAI-Compatible (LM Studio, DeepSeek, Groq, xAI, vLLM) |
| **Historical Auto-Import (`⇧⌘I`)** | Claude Code, Antigravity CLI, Gemini CLI, OpenCode (`opencode.db`), GitHub Copilot CLI, Codex CLI, Ollama Desktop DB, LM Studio, Aider, Workspace Rules (`CLAUDE.md`, `GEMINI.md`, `AGENTS.md`, `QODER.md`, `.cursorrules`, `.windsurfrules`, `copilot-instructions.md`), ChatGPT &amp; Claude.ai `conversations.json` |

---

## Install & Run (macOS 14+)

### Option 1 — Download Pre-Built Universal App
Grab the latest signed `.dmg` or `.zip` (`arm64` + `x86_64`) from [**GitHub Releases**](https://github.com/kobenguyent/KobeanEngram/releases/latest), drag `KobeanEngram.app` to **Applications**, and use built-in **Check for Updates… (`⇧⌘U`)** thereafter.

### Option 2 — Build & Install Locally from Source (No Apple Developer Account Needed)
```bash
git clone https://github.com/kobenguyent/KobeanEngram.git
cd KobeanEngram

# Optional: create a local self-signed cert once so Keychain & folder permissions persist across rebuilds
make cert

# Build release binary, assemble KobeanEngram.app, sign, install to /Applications & launch
make install
```

Development commands:
```bash
make test   # Run full SwiftPM unit test suite in parallel
make run    # Launch debug build directly
```

---

## Slash Commands & Shortcuts

| Command / Shortcut | Action |
| :--- | :--- |
| `/remember <fact>` | Pin a standing rule or decision directly into `MEMORY.md` (zero API tokens) |
| `/recall <query>` | Preview ranked BM25 + temporal decay hits without calling an LLM |
| `/distill` / `⇧⌘D` | Consolidate recent daily logbooks into distilled `topics/*.md` notes |
| `/harness [name]` | List available harnesses or switch the session's active CLI/API harness |
| `/model [id]` | List available models for the active harness or switch the session's LLM |
| `/mode [plan\|accept-edits\|auto\|full\|default]` | Adjust the session's CLI execution / approval posture |
| `/effort [low\|medium\|high\|xhigh\|max\|none\|default]` | Adjust reasoning effort for the active session |
| `/preset [name]` | List or apply a saved Harness + LLM preset |
| `⌘1` – `⌘5` | Switch between Workspace, Logbook, Import, Providers, and Settings |
| `⌘\` · `⌘N` · `⇧⌘I` · `⇧⌘,` · `⇧⌘U` | Recall Inspector · New Session · Import History · Reload `config.json` · Check for Updates |

---

<p align="center">
  <a href="https://kobenguyent.github.io/KobeanEngram/">Website &amp; Interactive Docs</a> &nbsp;·&nbsp;
  <a href="https://kobenguyent.github.io/KobeanEngram/architecture.html">Cognitive Architecture</a> &nbsp;·&nbsp;
  <a href="https://kobenguyent.github.io/KobeanEngram/guide.html">Setup Guide</a> &nbsp;·&nbsp;
  <a href="LICENSE">MIT License</a>
</p>
