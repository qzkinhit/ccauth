# ccauth

[简体中文](README.md) | English

A unified workbench for managing AI coding relay stations, testing live model availability, routing Codex & Antigravity across multi-tier failover relays, orchestrating 6-role multi-model collaboration, injecting scientific de-AI writing rules, and monitoring call logs, alongside one-command official account switching for Claude Code, Antigravity, Codex, and Gemini CLI.

Ships with a native macOS app (Apple Silicon + Intel Universal), a Windows desktop GUI, and a zero-dependency single-file Python CLI.

![Relay Station Management & Check-in](docs/screenshots/stations.png)

## Why ccauth

Daily workflows across Claude Code, Antigravity, and Codex often combine official subscriptions with several community or NewAPI/OneAPI/Sub2API relay stations. Four friction points quickly emerge:

1. **Listed in `/v1/models` does not mean usable**: relays routinely list `gpt-6.2-sol`, `gpt-6.2-astra`, or `gemini-4-neon` while actual calls fail with `no available channel`, saturated pools, or protocol mismatches. Stale relays cluttering Antigravity and Codex become painful to maintain.
2. **Fragmented check-ins, balances, and anti-ban limits**: different relays require web-button check-in, login-bonus check-in, headless browser Aliyun-shield check-in, or Sub2API check-in, while repetitive `ping` probes risk automated account bans.
3. **Single-upstream lock-in**: Codex sends the main agent and all spawned subagents to a single provider; the Antigravity desktop app has no built-in API-key mode or step-level model splitting.
4. **Multi-model research & engineering orchestration**: frontier research and coding benefit from a lead decision model owning core code and manuscript prose while delegating writing review, idea brainstorming, batch experiments, adversarial proof checking, and editable academic figure generation to specialized models.

`ccauth` consolidates all of this into `~/.ccauth` (`0700`/`0600` permissions) and a 7-tab desktop workbench where every UI action runs the `ccauth` CLI directly.

---

## Seven-Tab Workbench Overview

### 1. Station Management & Check-in (Unified Account Pool & Live Model Probes)

All third-party relays live in Tab 5 (`1 account = 1 API key`):

- **Persisted last-known balances**: queries remaining and used quota without spending model tokens; if a relay temporarily times out, the last valid balance is preserved with a refresh notice.
- **Five check-in modes & scheduled daily runs**: supports API-key-only, NewAPI button check-in, login-bonus check-in, headless Chrome browser-shield check-in, and Sub2API check-in via `launchd` (macOS) or Task Scheduler (Windows).
- **LeetCode Hot 100 coding probes with anti-ban protection**: tests real code generation using concise LeetCode Hot 100 Python tasks instead of synthetic `ping` traffic, enforces a 1 to 2 probes/day anti-ban guard per station, supports multi-select batch probing, and queues clicks on additional stations without graying out the UI while a probe is running.

### 2. Codex Management (Official OAuth + Pure Third-Party Direct Switch + Multi-Tier Failover)

![Codex Management & Priority Failover Routing](docs/screenshots/codex.png)

- **Three clean operating modes**: switch between saved OpenAI OAuth logins (`official`), pure third-party relay direct mode (`ccauth codex use <station>` without starting any local proxy, writing `OPENAI_API_KEY` + `[model_providers.custom]` straight into `~/.codex` just like CC Switch while automatically backing up your official OAuth login), or the optional local split router (`127.0.0.1:18766` on both macOS and Windows).
- **One-click sync of usable stations & models**: `Sync Available` builds clean priority failover tiers (`gpt-6.1-sol`, `gpt-6.2-sol`, `gpt-6-astra`, `gpt-6.2-astra`) from the latest probe results and prunes broken stations from Codex while preserving their keys in Station Management.
- **Session-sticky load sharing & subagent effort control**: distributes sessions across same-tier stations by session hash (preserving upstream prompt caches), fails over automatically on 429/503, and enforces custom subagent reasoning effort (e.g. `max`).
- **One-click model fingerprint of official accounts**: every saved official account has a fingerprint button, with a choice of model, reasoning effort and fast. The test asks 3 questions through the official `codex` program and compares the answers with the open fingerprint library [Dubias](https://github.com/Ikaleio/dubias), which names the closest model and its probability. It switches no account, runs only when you start it, and uses a little quota. When a saved sign-in has expired, ccauth asks first, then Codex renews it and it is saved with the account again.

![Model fingerprint of official accounts](docs/screenshots/fingerprint.png)

### 3. Antigravity (Official Google Accounts + Local Bridge & Step Routing)

![Antigravity Official & Third-Party Relay Management](docs/screenshots/agy.png)

- **Isolated official & relay modes**: switch between saved Google logins and third-party Gemini relays via a local bridge (`127.0.0.1:18765`). Google OAuth tokens, project IDs, and official `installation_id`s are never sent to third-party relays.
- **One-click model fingerprint of official accounts**: as on the Codex page, with a choice of model and effort. It switches no account and neither reads nor changes the keychain. On Windows it tests the account that is signed in.
- **One-click sync & step-level cost saving**: syncs stations with verified Gemini availability (e.g. `gemini-4-neon1`, `gemini-4-neon`), routes tool-result turns to a cheaper model (`cheap`), routes marked writing turns to a writer model (`writer`), and fails over across backup keys (`fallback`).

### 4. Six-Role Multi-Model Collaboration (Supports Official Antigravity Google Accounts)

![Six-Role Collaboration Mode](docs/screenshots/collab.png)

- **Choice of Lead Decision Model**: Claude (default), Antigravity (Gemini), or Codex owns architectural decisions, core algorithm code, and core manuscript prose.
- **Direct Antigravity Official Google Account support**: Gemini collaboration roles (Writing Reviewer, Idea Agent, Figure Draft & Visual Refinement) can run directly through your signed-in or saved Antigravity Official Google Account (`official` or `official:<name>`) without spending third-party relay balance, even while Tab 1 is switched to a third-party relay.

### 5. Scientific Writing Rules (Default ON + Auto-Sync from research-builder)

![Scientific Writing Rules & Terminology Normalizer](docs/screenshots/writing.png)

- **Hardcoded academic prose pillars (enabled by default, toggleable anytime)**: injects an isolated `<!-- ccauth writing: begin -->` rule block into `~/.claude/CLAUDE.md`, `~/.gemini/config/GEMINI.md`, and `~/.codex/AGENTS.md`:
  1. **Remove all mannered prose**: rigorous scientific tone; bans em-dashes and semicolons in prose, avoids explanatory-colon and parenthetical overuse, and forbids rhetorical fragments, forced triads, `"not X, but Y"` inflation, and anthropomorphic verbs (`the model believes / realizes / refuses`).
  2. **Grice's Cooperative Principle & four maxims**: Quantity (complete without redundancy), Quality (backed by exact records, zero timid disclaimers), Relation (answer first), and Manner (clear SVO order, zero AI meta-filler or suspenseful riddle prose).
  3. **Front-to-back linear readability for broad-area reviewers**: defines every symbol and acronym at first use and keeps figure/table captions self-contained so reviewers never have to hunt forward for definitions.
- **Bilingual banned words & scientific terminology normalizer**: ships curated Chinese & English AI-cliché redlines (`闭环`, `红线`, `delve`, `tapestry`, `pivotal`, `silver bullet`, etc.) and domain terminology mappings (`污染 / data pollution` -> `数据错误 / data error`, `拒绝约束 / rejection constraint` -> `否定约束 / denial constraint (DC)`, etc.), supports custom additions via GUI or `ccauth writing ban/term add`, and scans `.tex` / `.md` / `.docx` / `.pptx` manuscripts via `ccauth writing check`.
- **One-click auto-extraction from [research-builder](https://github.com/qzkinhit/research-builder)**: directly syncs the latest redlines and terminology tables from the author's open-source scientific research skill suite **[research-builder](https://github.com/qzkinhit/research-builder)** (covering the 5-stage empirical paper workflow, theorem falsification & grading, 32 academic de-AI patterns, and pre-submission LaTeX/Word/PPTX auditors, paired with the desktop bilingual LaTeX editor **[BiWrite](https://github.com/zzccppp/biwrite)**).

### 6. Unified Call Logs (Strictly Excludes Claude Official Traffic)

![Unified Call Logs](docs/screenshots/calllog.png)

- Aggregates live request logs across the Antigravity bridge, Codex router, and Collaboration agents with model mapping, failover hop traces, TTFB, total latency, token counts, and prompt/reply inspection.
- **Zero interference with Claude official accounts**: `ccauth` never proxies, intercepts, or monitors official Claude Code requests.

### 7. One-Click Config Export & Import

Share your configured relay stations, failover routes, and 6-role collaboration setup as a single JSON bundle from the toolbar or CLI (`--no-keys` exports a sanitized key-free template).

### Works with BiWrite: Import Your Writing Models in One Click

[BiWrite](https://github.com/zzccppp/biwrite) is an open-source bilingual paper editor for macOS and Windows. Its translation and writing assistant use your own model endpoints. In BiWrite, open Settings and choose **Import from ccauth** to read the stations, API keys and probe results that `ccauth` keeps on this computer.

- The list follows the last probe of `ccauth`. Available models come first and are selected. The others are folded below and can be selected by hand. Stations that do not accept BiWrite are not imported.
- Importing sends no request to any station, and BiWrite never probes models by itself. Probe in `ccauth`, or click **Test** in BiWrite.
- Several keys of one station become one key pool. Endpoints already in BiWrite stay as they are.
- Both programs read and write on this computer only. Keys pass through no other server.

The **导入到 BiWrite** button at the top right of the desktop app opens BiWrite, or its download page if it is not installed.

---

## Download & Install

### Desktop Apps

Download prebuilt packages from [GitHub Releases](https://github.com/qzkinhit/ccauth/releases/latest):

- **macOS (macOS 14+, Universal Apple Silicon + Intel)**: download `ccauth-macos-universal.zip`, extract `ccauth.app`, and move it to `/Applications`. Includes full-screen adaptive font scaling (`⌘+` / `⌘-` / `⌘0`) and smart menu-bar stashing on window close (`×` or `⌘W`): folds directly into the [CleanQuit](https://github.com/qzkinhit/CleanQuit) menu-bar icon when CleanQuit is installed, or shows a standalone menu-bar icon automatically when CleanQuit is not installed.
- **Windows (x64 portable)**: download `ccauth-windows-x64.zip`, extract the folder (keeping `ccauth-gui.exe` next to `ccauth.exe`), and run `ccauth-gui.exe`.

### CLI Install (macOS / Linux, Python 3.8+ standard library only)

```sh
curl -fsSL https://raw.githubusercontent.com/qzkinhit/ccauth/main/install.sh | sh
```

---

## How Collaboration Mode Works Under the Hood

Collaboration Mode does not wrap your terminal in a custom chat loop. Instead, it works through three clean layers:

1. **Marked rule-block injection into global instruction files**
   Turning collaboration on (`ccauth collab on`) writes a self-contained section bounded by `<!-- ccauth collab: begin -->` and `<!-- ccauth collab: end -->` into the active lead client's global instruction file (`~/.claude/CLAUDE.md` for Claude, `~/.gemini/config/GEMINI.md` for Antigravity, or `~/.codex/AGENTS.md` for Codex), leaving all your existing personal rules untouched.
2. **On-demand CLI tool invocation by the Lead Model**
   Because Claude Code, Antigravity, and Codex already have native Bash execution tools, the injected specification teaches the lead model the exact division of authority and exact `ccauth collab <subcommand>` invocations:
   - **Lead Decision Model**: writes core code and paper prose itself and adjudicates all helper outputs.
   - **Writing Reviewer (`ccauth collab review` / `explain`)**: sends full manuscripts or bilingual pairs in a single request to Gemini and returns Markdown critique without editing files directly.
   - **Idea Agent (`ccauth collab ideas [--search]`)**: proposes falsifiable research directions when metrics plateau.
   - **Executor & Supervisor (`ccauth collab exec` / `audit`)**: dispatches well-specified experiment sweeps or CSV/code audits to Codex (`sol`), verified afterward by the lead model via `git diff`.
   - **Defensive & Theory Reviewer (`ccauth collab defend`)**: uses an adversarial reasoning model (`astra`) to check proof assumptions, counterexamples, and data leakage; the lead model extracts genuine mathematical flaws while discarding overly timid disclaimers.
   - **3-Stage Figure Agent (`ccauth collab draw`)**: chains Gemini (`neon`) visual layout & SVG/PNG draft generation -> Codex (`sol`) editable `python-pptx` / SVG script reconstruction & LibreOffice PNG rendering -> Gemini (`neon`) multimodal dual-image comparison & coordinate refinement.
3. **Managed routing, failover, and quota reserve**
   `ccauth` resolves real probed stations or the official Antigravity Google login automatically, fails over on upstream errors, preserves a configurable dollar reserve floor (default \$30), and records every call in Unified Call Logs.

---

## CLI Quick Reference

```sh
# Unified station management, balances & daily check-in
ccauth station save sub2-plus --url https://sub2-plus.example.net --key sk-xxxx --mode none
ccauth station balance
ccauth agy checkin --install

# Find redeem codes and their station in a pasted message: preview first, then redeem
ccauth redeem --dry-run "code: xxxxxxxx, sign in at sub2-plus.example.net"
ccauth redeem --clipboard

# Turn probes and one-off collaboration calls off or on for one station
ccauth probe --off sub2-plus
ccauth probe --on sub2-plus

# LeetCode Hot 100 model availability probe (multi-station & 2/day anti-ban limit)
ccauth probe
ccauth probe agentrouter-main,sub2api-plus

# One-click sync of verified stations & models (prunes dead relays from Tab 1 / Tab 2)
ccauth agy sync-available
ccauth agy use agentrouter-main                      # injects relay models (e.g. gemini-4-neon1) tagged [station]
ccauth agy model agentrouter-main gemini-4-neon1     # lock main model (pass 'auto' to auto-map preferring native variants)
ccauth codex sync-available

# Model fingerprint of an official account (switches nothing)
ccauth codex fingerprint lab-pro --model gpt-6.3-astra --effort high --fast
ccauth agy fingerprint work --model gemini-4-neon --effort low

# Codex routing & Collaboration mode (including Antigravity Official Google Account)
ccauth codex on --main gpt-6.1-sol --relay agentrouter-main
ccauth collab on
ccauth collab lead gemini
ccauth collab provider official
ccauth collab review paper.tex -o review.md --venue ICML
ccauth collab defend theorem.tex -o defense.md
ccauth collab draw method.tex -d ./figures/arch --format pptx

# Scientific writing rules, custom banned words, terminology normalizer & research-builder sync
ccauth writing status
ccauth writing on                                    # or 'ccauth writing off' to disable
ccauth writing sync-rb                               # auto-extract from https://github.com/qzkinhit/research-builder
ccauth writing ban add "silver bullet,黑科技"
ccauth writing term add "拒绝约束" "否定约束 (Denial Constraint, DC)"
ccauth writing check main.tex appendix.tex

# Unified logs, config sharing & official multi-account switching
ccauth log -n 50
ccauth export ~/Desktop/ccauth-template.json --no-keys
ccauth import ~/Desktop/ccauth-config.json
ccauth biwrite        # stations BiWrite can import
ccauth biwrite open   # open BiWrite
ccauth save work && ccauth use work
```

## License

MIT
