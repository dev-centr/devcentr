# DevCentr app naming brainstorm

Private working catalog and decision notes for renaming the **desktop application** (org brand **DevCentr** unchanged).

**Google Doc (private):** [Codeine IDE — DevCentr App Naming Brainstorm](https://docs.google.com/document/d/1AtJvaDueV7XYr5qTGV8W_pci-vSsvFLYDCavTN2olgM/edit)

The doc title includes “Codeine IDE” for Google Drive search only; it is not a product recommendation. All candidates live in one **Candidate catalog** (no separate addenda).

Update the Google Doc when candidates or decisions change; keep this file as the repo index and local decision record.

---

## Decision (2026-12-01): **DevCentr Vibrato**

* **Selected app name:** **DevCentr Vibrato** (short: **Vibrato**)
* **Supersedes:** *Orchestrator* (too generic, longer, less intuitive, and heavily conflated with multi-agent LLM runners and Kubernetes)
* **Org brand:** **DevCentr** (unchanged)
* **Rationale:**
  * **Uncontested in dev tooling:** Existing matches are music/audio pitch-analysis apps and DAW plugins rather than IDEs or developer tools.
  * **Vibe-coding resonance without gimmicks:** Naturally nods to vibe-coding workflows while remaining a timeless, real musical term.
  * **Fits the product role:** Vibrato enriches and enhances an existing tone — mirroring how the desktop app sits above existing editors, repos, toolchains, and VMs to elevate them instead of replacing the text editor.
  * **Ecosystem naming system:** Opens up an uncrowded **musical/acoustics naming family** for DevCentr's companion tools and web services (e.g., *Cadence*, *Timbre*, *Overture*, *Coda*, *Ensemble*, *Tempo*).

---

## Backup Options (with Rationales & Tradeoffs)

### 1. **DevCentr Socrates** *(Classical Philosophy System)*
* **Rationale:** Mirrors how the app (including its AI workflows) employs the Socratic method — probing assumptions and clarifying structure so developers reach their own conclusions. Matches Ryan's personal approach to challenging assumptions and unlocks a cohesive **classical philosophy naming system** across DevCentr services (pairing naturally with `platonic-protocol`).
* **Tradeoffs:** Standalone `Socrates` collides with `socrates-tools/socrates` (an active open-source AI agent dev workflow CLI) and several Second Brain / MCP apps, so keep the `DevCentr` house prefix attached. Works best when Socratic workflows are clearly visible in the UX.

### 2. **DevCentr Deus** / **Deus X Machina** *(and **Deity**, **Divine** / **Devine**, **Divination** / **Devination**)*
* **Rationale:**
  * **Deus** (Latin for "god") carries classical weight as a dead-language root (global/enterprise teams treat Latin roots as neutral classicism rather than modern religious labels) and subtly references *Deus Ex Machina* — an unexpected power stepping in to rescue a seemingly hopeless situation.
  * **Deus X Machina** reframes *Deus Ex Machina* as a multiplication (`×`) of God and Machine — a striking fit for a human + AI + infrastructure control plane.
  * **Divination** (and uncontested **Devination**) evokes seeking knowledge of unknown/future states and encourages curiosity and imagination.
  * **Divine** / **Devine** sits in the same elevated family (`divineapp.ai` exists, though low-profile).
* **Tradeoffs:** Main holdback for `Deus` / `Deus X Machina` is US pop-culture overlap — search results and mental associations are dominated by the *Deus Ex* video game franchise and the *Ex Machina* film.

### 3. **DevCentr Ground Control** *(and **DevCentr Terra**)*
* **Rationale:** Directly captures the OS-level control-panel mental model (managing repos, external tools, toolchains, and VMs from one station) and resolves org-vs-app ambiguity in documentation. `Terra` condenses the earth/ground-control tie-in into a crisp single word.
* **Tradeoffs:** `Ground Control` is slightly long for casual speech or CLI naming, though crystal clear in docs and marketing.

### 4. **DevCentr** *(as **DevCentr App** / **DevCentr Desktop** / **DevCentr Dashboard**)*
* **Rationale:** Uses the distinctive `DevCentr` house brand for trademark protection (same pattern as *Docker Desktop*, *GitHub Desktop*, *JetBrains Toolbox*, *VS Code*) paired with a dead-simple, zero-explanation product noun.
* **Tradeoffs:** Requires careful editorial discipline in docs so org-level references to DevCentr stay distinct from the flagship desktop app.

### 5. **DevCentr Vision**
* **Rationale:** Signals visual DevEx ("Live Blueprint", architecture modeling, timeline Git viewer) directly to developers frustrated by text-only, non-visual IDEs.
* **Tradeoffs:** Generic word in tech (*Apple Vision*, computer vision); relies on the `DevCentr` prefix for distinctiveness.

### 6. **DevCentr Solis** *(solar family: **Sol**, **Solo**, **Solus**, **Soli**, **Solon**)*
* **Rationale:** Positions the flagship app as the sun at the center of DevCentr's solar system of web services and tools.
* **Tradeoffs:** `Sol` collides with Solana's ticker (`SOL`), `Solus` is a Linux distro, and `Solon` is a Java framework; **Solis** is the cleanest fallback in this family.

### 7. **DevCentr Conductor**
* **Rationale:** Strong orchestra metaphor (coordinating external tools like instruments) plus an electrical-conductor double-entendre and an iconic electrified-baton logo concept.
* **Tradeoffs:** Heavily collided in 2026 AI dev tooling (`microsoft/conductor`, `conductor.build`, `conductor-oss/conductor`, `gemini-cli-extensions/conductor`).

### 8. **DevCentr Phreak** / **Devphreak**
* **Rationale:** Truly arbitrary, legally strong, rare mark with personal lineage from `AMDphreak` and 90s *Hackers* culture; no competing software product.
* **Tradeoffs:** Younger developers unfamiliar with phone phreaking read it as "Freak," which creates unnecessary friction for team/workplace adoption.

### 9. **DevCentr Delta**
* **Rationale:** Short, crisp, memorable.
* **Tradeoffs:** Mental collision with `dandavison/delta` (widely used Git diff viewer), which overlaps with DevCentr's built-in Git viewer.

---

## Ruled-Out Candidates (Quick Collision Log)

* **Orchid / Orch / Orchis / Orchal:** `orchids.app` (AI app-builder IDE), Laravel Orchid (dashboard framework), `orchid.ai`, Orchid VPN/Security; multiple GitHub AI orchestrators named `orch`; `orchis.ai` + Orchis GTK theme + Greek medical meaning; `Orchal Ltd` + sounds identical to *Oracle*.
* **Devmaster / Devsuite / Dashman / Dashmaster:** Taken (`devmaster.ai`, `Devsuite`, `moocowmoo/dashman` crypto CLI, *Hollow Knight* Dashmaster charm & admin templates).
* **DevCentr Dive:** Collides with `wagoodman/dive` (well-known Docker image explorer).
* **Hack / Hacked / HackCenter:** `HackCentre` cybersecurity platform, Meta's Hack language, and `"devcentr hacked"` SEO hazard.
* **DevCentr Star Command / DevCommand:** Collides with real military unit (*Star Command*) and Toy Story IP.
* **DevCentr Tutti:** Musical tie-in ("all voices together"), but reads goofy to most English speakers.

