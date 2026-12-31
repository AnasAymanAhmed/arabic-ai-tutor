# AGENTS.md

Repository memory for `arabic-ai-tutor` (Flutter Android app, Redmi Note 13
`arm64-v8a`).

## Build and test

```bash
flutter pub get
flutter analyze          # keep at the 28 pre-existing deprecation infos
flutter test             # 341 tests, must stay green
flutter build apk --release --target-platform android-arm64
```

## Do not touch

1. 19-key rotation logic and key storage in `AiService` / `ResearchService`.
2. Online model id `gemini-3.5-flash-lite`.
3. Prompts and behaviour of `general-mode`, `curriculum-mode`, `debate-mode`,
   and the local model `gemma-3n-E2B-it-int4.task`.
4. APK signing (`android/app/personal-release.jks`), `PopScope` navigation and
   the `MathSheet` RTL/LTR fixes.

## Research pipeline (Engine 1 → Engine 5)

`ResearchService.prepare()` runs three evidence stages for academic paths:

1. Tavily/OpenAlex/CrossRef/Semantic Scholar cards (`EvidenceCollector`).
2. `_harvestFullTexts()`:
   - `ResearchWorkspaceService` creates `zakerly_ws_<runId>/` in the temp dir
     with `raw_papers/`, `user_docs/`, `data_feeds/`, `evidence_dossier.json`.
     `discardWorkspace(runId)` (called from Engine 5) and the silent startup
     janitor in `main.dart` (`runStartupJanitor`, 2 h) delete it.
   - `ResearchQueryAngles.expand()` builds the four deterministic angles
     (theory, empirical, critical, recent ≥ 2024).
   - `FullTextHarvester` fetches the ten free sources in parallel (ar5iv,
     Europe PMC, CORE, DOAJ, OpenAlex, Semantic Scholar, CrossRef, World Bank,
     Open-Meteo, Wikipedia/Wikidata/OpenLibrary).
   - `EvidenceRanker` segments 200–350-word paragraphs, scores them with BM25 +
     quantitative/comparative boosts, drops off-domain text and keeps the top 35
     chunks in an `EvidenceDossier`.
   - `FullTextSynthesizer` Map-Reduces the dossier into a digest that is injected
     into every academic chapter prompt (`fullTextDossier` in `_writeChapter`).
3. `ResearchService.maxOutputTokens = 8192` is sent on every Google
   (`maxOutputTokens`) and OpenAI-compatible (`max_tokens`) call; a provider that
   rejects the ceiling is retried without the field (`_rejectsMaxTokens`).

## Engine 2 → Engine 3 contract (`ResearchIR`)

`ResearchIrCompiler` (`lib/services/research_ir_compiler.dart`) runs after the
episodic lessons and the knowledge graph, before any section is written:

- Pass 2A (`temperature 0.10`, `max_tokens 8192`) compiles `ResearchIR.json`:
  typed `symbols` (math type + explicit shape + unit/domain), `hypotheses`
  (`H0` + 2–3 quantitative `H1…`), `concept_dag` (topologically sorted) and
  3–4 locked `baselines` (the Engine 4 comparison list). The Dart validator is
  the source of truth: collisions are repaired, shapes are defaulted, DAG cycles
  are broken deterministically, and one repair retry is issued
  (`maxRepairAttempts`). An offline/garbled answer falls back to
  `ResearchIrCompiler.deterministic()`.
- Pass 2B (`temperature 0.30`) writes Sections 1–2 through
  `splitPassSuffix()`; the canonical notation table is rendered once in
  Section 1 (`stripDuplicateNotationTables` removes later copies).
- `ResearchIr.toPromptBlock()` (compact, `< 700` words) is injected into every
  academic-high chapter prompt; the full JSON is checkpointed under
  `AcademicEngine.foundations` (`contract['researchIr']`).

`MathFormalismValidator` (`lib/services/math_formalism_validator.dart`) governs
Sections 3–6 (`temperature 0.10`, `timeout 180s`) and audits them with
`TensorDimensionalityChecker`, `UnitHomogeneityGuard`, `LatexCanonicalizer`
(longest-command-first glyph normalisation) and `HypothesisTraceability`
(`[Supports H1]`). `MathToCodeSpec`/`MathToCodeSpecValidator` check the Pass 3C
artefact (log-posterior, `O(·)` ledger, log-sum-exp, Cholesky, gradient clipping,
`SEED = 42`). `acceptsCriticRevision()` stops a garbled Critic–Actor reply from
overwriting a valid proof.

## Engine 4 — Autonomous Scientific Lab (`ExperimentsEngine`)

`ExperimentsEngine.execute()` (`temperature 0.15`, `timeout 180s`) wraps the code
station:

- `buildProtocolScript()` emits the deterministic 10-pillar protocol
  (`SEED = 42`, `HORIZON_FRACTION = 0.3`, `np.clip` guards, shape assertions,
  `scipy.optimize.check_grad` → `[PASS] Gradient Check Error < 1e-5`,
  `scipy.stats.wilcoxon` against the strongest locked baseline, three ablation
  variants, hypothesis falsification rules → `[CONFIRMED]`/`[FALSIFIED]`, and
  one `__METRICS_JSON__` line).
- `ExperimentDataSource.fromDocuments()` binds real `open-meteo`/`worldbank`
  arrays from Engine 1 (`data_feeds/`), else `syntheticSeries`.
- `PythonPreFlightLinter` blocks on `seed`, `shape_assertions`,
  `stability_guards`, `stubs` (and `gradient_check` for the protocol); advisory
  codes (`metrics_json`, `significance`, `baselines`, `figures`) never block.
- `PythonRunnerService.runWithHealing()` runs the script in a 1×1 invisible
  `WebViewWidget` inserted into `PythonRunnerService.navigatorKey`'s overlay
  (`main.dart` mounts the key), 45 s per run, up to 3 traceback-fed repairs.
- Up to three 200 DPI figures are captured: `publicationFigureNames`
  (`fig_1_forecast_uncertainty.png`, `fig_2_baseline_ablation_bench.png`,
  `fig_3_calibration_residuals.png`); every other section keeps
  `figure_sec<N>.png`.
- Offline/timeout keeps the clean skeleton (`skeleton` is restored when the
  executed script was the deterministic protocol) and only appends a note.
- The executed code station is authoritative: the pre-export textual scan skips
  it when `run.executed` is true.

## Engine 5 — Chief Editor (`VerificationEditorService`) & PDF

`VerificationEditorService` (`lib/services/verification_editor_service.dart`)
runs inside `ResearchService.executePlan()` right after the quality gates:

- `finalizeChapters()` = `sanitizePromptArtifacts` (drops
  `--- End of Chapter/Section ---`, `(Note: …)`, `[Weak Attribution]`) →
  `deduplicate` (semantic paragraph dedup + notation tables after Section 1) →
  `syncChapters` (only renumbers documents that already carry numbers; strips
  `1. 1.` duplicates, remaps `Section X`/`Figure Y`).
- `auditClaims()` flags unsupported numeric claims (`weakAttribution`) and
  `[n]` outside the approved bibliography (`orphanCitation`); its lines go into
  Appendix C through `auditWarnings`, never into body prose.
- `checkSymbols()` whitelists English filler words, standard acronyms and the
  single-letter sets/matrices defined in `ResearchIR`.
- `lessonsFromAudit()` keeps ≤ 3 lessons per run; `rememberLessons()` merges
  them into `research_episodic_lessons` (`ResearchLessons.maxLessons = 15`).
- `PdfExporter` (`lib/services/pdf_exporter.dart`) decodes the Engine 4 base64
  PNGs into `<figure class="chart-figure">` blocks with sequential captions,
  wraps long DOIs/URLs in `<span class="ref-url">`, and embeds
  `assets/fonts/NotoSansMath-Regular.ttf` via `@font-face`.
- `discardWorkspace()` schedules `VerificationEditorService.scheduleWorkspacePurge`
  and drops the registry entry without blocking the UI.

PDF handling never truncates: `PdfAttachmentService.extractPages()` returns every
page (text or a rendered PNG for scanned pages) and `ChatAttachment.pageTexts`
carries them into the workspace as `[UserDoc-N, Page X]` chunks.
