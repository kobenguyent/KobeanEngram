/* ==========================================================================
   KobeanEngram — Interactive Docs & Landing Behavior
   Zero external dependencies · Pure vanilla ES6
   ========================================================================== */

(function () {
  const THEME_KEY = "kobeanengram-theme";
  const REPO_API = "https://api.github.com/repos/kobenguyent/KobeanEngram/releases/latest";

  /* ------------------------------------------------------------------
     1. Theme Persistence & Toggle
     ------------------------------------------------------------------ */
  function getPreferredTheme() {
    const saved = localStorage.getItem(THEME_KEY);
    if (saved === "dark" || saved === "light") return saved;
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches
      ? "light"
      : "dark";
  }

  function applyTheme(theme) {
    document.documentElement.setAttribute("data-theme", theme);
    const btn = document.getElementById("theme-toggle");
    if (btn) {
      btn.setAttribute("aria-label", theme === "dark" ? "Switch to light mode" : "Switch to dark mode");
      btn.innerHTML = theme === "dark"
        ? '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M4.93 4.93l1.41 1.41m11.32 11.32 1.41 1.41M2 12h2m16 0h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>'
        : '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>';
    }
  }

  const initialTheme = getPreferredTheme();
  applyTheme(initialTheme);

  document.addEventListener("DOMContentLoaded", () => {
    applyTheme(document.documentElement.getAttribute("data-theme") || initialTheme);

    const themeBtn = document.getElementById("theme-toggle");
    if (themeBtn) {
      themeBtn.addEventListener("click", () => {
        const next = document.documentElement.getAttribute("data-theme") === "dark" ? "light" : "dark";
        localStorage.setItem(THEME_KEY, next);
        applyTheme(next);
      });
    }

    // Mobile nav toggle
    const menuBtn = document.getElementById("mobile-menu-btn");
    const navLinks = document.getElementById("nav-links");
    if (menuBtn && navLinks) {
      menuBtn.addEventListener("click", () => {
        const isOpen = navLinks.classList.toggle("open");
        menuBtn.setAttribute("aria-expanded", String(isOpen));
      });
    }

    initShowcase();
    initCopyButtons();
    initLatestRelease();
    initVaultPreview();
    initDecayCalculator();
    initRedactionSandbox();
  });

  /* ------------------------------------------------------------------
     2. Interactive Screenshot Showcase + Lightbox (index.html)
     ------------------------------------------------------------------ */
  const SHOTS = {
    workspaceDark: {
      src: "screenshots/workspace-dark.png",
      alt: "KobeanEngram AI Workspace in macOS Dark Mode with Live Recall Inspector",
      title: "AI Workspace & Live Cognitive Recall Inspector",
      desc: "Switch providers mid-thread while inspecting exact BM25 + temporal decay scores, context token budget, logbook writes, and secret redaction badges.",
      badges: ["Live BM25 + Decay", "Token Cap 2,400", "Redaction Shield"]
    },
    workspaceLight: {
      src: "screenshots/workspace-light.png",
      alt: "KobeanEngram AI Workspace in macOS Light Mode",
      title: "Native macOS Light Appearance",
      desc: "Paper-crisp light canvas harmonized with Sapphire-to-Violet brand accents and native macOS split view chrome.",
      badges: ["Adaptive Theme", "Pure SwiftUI", "Retina 2x"]
    },
    vault: {
      src: "screenshots/vault-explorer-dark.png",
      alt: "KobeanEngram Memory Logbook and Markdown Vault Explorer",
      title: "Plain-Text Markdown Vault Explorer",
      desc: "Browse, search, simulate recall, and edit MEMORY.md, daily logbooks, semantic topics, and transcripts with live [[wikilink]] pills.",
      badges: ["Obsidian Compatible", "Git-Friendly", "Split Preview"]
    },
    migration: {
      src: "screenshots/import-migration-dark.png",
      alt: "KobeanEngram Auto-Discover and Historical AI Migration",
      title: "Auto-Discover & Migrate Past AI History",
      desc: "Automatically scans 13 local & exported AI sources (Claude Code, Antigravity, Gemini CLI, OpenCode, Copilot, Ollama Desktop, ChatGPT/Claude exports) with SHA-256 deduplication.",
      badges: ["13 Sources", "SHA-256 Dedup", "Pre-Import Redaction"]
    },
    providers: {
      src: "screenshots/providers-dark.png",
      alt: "KobeanEngram Multi-Provider Hub",
      title: "13 AI Providers — Local CLIs, Ollama & Cloud APIs",
      desc: "Auto-detects installed terminal CLIs and pulled Ollama models alongside Keychain-secured OpenAI, Anthropic, Gemini, OpenRouter, and OpenAI-compatible endpoints.",
      badges: ["7 Local CLIs", "Ollama Native", "macOS Keychain"]
    },
    settings: {
      src: "screenshots/settings-brain-dark.png",
      alt: "KobeanEngram Settings, Privacy Shield and Cognitive Recall Controls",
      title: "Privacy Shield & Cognitive Brain Controls",
      desc: "Fine-tune episodic & semantic decay half-lives, test the live redaction sandbox, export ENGRAM_CONTEXT.md, and run SHA-256 verified self-updates.",
      badges: ["Live Sandbox", "Half-Life Tuning", "Self-Updater"]
    }
  };

  function initShowcase() {
    const img = document.getElementById("showcase-img");
    if (!img) return;

    const titleEl = document.getElementById("showcase-title");
    const descEl = document.getElementById("showcase-desc");
    const badgesEl = document.getElementById("showcase-badges");
    const tabs = Array.from(document.querySelectorAll("[data-shot]"));

    function selectShot(key) {
      const shot = SHOTS[key];
      if (!shot) return;
      img.style.opacity = "0.25";
      setTimeout(() => {
        img.src = shot.src;
        img.alt = shot.alt;
        img.style.opacity = "1";
      }, 110);
      if (titleEl) titleEl.textContent = shot.title;
      if (descEl) descEl.textContent = shot.desc;
      if (badgesEl) {
        badgesEl.innerHTML = shot.badges.map((b) => `<span class="mini-badge">${b}</span>`).join("");
      }
      tabs.forEach((btn) => {
        const active = btn.getAttribute("data-shot") === key;
        btn.classList.toggle("active", active);
        btn.setAttribute("aria-selected", String(active));
      });
    }

    tabs.forEach((btn) => {
      btn.addEventListener("click", () => selectShot(btn.getAttribute("data-shot")));
    });

    // If visitor prefers light mode on initial load, start on Light Workspace tab
    if (document.documentElement.getAttribute("data-theme") === "light") {
      selectShot("workspaceLight");
    }

    // Lightbox modal
    const frame = document.getElementById("showcase-frame");
    const lightbox = document.getElementById("lightbox");
    const lbImg = document.getElementById("lightbox-img");
    const lbCap = document.getElementById("lightbox-caption");
    const lbClose = document.getElementById("lightbox-close");

    function closeLightbox() {
      if (lightbox) lightbox.classList.remove("open");
    }

    if (frame && lightbox && lbImg && lbCap) {
      frame.addEventListener("click", () => {
        lbImg.src = img.src;
        lbImg.alt = img.alt;
        lbCap.textContent = titleEl ? titleEl.textContent : img.alt;
        lightbox.classList.add("open");
      });
      lightbox.addEventListener("click", (e) => {
        if (e.target === lightbox) closeLightbox();
      });
      if (lbClose) lbClose.addEventListener("click", closeLightbox);
      document.addEventListener("keydown", (e) => {
        if (e.key === "Escape") closeLightbox();
      });
    }
  }

  /* ------------------------------------------------------------------
     3. Copy-to-Clipboard on Code Blocks
     ------------------------------------------------------------------ */
  function initCopyButtons() {
    document.querySelectorAll("[data-copy]").forEach((btn) => {
      btn.addEventListener("click", async () => {
        const targetId = btn.getAttribute("data-copy");
        const el = targetId ? document.getElementById(targetId) : btn.closest(".code-block")?.querySelector("pre");
        if (!el) return;
        try {
          await navigator.clipboard.writeText(el.innerText.trim());
          const orig = btn.textContent;
          btn.textContent = "Copied";
          btn.classList.add("copied");
          setTimeout(() => {
            btn.textContent = orig;
            btn.classList.remove("copied");
          }, 1600);
        } catch {
          btn.textContent = "Select & Copy";
        }
      });
    });
  }

  /* ------------------------------------------------------------------
     4. Hydrate Latest GitHub Release Tag & Direct DMG Link
     ------------------------------------------------------------------ */
  async function initLatestRelease() {
    const versionEls = document.querySelectorAll("[data-latest-version]");
    const dmgEls = document.querySelectorAll("[data-latest-dmg]");
    if (!versionEls.length && !dmgEls.length) return;

    try {
      const res = await fetch(REPO_API, { headers: { Accept: "application/vnd.github+json" } });
      if (!res.ok) return;
      const data = await res.json();
      if (data.tag_name) {
        versionEls.forEach((el) => (el.textContent = data.tag_name));
      }
      const dmg = Array.isArray(data.assets)
        ? data.assets.find((a) => typeof a.name === "string" && a.name.endsWith(".dmg"))
        : null;
      if (dmg && dmg.browser_download_url) {
        dmgEls.forEach((el) => {
          el.setAttribute("href", dmg.browser_download_url);
        });
      }
    } catch {
      // Gracefully keep static v1.3.0 + /releases/latest fallback
    }
  }

  /* ------------------------------------------------------------------
     5. Interactive Vault File Explorer (architecture.html)
     ------------------------------------------------------------------ */
  const VAULT_FILES = {
    "MEMORY.md": `---
title: Core Memory
tier: core
pinned: true
tags: [core, architecture, rules]
---
# Core Memory (MEMORY.md)

Standing facts, rules, and decisions injected on EVERY turn (capped at 30% of budget).

## Standing Rules & Preferences
- Rule: Prefer Swift 6 strict concurrency (actor isolation + Sendable models).
- Rule: Enforce automatic secret & PII redaction before writing to disk.
- Decision: Keep durable AI memory in Git-friendly Markdown inside ~/KobeanEngramVault/.

## Active Topics Index
- [[swift-concurrency]] — Actor isolation & structured cancellation
- [[sync-architecture]] — Local-first WAL + Lamport clock sync`,

    "USER.md": `---
title: Developer Profile
tier: core
pinned: true
tags: [profile, preferences]
---
# User Profile (USER.md)

- Preference: Role — macOS & systems developer on Apple Silicon.
- Preference: Workflow — Switches daily across Claude Code, Antigravity CLI, Gemini CLI & Ollama.
- Preference: Style — Concise, engineering-first answers with runnable verification steps.`,

    "logbook/2026-12-16.md": `---
title: Logbook 2026-12-16
tier: episodic
tags: [logbook, swift, sync-engine]
---
# Daily AI Logbook — 2026-12-16

## 09:42:10 — Claude Code CLI (claude-sonnet-4-5)
- Tags: #swift #concurrency #sync-engine
- Transcript: [[sessions/2026-12-16-0940-sync.md]]
- Recalled: topics/swift-concurrency.md, topics/sync-architecture.md
- Ask: Audit SyncPersistenceActor cancellation on branch switch
- Decision: Cancel previous syncTask cooperatively between atomic WAL frames.
- Redacted: 2 sensitive items scrubbed prior to write.`,

    "topics/swift-concurrency.md": `---
title: Swift Concurrency & Actor Isolation
tier: semantic
tags: [swift, concurrency, macos, sync-engine]
---
# Swift Concurrency & Actor Isolation

Distilled semantic knowledge consolidated via /distill (90-day half-life).

## Core Decisions
- Decision: Isolate SQLite / WAL writes inside SyncPersistenceActor.
- Fix: Avoid Task.detached inside SwiftUI .task so view dismissal cancels streams cleanly.

## Related Notes
- Linked to [[sync-architecture]] (triggers 1-hop associative spread activation!)`,

    "ENGRAM_CONTEXT.md": `# ENGRAM_CONTEXT.md — External CLI Bridge Snapshot

Auto-exported bridge file for external terminal agents (claude, gemini, codex, opencode, agy).
Always scrubbed through SensitiveDataRedactor before export.

- Core Memory (MEMORY.md + USER.md)
- Distilled Topic Summaries (topics/*.md)
- Recent Logbook Continuity (last 48h)`
  };

  function initVaultPreview() {
    const pre = document.getElementById("vault-file-preview");
    if (!pre) return;
    const buttons = Array.from(document.querySelectorAll("[data-vault-file]"));

    function selectFile(name) {
      pre.textContent = VAULT_FILES[name] || "";
      buttons.forEach((b) => b.classList.toggle("active", b.getAttribute("data-vault-file") === name));
    }

    buttons.forEach((b) => b.addEventListener("click", () => selectFile(b.getAttribute("data-vault-file"))));
    selectFile("MEMORY.md");
  }

  /* ------------------------------------------------------------------
     6. Interactive Temporal Decay & Recall Calculator (architecture.html)
        Exact formula from Sources/KobeanEngramCore/Memory/TemporalRecallEngine.swift
     ------------------------------------------------------------------ */
  function initDecayCalculator() {
    const svg = document.getElementById("decay-svg");
    if (!svg) return;

    const state = {
      tier: "episodic",
      ageDays: 14,
      normBM25: 0.85,
      recencyWeight: 0.28,
      typedBoost: 1.25,
      projectMatch: true
    };

    const HALF_LIVES = {
      core: Infinity,
      semantic: 90,
      episodic: 14,
      session: 7
    };

    const TIER_BOOST = {
      core: 1.20,
      semantic: 1.15,
      episodic: 1.00,
      session: 0.90
    };

    const ageInput = document.getElementById("calc-age");
    const bm25Input = document.getElementById("calc-bm25");
    const weightInput = document.getElementById("calc-weight");
    const projectInput = document.getElementById("calc-project");

    function recencyAt(days, tier) {
      const h = HALF_LIVES[tier];
      if (!isFinite(h)) return 1.0;
      return Math.exp(-(Math.LN2 / h) * days);
    }

    function render() {
      const rec = recencyAt(state.ageDays, state.tier);
      const base = (1 - state.recencyWeight) * state.normBM25 + state.recencyWeight * rec;
      const proj = state.projectMatch ? 1.25 : 1.0;
      const combined = base * TIER_BOOST[state.tier] * state.typedBoost * proj;

      document.getElementById("val-age").textContent = `${state.ageDays} days`;
      document.getElementById("val-bm25").textContent = state.normBM25.toFixed(2);
      document.getElementById("val-weight").textContent = state.recencyWeight.toFixed(2);

      document.getElementById("out-recency").textContent = rec.toFixed(3);
      document.getElementById("out-halflife").textContent = isFinite(HALF_LIVES[state.tier])
        ? `${HALF_LIVES[state.tier]}d`
        : "∞ (Pinned)";
      document.getElementById("out-combined").textContent = combined.toFixed(2);

      // Draw SVG decay curves (0..120 days)
      const W = 520, H = 220, padL = 40, padR = 16, padT = 18, padB = 30;
      const plotW = W - padL - padR;
      const plotH = H - padT - padB;
      const maxDays = 120;

      const xFor = (d) => padL + (d / maxDays) * plotW;
      const yFor = (v) => padT + (1 - v) * plotH;

      function pathFor(tier) {
        const pts = [];
        for (let d = 0; d <= maxDays; d += 2) {
          pts.push(`${d === 0 ? "M" : "L"}${xFor(d).toFixed(1)},${yFor(recencyAt(d, tier)).toFixed(1)}`);
        }
        return pts.join(" ");
      }

      const cx = xFor(Math.min(state.ageDays, maxDays));
      const cy = yFor(rec);

      const colors = {
        core: "#f59e24",
        semantic: "#3675f5",
        episodic: "#29c285",
        session: "#8a45eb"
      };

      svg.innerHTML = `
        <line x1="${padL}" y1="${yFor(1)}" x2="${W - padR}" y2="${yFor(1)}" stroke="currentColor" stroke-opacity="0.10" />
        <line x1="${padL}" y1="${yFor(0.5)}" x2="${W - padR}" y2="${yFor(0.5)}" stroke="currentColor" stroke-opacity="0.14" stroke-dasharray="4 4" />
        <line x1="${padL}" y1="${yFor(0)}" x2="${W - padR}" y2="${yFor(0)}" stroke="currentColor" stroke-opacity="0.18" />
        <text x="6" y="${yFor(1) + 4}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">1.0</text>
        <text x="6" y="${yFor(0.5) + 4}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">0.5</text>
        <text x="6" y="${yFor(0) + 4}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">0.0</text>
        <text x="${xFor(0)}" y="${H - 8}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">0d</text>
        <text x="${xFor(30) - 8}" y="${H - 8}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">30d</text>
        <text x="${xFor(60) - 8}" y="${H - 8}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">60d</text>
        <text x="${xFor(90) - 8}" y="${H - 8}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">90d</text>
        <text x="${xFor(120) - 22}" y="${H - 8}" fill="currentColor" fill-opacity="0.55" font-size="11" font-family="monospace">120d</text>
        ${["core", "semantic", "episodic", "session"].map((t) => `
          <path d="${pathFor(t)}" fill="none" stroke="${colors[t]}"
            stroke-width="${t === state.tier ? 3.2 : 1.5}"
            stroke-opacity="${t === state.tier ? 1 : 0.35}" />
        `).join("")}
        <line x1="${cx}" y1="${padT}" x2="${cx}" y2="${yFor(0)}" stroke="${colors[state.tier]}" stroke-opacity="0.4" stroke-dasharray="3 3" />
        <circle cx="${cx}" cy="${cy}" r="6.5" fill="${colors[state.tier]}" stroke="#ffffff" stroke-width="2" />
      `;
    }

    document.querySelectorAll("[data-calc-tier]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.tier = btn.getAttribute("data-calc-tier");
        document.querySelectorAll("[data-calc-tier]").forEach((b) => b.classList.toggle("active", b === btn));
        render();
      });
    });

    document.querySelectorAll("[data-calc-boost]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.typedBoost = parseFloat(btn.getAttribute("data-calc-boost"));
        document.querySelectorAll("[data-calc-boost]").forEach((b) => b.classList.toggle("active", b === btn));
        render();
      });
    });

    ageInput?.addEventListener("input", (e) => { state.ageDays = Number(e.target.value); render(); });
    bm25Input?.addEventListener("input", (e) => { state.normBM25 = Number(e.target.value); render(); });
    weightInput?.addEventListener("input", (e) => { state.recencyWeight = Number(e.target.value); render(); });
    projectInput?.addEventListener("change", (e) => { state.projectMatch = e.target.checked; render(); });

    render();
  }

  /* ------------------------------------------------------------------
     7. Client-Side Privacy Redaction Sandbox (architecture.html)
     ------------------------------------------------------------------ */
  function initRedactionSandbox() {
    const input = document.getElementById("redact-input");
    const output = document.getElementById("redact-output");
    const countEl = document.getElementById("redact-count");
    if (!input || !output) return;

    const rules = [
      { rx: /-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----/g, label: "REDACTED:PRIVATE_KEY" },
      { rx: /\b(sk-(?:proj-|ant-)?[A-Za-z0-9_-]{16,})\b/g, label: "REDACTED:API_KEY" },
      { rx: /\b(AIza[0-9A-Za-z_-]{20,})\b/g, label: "REDACTED:GEMINI_KEY" },
      { rx: /\b(gh[pousr]_[A-Za-z0-9]{20,})\b/g, label: "REDACTED:GITHUB_TOKEN" },
      { rx: /\b(AKIA[0-9A-Z]{16})\b/g, label: "REDACTED:AWS_KEY" },
      { rx: /\b(eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b/g, label: "REDACTED:JWT" },
      { rx: /(Bearer\s+)[A-Za-z0-9._~+/=-]{12,}/gi, label: "REDACTED:BEARER_TOKEN", keepPrefix: true },
      { rx: /((?:postgres|postgresql|mysql|mongodb|redis):\/\/[^:\s]+:)([^@\s]+)(@)/gi, label: "REDACTED:DB_PASSWORD", isUrl: true },
      { rx: /\b([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})\b/g, label: "REDACTED:EMAIL" }
    ];

    function escapeHtml(s) {
      return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    function runRedact() {
      let text = input.value;
      let count = 0;
      const placeholders = [];

      function token(label) {
        count++;
        const id = `__ENGRAM_TOK_${placeholders.length}__`;
        placeholders.push({ id, label });
        return id;
      }

      for (const r of rules) {
        if (r.keepPrefix) {
          text = text.replace(r.rx, (_, p1) => `${p1}${token(r.label)}`);
        } else if (r.isUrl) {
          text = text.replace(r.rx, (_, p1, _pw, p3) => `${p1}${token(r.label)}${p3}`);
        } else {
          text = text.replace(r.rx, () => token(r.label));
        }
      }

      let safeHtml = escapeHtml(text);
      for (const p of placeholders) {
        safeHtml = safeHtml.replace(p.id, `<span class="redacted-token">[${p.label}]</span>`);
      }

      output.innerHTML = safeHtml;
      if (countEl) {
        countEl.textContent = count === 0
          ? "0 sensitive items detected"
          : `${count} sensitive item${count === 1 ? "" : "s"} scrubbed before disk write`;
      }
    }

    input.addEventListener("input", runRedact);
    runRedact();
  }
})();
