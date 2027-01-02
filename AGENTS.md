# AGENTS.md

Repository memory for `arabic-ai-tutor` (Flutter Android app, Redmi Note 13
`arm64-v8a`).

## Build and test

```bash
flutter pub get
flutter analyze          # keep at the 27 pre-existing deprecation infos
flutter test             # all tests must stay green
flutter build apk --release --target-platform android-arm64
```

`android/gradle.properties` pins `android.ndk.version=28.2.13676358` (read by
`android/app/build.gradle.kts`), and `android/build.gradle.kts` installs that NDK
plus `cmake;3.22.1` itself before the AGP configures `:app` — three attempts, the
half-unzipped package deleted between them, a warning instead of a hard failure
when `sdkmanager` is unavailable. The AGP installs `ndkVersion` on its own while
configuring `:app`, so while the version floated with `flutter.ndkVersion` on the
unpinned `stable` CI channel, one truncated ~700 MB download failed
`assembleRelease` with `Error reading Zip content from a SeekableByteChannel`
before any Dart was compiled — that failure is infrastructure, not a code defect.
Bump `android.ndk.version` and both the bootstrap and the app follow;
`android/app/build.gradle.kts` warns at configuration when the pin drifts from the
Flutter SDK's own `flutter.ndkVersion`, which is what a newer runner image does.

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

## Provider timeouts, stall watchdog & recovery

- `defaultChapterTimeout` / `generationTimeout` = **240 s** (`ResearchService`);
  `MathFormalismValidator.timeout` and `MathematicsEngine.timeout` match it.
- `stallWatchdog` = **90 s**: one attempt that produces no response in 90 s
  throws `_StallTimeout`, which is *never* retried on the same key — the run
  fails over to the next key of the **same provider/tier** first and only then
  to a cross-tier backup (Google). The 19-key rotation order is untouched; the
  watchdog is injectable as `ResearchService(stallTimeout: …)` for tests.
- A stalled key is not marked exhausted (`_isKeyExhaustion` only matches
  401/402/403/429), so the next run still uses the full pool.
- Failed (`!`) chapters get one automatic pre-Engine-5 recovery pass
  (`recoveredOnce`), then Engine 5 runs. Anything still missing is offered to
  the user through the **إكمال الفصول الناقصة** button
  (`ResearchProgressTracker.onRetryRemaining` → `resume-missing` →
  `ChatController.resumeMissingChapters`), which reloads the saved checkpoint,
  writes only the missing chapters, and re-runs Engine 5 + the PDF export.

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
Sections 3–6 (`temperature 0.10`, `timeout 240s`) and audits them with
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
- The captured base64 PNGs are handed to `PdfExporter.registerEngineFigures()`
  (cleared per run in `_beginRun`). `PdfExporter.protectImageMarkers()` shields
  `![Caption](fig_N.png)` and `data:image/png;base64,…` markers from
  `ResearchService._sanitizeReferences` (`restoreImageMarkers` puts them back),
  so the report keeps resolvable markers instead of bare `!Caption` lines and
  the PDF embeds Figure 1–3 in canonical order.
- Offline/timeout keeps the clean skeleton (`skeleton` is restored when the
  executed script was the deterministic protocol) and only appends a note.
- The executed code station is authoritative: the pre-export textual scan skips
  it when `run.executed` is true.

## Publication cleanup (no internal audit in the document)

`VerificationEditorService.sanitizeForPublication()` is the single gate between
the pipeline and the reader. It runs in `finalizeChapters()`, on the assembled
report at the end of `ResearchService.executePlan()`, and again through
`PdfExporter.sanitizeForPublication()` inside
`ResearchExportService.buildDocumentHtml()` (PDF **and** Word):

- `stripInternalAuditAppendix()` drops any `Appendix C` / `الملحق ج`
  verification, integrity, rigor or reproducibility-checklist section, heading
  and body. Appendices A (search protocol) and B (source ledger) are the only
  generated appendices — `AcademicHighAppendix.build()` no longer emits C, and
  the Section 12 table never points at it.
- `sanitizeSelfReference()` deletes AI/pipeline meta-commentary and apologetic
  source disclaimers sentence by sentence (English + Arabic, phrase list in
  `VerificationEditorService.selfReferencePhrases`): "as an AI", "language
  model", "automated pipeline", "pipeline run", "audit log", "rigor signals",
  "verification engine", "insufficient sources", "limited available sources",
  "could not retrieve the full text", "no live data available", "synthetic
  fallback", "لا توجد مصادر كافية", "المصادر المتاحة محدودة", "النص الكامل غير
  متوفر", … Fenced code, image markers and headings of legitimate sections are
  never rewritten; a heading that is pure pipeline bookkeeping is dropped with
  its body.
- `ensureScientificLimitations()` keeps the Limitations section scientific: a
  section left empty by the sanitizer (or under 12 words) gets a formal
  deterministic statement about computational cost, structural stability and
  sample-horizon conditioning instead of an apology about sources.

## Engine 5 — Chief Editor (`VerificationEditorService`) & PDF

`VerificationEditorService` (`lib/services/verification_editor_service.dart`)
runs inside `ResearchService.executePlan()` right after the quality gates:

- `finalizeChapters()` = `sanitizePromptArtifacts` (drops
  `--- End of Chapter/Section ---`, `(Note: …)`, `[Weak Attribution]`) →
  `sanitizeForPublication` (see below) →
  `deduplicate` (semantic paragraph dedup + notation tables after Section 1) →
  `syncChapters` (only renumbers documents that already carry numbers; strips
  `1. 1.` duplicates, remaps `Section X`/`Figure Y`).
- `auditClaims()` flags unsupported numeric claims (`weakAttribution`) and
  `[n]` outside the approved bibliography (`orphanCitation`); the flags are run
  diagnostics only and never enter the report body.
- `checkSymbols()` whitelists English filler words, the statistical acronyms
  (`BMA`, `BSTS`, `SARIMA`, `CRPS`, `ELPD`, `PSIS`, `PINN`, `WAIC`, …) and the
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

## Android / HyperOS floating windows

- `AndroidManifest.xml` keeps `android:hardwareAccelerated="true"` on both
  `<application>` and `.MainActivity`, `android:resizeableActivity="true"` and
  `android:supportsPictureInPicture="true"` on both (a non-resizable activity is
  torn down and rebuilt — black surface — in a HyperOS Freeform window),
  `MANAGE_EXTERNAL_STORAGE`, and the full `configChanges` list
  (`orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|
  layoutDirection|fontScale|screenLayout|density|uiMode`).
- `MainActivity.kt` overrides `getRenderMode() = RenderMode.texture` and
  `getTransparencyMode() = TransparencyMode.opaque`: a `SurfaceView` loses its
  buffer when HyperOS recreates the surface during a floating-window resize.
  `applyOpaqueWindowBackground()` paints `R.color.window_background`
  (`res/values/colors.xml`, opaque white) on the window and the decor view in
  `onCreate` and again in `onMultiWindowModeChanged`, and `onPause()` is skipped
  while `isInMultiWindowMode` so the frame is never frozen behind a black
  window.
- `PythonRunnerService.runWithHealing()` mounts the Pyodide `WebViewWidget`
  inside a 1×1 `Opacity(0.0)` `OverlayEntry` for the lifetime of one execution
  only and removes it in `finally`, so the Flutter texture is never blanked.

## Research screen UI

- The five-engine card lives only in `ResearchProgressTracker`; the old
  `ResearchPipelineStageBar` strip was deleted, so never re-add a second engine
  strip above the tracker.
- The research composer hint is `اكتب موضوع البحث أو أرفق مراجعك...` with a start
  (right) inset (`EdgeInsetsDirectional.only(start: 16, end: 12)`) so the RTL
  glyphs are not clipped at 300 dp.

## Detached background research (foreground service + wake lock)

- `ResearchBackgroundService` (`lib/services/research_background_service.dart`)
  is the app-level owner of the single active run. `ChatController` starts it in
  `sendMessage`, `executeResearchPlan` and `resumeMissingChapters` and always
  ends it in a `finally`; `_setResearchStage` pushes every stage into the
  persistent notification. `cancelResearch` / `stopResearch` end it immediately.
- `ChatController` is created once in `_ArabicTutorAppState` (`main.dart`) and
  passed to `ChatScreen(controller: …)`; the screen only disposes a controller it
  created itself (`_ownsController`), so leaving the chat or backgrounding the
  app never cancels a run.
- Android side: `ResearchForegroundService.kt` (partial `WakeLock`, low-importance
  channel `zakerly_research_progress`, notification id 4210, released in
  `onDestroy`) driven through the `zakerly/research_foreground` MethodChannel in
  `MainActivity` (`startResearchForeground`, `updateResearchForeground`,
  `stopResearchForeground`). Manifest needs `FOREGROUND_SERVICE`,
  `FOREGROUND_SERVICE_DATA_SYNC`, `WAKE_LOCK`, `POST_NOTIFICATIONS` and
  `android:foregroundServiceType="dataSync"`.

## Provider pool additions (SambaNova, Mistral)

- `ResearchProvider` now has five members. The original 19-key pool
  (`researchGoogleKeys` / `researchGroqKeys` / `researchOpenRouterKeys`) keeps its
  contents, order and rotation; the new pools are separate settings fields
  (`researchSambaNovaKeys`, `researchMistralKeys`) capped at
  `AppStorage.maxResearchKeysPerProvider = 5` by
  `AppStorage.normalizeResearchKeys`.
- Endpoints/models/labels live in `ResearchTaskRouter`:
  `https://api.sambanova.ai/v1/chat/completions` (`DeepSeek-R1`,
  `Meta-Llama-3.3-70B-Instruct`) and
  `https://api.mistral.ai/v1/chat/completions` (`mistral-large-latest`,
  `codestral-latest`). SambaNova never receives `response_format`.
- `ResearchKeys.keysFor()` is the single key lookup; `providerForKey()` also
  recognises UUID-shaped (SambaNova) and 32-char alphanumeric (Mistral) keys.

## PDF templates, Section 12 and execution tags

- `ResearchPdfStyle` (`lib/models/research_pdf_style.dart`) selects the export
  template; `ResearchPdfTemplate` holds both stylesheets. `standard` keeps the
  classic monochrome sheet, `luxury` adds the navy `#1E3A8A` institutional sheet,
  shaded theorem/hypothesis callouts (`_luxuryCallouts`), zebra tables and KaTeX
  (`luxuryHeadAssets` + `luxuryMathBootstrap`). Both wrap identical body markup,
  so Engine 4 figures and references are identical in both PDFs.
- Section 12 (`Research Integrity & Verification Summary`) is a run diagnostic:
  `ResearchService` no longer appends `audit.summaryMarkdown`, and
  `VerificationEditorService.stripVerificationSummary()` removes any copy that
  reaches `sanitizeForPublication()`. The paper ends at Section 11, then
  Appendices A/B, then References.
- `VerificationEditorService.selfReferencePhrases` also drops execution-status
  tags: `(Theoretical Protocol — Not Executed)`, `no executed outcomes are
  reported`, `all numeric values are tagged [Synthetic]`, `[Synthetic]`.

## HyperOS renderer

- `AndroidManifest.xml` sets
  `io.flutter.embedding.android.EnableImpeller=false`: Impeller/Vulkan blanks the
  surface in HyperOS floating windows, so Skia keeps the `RenderMode.texture`
  path working. `hardwareAccelerated` and `resizeableActivity` stay `true`.

## PDF export: table repair, chapter splitting & template choice

- `ResearchExportService.normalizeTables()` runs **before**
  `sanitizeTextForPdf()` in `buildDocumentHtml()` (and again inside
  `_markdownToHtml()`): a pipe that belongs to inline math (`$|\delta| < 0.1$`)
  is escaped inside its cell (so it never splits the row), a delimiter row with
  a short column count is rebuilt, rows separated by a blank line are merged,
  and a fenced block whose body is only a table is un-fenced. Without the first
  pass the `$` stripping destroyed the math signal and the table degraded to
  `<p>| …</p>`.
- `splitChapters()` treats an unnumbered heading as a **body line** once the
  document numbers its chapters (`# Requirements: pymc>=5.10` was a phantom
  chapter 11 with a blank page). The document title, appendices, references,
  TOC and the abstract/executive-summary/preamble headings still split.
- Sub-headings of an unnumbered-prefix chapter are renumbered `N.1`, `N.2` by
  `_numberSubheadings()`; `_stripLeadingSectionNumber()` strips every leading
  number (and bullets) so `1. 1. Problem` becomes `1. Problem` in the TOC.
- `FoundationsEngine.ensureCanonicalNotationTable()` inserts the locked
  `ResearchIR.notationTable()` below Section 1's introductory sentence when the
  writer omitted it; `stripDuplicateNotationTables()` keeps the surviving copy
  exactly once.
- `ResearchText.stripRawLatexEnvironments()` drops `\begin{aligned}` blocks,
  alignment `&` (only inside a math block), spacing macros and stray `$` from
  prose and table rows — never from fenced code. The message-bubble abstract is
  also run through it plus `stripExecutionDisclaimers()`.
- `MessageBubble`'s document card is a 2×2 export grid: `PDF قياسي`
  (`export-pdf-standard`), `PDF فاخر` (`export-pdf-luxury`), `تحميل Word (.doc)`
  (`export-word`) and `عرض المصادر`. There is no `تحميل / فتح ملف PDF` sheet
  trigger and no `فتح الملف المحفوظ` shortcut any more — each PDF button builds
  its own template and immediately opens `Share.shareXFiles`. `main.dart` shows
  `جاري تجهيز ملف PDF...` before the build and a confirmation after it;
  `ChatController.handleResearchExportAction` maps the two direct actions to
  `export-pdf` with the frozen style and `shareAfterExport: true`
  (`ChatController.shareFileHandler` is the test seam for the share sheet).

## Export threading (no ANR on PDF/Word export)

`ResearchExportService.assembleExportDocument()` is the pure synchronous
assembly funnel (document HTML → figures → `healUntilClean()` →
`enforceFigures()` → `verifyBeforeWrite()`). It never runs on the UI isolate:
`prepareDocumentHtml()` (standard **and** luxury PDF) and `exportWord()` hand a
plain-data payload (title, markdown, style, font bytes, figure map) to
`Isolate.run()` through `_assembleInBackground()`, and only the resulting HTML
plus `ResearchErrorRegistry.lastReport` come back. A failed assembly returns its
message as data and is re-thrown as `ResearchExportException`; a refused spawn or
web falls back to the inline call. `lib/main.dart` shows the modal
`جاري تجهيز ملف PDF للمشاركة...` sheet (`_exportProgressVisible`) and dismisses it
on success and on failure — a ~200 KB, 60-page report costs ~1.2 s of pure Dart
assembly on a desktop CPU, several seconds on the Redmi Note 13.

## Research error registry (`docs/RESEARCH_ERRORS_AND_PREVENTION.md`)

`docs/RESEARCH_ERRORS_AND_PREVENTION.md` is the specification of every defect
that reached a published report (Part 1, `E1`…`E9` — `Report_11`, `Report_13`,
`Report_14`) and of the prevention rules for the upcoming Spatio-Temporal
Tensor / Lévy-jump reports (Part 2, `P1`…`P8`).
`lib/services/research_error_registry.dart` is its executable form: the rule id
list must stay identical to the document (the test suite parses the headings and
fails on drift).

- `ResearchErrorRegistry.enforceDocument()` runs inside
  `ResearchExportService.buildDocumentHtml()` (the shared PDF + Word funnel) and
  repairs E1 (code heading → paragraph), E2 (`N. N.` collapse, `h3` re-based on
  its chapter), E7/E5/P1 (text-node canonicalisation, never inside `<pre>`/
  `<code>`/`<style>`), P4 (orphan in-text citations removed, duplicate
  bibliography entries collapsed) and P3 (repeated / leading / trailing
  `chapter-break` and heading-only chapters dropped); it injects the
  `table-layout: fixed`, `word-wrap: break-word`, `overflow-wrap: anywhere` and
  `.chart-figure { page-break-inside: avoid }` guard (P1/P2/P5).
- `ResearchErrorRegistry.enforceFigures()` runs in `buildPdfBytes()` after
  `embedFigures()` and in `buildWordHtml()`: it wraps a bare data-URI image in a
  captioned `<figure class="chart-figure">` and folds nested figures (E6/P5).
- `audit()` is called twice with the same rule ids; `figuresEmbedded: false`
  (document stage) tolerates a bare payload because `embedFigures` has not run
  yet. `ResearchErrorRegistry.lastReport` keeps the diagnostics of the last
  document — a violation is a developer signal, never reader-facing text.
- `ResearchExportService.prepareDocumentHtml()` is the single pre-render funnel
  for both PDF templates (`buildPdfBytes`) and for Word (`buildWordHtml`):
  sanitiser → `embedFigures` → `ResearchErrorRegistry.healUntilClean()` →
  `verifyBeforeWrite()`. `healUntilClean()` repairs and re-audits until the
  document is clean (max three passes) and records `healPasses`; nothing is
  written to disk before that gate.
- Chapter geometry is enforced twice: `ResearchExportService._lockChapterStructure()`
  folds anything past Chapter 11 (`ResearchErrorRegistry.lockedChapterCount`)
  into the last real chapter (E8), `stripDuplicateNotationTables()` keeps one
  copy of the notation contract table (E4), `_pinFiguresToResultsChapter()`
  moves stray `![…](fig_N.png)`/data-URI markers into Chapter 7 (P7), and the
  registry drops orphan notation paragraphs (E9), fills empty math slots (P6)
  and removes the forced break in front of a near-empty chapter
  (`minimumChapterCharacters = 150`, P8).
- Adding a rule: id + title in the document, same id in `rules`, a check in
  `audit()`, a repair when deterministic, and a case in
  `test/research_errors_registry_test.dart` plus, when it is end-to-end, a case
  in `test/proactive_pdf_guard_test.dart`.
- Formatting repairs that are not numbered rules: `_markWideTables()` tags a
  six-column table `wide-table` (smaller font, `word-break: normal`) and
  `_dropEmptyContainers()` removes the `short-table`/`blockquote` shell a moved
  table leaves behind (never a `chapter-break`/`page-break` div — those are empty
  by design). `ol.toc { list-style: none }` in both stylesheets plus
  `_tocLabel()` is what keeps the Table of Contents from printing `1. 1.`; the
  `O!(…)` repair must use `replaceAllMapped` because `replaceAll` does not expand
  `$1`.

## Reference quality, file names and glyph fidelity (rules P9–P12)

- `ResearchText` owns the reference identity helpers so the export service and the
  registry share one implementation: `referenceDoi()` (`https://doi.org/
  10.1000/ABC` → `10.1000/abc`), `referenceTitle()` (drops authors, year, URLs and
  punctuation) and `titleSimilarity()` (Jaccard over word sets).
- `ResearchExportService._parseReferenceEntries()` curates the markdown
  bibliography: low-quality entries are dropped when the report is English, an
  entry whose DOI matches (`referenceDoi(joined) ?? referenceDoi(url)`) or whose
  title is more than `referenceTitleSimilarityThreshold` (0.90) similar to an
  earlier one is merged, the survivors are renumbered `1..k` and the citation
  `remap` is applied by `_remapCitations()` (fenced code and `[1](url)` links are
  never rewritten). `ResearchErrorRegistry._collapseDuplicateReferences()` does
  the same merge on the rendered HTML (P10).
- Export names are topic based (P9): `ResearchExportService.exportFileName()` →
  `<Topic>_Standard.pdf` / `<Topic>_Luxury.pdf` / `<Topic>.doc`, built from
  `topicSlug()` (≤ `maxFileNameSlug` = 65 characters, `ResearchText.
  foldLatinAccents`, Arabic letters kept, one `_` per separator run) and only
  `Research_Report_<yyyyMMdd_HHmmss>` when the title has no usable word.
  `exportPdf()` and `exportWord()` both go through it.
- Diacritics (P11): `ResearchText.composeLatinDiacritics()` recombines `base +
  U+0300/U+0301/U+0308/U+030C/U+0327/U+0328`… into the precomposed letter,
  because the export fonts carry no combining marks (`Lévy` used to print as
  `L vy`). The math accents U+0302 (`\hat`), U+0303 (`\tilde`), U+0304 (`\bar`)
  and U+20D7 (`\vec`) are deliberately **not** composed — `Ô` is not `Ô`.
  `_repairDiacritics()` runs outside fenced code and also drops `U+FFFD`;
  `_auditDiacritics()` reports a survivor as P11.
- Font precedence (P12): both `ResearchPdfTemplate` body stacks start with a text
  family (`Cairo, 'Noto Sans', 'DejaVu Sans', …`); `'NotoSansMath'` is declared
  only on `.math`, `.math-callout` and `.frac`. When the math font led the body
  stack, accented Latin had no glyph and Greek fell back to a symbol font
  (`\theta` → `0`). `_auditTextFontPrecedence()` /
  `_repairTextFontPrecedence()` enforce it; `AcademicHighAppendix._cell()` folds
  accents and truncates on runes so a slug never splits a surrogate pair.

## Single source of truth (task 1)

Four files own values that used to be re-typed across the pipeline. A literal
reintroduced anywhere else under `lib/` fails
`test/single_source_of_truth_test.dart`, which reads every file on disk:

- `lib/constants/engine_figures.dart` — `EngineFigures` holds the three Engine 4
  publication figure names (`forecastUncertainty`, `baselineAblation`,
  `calibrationResiduals`) and the ordered `publication` list. The old top-level
  names `publicationFigureNames` (python runner) and `engineFourFigureNames`
  (PDF exporter) survive as forwarding aliases; the raw literals in
  `ExperimentsEngine.captionFor()` are gone.
- `lib/models/research_export_action.dart` — `ResearchExportAction` holds one
  static const per research-card action id (`editPlan` … `shareFile`), used by
  `main.dart`, `ChatController` and `MessageBubble`.
- `lib/constants/research_limits.dart` — `ResearchLimits` owns every shared
  wall-clock limit, `maxOutputTokens` (8192) and `seed` (42). The former
  declarations forward to it: `ResearchService.defaultChapterTimeout` /
  `generationTimeout` / `stallWatchdog` / `selfHealing*` / `maxOutputTokens`,
  `MathFormalismValidator.timeout` / `maxTokens`, `MathematicsEngine.timeout`,
  `ResearchIrCompiler.maxTokens`, `OfflineAiService._opTimeout`,
  `PythonRunnerService.timeout`, the Tavily 45 s request, and
  `ExperimentsEngine.timeout` / `executionTimeout`. `offlineOpTimeout` is a
  separate member on purpose: same 45 s wall, a different operation.
- `lib/utils/html_text.dart` — `decodeHtmlEntities`, `escapeHtmlText`,
  `countWords`, `htmlCellText`, `truncateText`; `lib/utils/math_symbols.dart` —
  `stripSymbolDecorations`. Copies that genuinely differ were **not** merged and
  carry a `// Kept local:` line naming the difference (PDF exporter and registry
  entity decoders, registry escape, audit cell, the verification-engine and
  mathematics-engine `_baseSymbol`, both `_normalize`/`_clean`/`_xmlText` pairs).

## Quality rules Q1–Q34, embedded fonts and the math readiness gate (task 2)

`lib/services/research_quality_rules.dart` is the executable form of the Q rules
and `docs/RESEARCH_ERRORS_AND_PREVENTION.md` Part 3 is their specification
(`### Qn - Title` headings, same ids, same order; the test suite parses them).
Every rule is either a deterministic repair or a BLOCK — a warn-only rule is
forbidden.

- `ResearchQualityRules.repair(html)` then `audit(html, fail)` run inside
  `ResearchErrorRegistry.healUntilClean()` (before any bytes are written) and
  again in `buildWordHtml()`. Both skip `<pre>`, `<code>`, `<style>` and
  `<script>` so no text rule can match code, CSS or the capture script.
- Math: `ResearchQualityRules.renderInlineMath(markdown)` converts `$…$`,
  `\(…\)` and `\[…\]` into `.math` spans *before* the E5 sanitiser strips stray
  `$` (Q1/Q2); `_augmentMathDelimiters` adds the delimiters the runtime script
  needs (Q15); `_wrapNonLatinInMath` switches an Arabic/CJK run inside a math
  span back to the text family (Q13/R3).
- Characters: `lib/services/research_character_audit.dart` parses the cmap
  (formats 4 and 12) of the bundled TTFs and reports every code point without a
  glyph; `ResearchQualityRules._normaliseCharacters` applies the safe
  replacements (U+2212, curly quotes, dashes, NBSP, ZWSP, soft hyphen) and Q10
  characters are dropped, never forwarded.
- Fonts: `ResearchPdfTemplate.registerEmbeddedTextFonts()` /
  `registerEmbeddedMathFont()` / `registerKatex()` are registries filled from
  `assets/fonts/` and `assets/katex/` at export time (no Flutter asset lookup
  inside the renderer). The embedded text family
  (`ResearchQualityRules.embeddedTextFamily`) leads every body, table and
  heading stack; `'NotoSansMath'` is declared only on `.math`, `.frac`,
  `.katex`. A missing text font is a **BLOCK** (Q12), never a bare family.
- KaTeX is bundled (`assets/katex/`), inlined into the export HTML and never
  fetched from a CDN (Q14: any `http`/`https` resource is a BLOCK). The capture
  gate is the synchronous `data-math-ready` attribute set by
  `ResearchPdfTemplate.luxuryMathBootstrap()`, awaited before any screenshot
  (Q15); `_wrapHtmlDocument` only emits it when the body carries a math span.
- The 20 woff2 faces `katex.min.css` references through `url(fonts/…)` ship
  under `assets/katex/fonts/` (~300 KB, `ResearchPdfTemplate.katexFontFiles`).
  `ResearchPdfTemplate.katexCssWithEmbeddedFonts()` rewrites each `@font-face`
  `src` to `url(data:font/woff2;base64,…)` because the renderer is an HTML
  engine and cannot read the Flutter bundle; a face whose bytes are missing is
  dropped rather than shipped as a dangling `url()`. Without this the CSS fell
  back to a device serif for `KaTeX_Main`, so the luxury math printed with
  substitute glyphs and wrong metrics. `.katex` therefore keeps `KaTeX_Main`
  first (`'NotoSansMath'` only behind it as coverage fallback); `.math`,
  `.frac` and `.math-callout` stay on the embedded math family.
- Q35 (`Font resource does not resolve`) audits every `@font-face` `src` and
  every `url(…)` outside `<script>`/`<pre>`/`<code>`: anything that is not
  `data:` (or a `#` fragment) is a **BLOCK**, and `ResearchQualityRules.repair`
  inlines it from the registered bundle first. The `src:` declaration is
  delimited at parenthesis depth zero, because a base64 payload carries its own
  `;` and the fallback chain carries commas.
- Tests: `test/research_errors_registry_test.dart` (one case per rule),
  `test/character_coverage_audit_test.dart` (bundled fonts),
  `test/export_font_embedding_test.dart` (base64 `@font-face` in both sheets,
  no network resource, embedded family first, every KaTeX face inlined and the
  `.katex` rule keeping `KaTeX_Main`) and the end-to-end Q1/Q6/Q21/Q31 case in
  `test/proactive_pdf_guard_test.dart`.

## Live-run signal, interrupted runs and the per-chapter retry (task 3)

- `researchIsRunning` (bool on the message map) is the **only** live-run signal
  the UI trusts; `researchStatus` is a display label and may be stale after a
  restart. A message without the flag counts as stopped. It is set `true` in
  every start path (`sendMessage`'s research message, `executeResearchPlan`,
  `resumeMissingChapters`, `retrySingleChapter`, `extendResearchEvidence`) and
  `false` in every terminal path — success, partial, failure and the recovery
  path all run through `_endBackgroundResearch(message)`, which clears the flag
  in its `finally`; `cancelResearch` and `stopResearch` clear it explicitly.
- `ChatController.normaliseInterruptedRuns()` runs at the end of `initialize()`
  and again from `setActiveChat()`, i.e. once the sessions and the active chat
  are loaded and before the first research card renders. For every research
  message still flagged running that no live run owns (`_isLiveResearch`: the
  controller is generating, or `ResearchBackgroundService.activeRun` matches the
  `researchRunId`) it sets the flag false, clears `researchStatus`, turns
  `researchPhase: writing` into `interrupted`, stamps `researchFinishedAt` when
  missing and rewrites `researchRecovery.missingChapters` from the chapter
  states (`_unfinishedChapterNumbers`: neither `done` nor `review`). It is
  idempotent and persists each touched session once through the best-effort
  `_persistChat()`.
- `message_bubble._researchRunning` reads the flag only; `_recoveryMissingChapters()`
  no longer bails on a status string and returns `researchRecovery.missingChapters`
  when non-empty, else the chapters whose status is neither done nor review
  (statuses: done, queued, missing, failed).
- Per-chapter retry: `ResearchProgressTracker` renders a refresh icon
  (`ValueKey('retry-chapter-<n>')`) on every chapter row that is not `done` and
  only while the run is not live; it emits `retry-chapter:<n>` via
  `onRetryChapter` → `onResearchAction` (`ResearchExportAction.retryChapter`).
  `main.dart` parses it (`retryChapterNumber`), confirms with
  «إعادة كتابة الفصل N؟» and calls
  `ChatController.retrySingleChapter(message, n)`, which reuses
  `ResearchService.resumeMissingChapters(onlyChapterIndices: {n - 1},
  completedChapters: recovery.completedChapters)`, keeps every other chapter
  untouched, then re-runs the editor and the PDF export. There is still exactly
  one engine card and one engine strip.

## On-device model: budget, memory, fuse and cold start (task 4)

- STEP 0: `flutter_edge_ai`'s `InferenceChat.maxTokens` is the **total session
  budget**, not the reply budget (`currentTokens` counts prompt + history +
  reply, `maxTokens - tokenBuffer` is the trim threshold and the engine refuses
  the turn when the prompt alone would not fit). `OfflineAiService` therefore
  asks for `sessionTokensFor(prompt, userText)` =
  `promptTokens + 2048 + 256`, rounded up to a 1024-token bucket and clamped to
  `_maxSessionTokens = 8192` — the bucket keeps a slightly longer prompt from
  reloading the model. The old 768/1536/2048 ladder chosen from
  `userText.length` is gone: one generous budget serves every turn.
- Repetition fuse: `OfflineAiService.trimDegeneration(text)` is a pure helper
  (same line / sentence of 40+ chars three times, the same 3..40-char token ten
  times in a row, two 40+-char lines alternating A,B,A,B,A,B). The streaming
  loop calls it only after 20+ new characters arrived, looks at the last 1200
  characters, yields the text up to the first occurrence of the repeated unit
  and stops — it never throws and never appends an error.
- Two-turn offline memory: `ChatHistory.forModel` (offline branch) and
  `AiService._offlineLastTurnContext` carry the previous **two** exchanges —
  400 characters per question, 600 per answer, 1600 for the whole block, each
  trimmed from the middle with `…` (`ChatHistory.trimMiddle`). An errored
  answer ends the chain. The block stays in the system prompt because the
  session is closed after every turn.
- Long pastes: `AiService.boundOfflinePrompt` keeps up to 3000 characters
  unchanged; above that it keeps the first 2500 and the last 500 with `…`
  between them. The online limits are untouched.
- Cold start: `OfflineAiService._coldStartTimeout = 120 s` covers `installModel`
  and `getActiveModel` only while the model is not installed
  (`_installedModelId == null || _installedModelPath != modelPath`); a warm load,
  `openSession` and `addQueryChunk` keep the 45 s `_opTimeout`. The timeout
  message reports the duration that actually elapsed (`_timedOutAfter`), and
  nothing silently retries the whole generation.
- The offline prompt now obeys the settings: `AiService.buildOfflineSystemPrompt`
  (pure, testable) appends `answerStyle.languageRule(general: true)`,
  `answerStyle.explanationRule` and the custom instruction, and keeps every
  original offline rule (multiple choice, sentence completion, the image rule).
  No new setting, no change to the global `ExplanationStyle` default.

## In-app black box (task 5)

- `lib/utils/app_log.dart` is the only log: one JSON object per line with the
  fields `t`, `lvl`, `stage`, `provider`, `msg`, `err`, `stack`, written to
  `<documents>/logs/zakerly.log`. At 256 KB it rotates to `zakerly.old.log`
  (two files at most), keeps a 200-entry ring buffer for the screen, buffers the
  writes and flushes them with `unawaited(AppLog.flush())` plus a flush on
  `AppLifecycleState.paused`/`detached` (`AppLog.attachLifecycle()`).
  An unusable documents directory degrades to memory only; nothing in `AppLog`
  throws. `AppLog.debugSetSink` / `debugSetDirectoryProvider` / `debugReset` are
  the test seams.
- Redaction happens before anything leaves the process: `AppLog.redact` masks
  every shape `ApiKeyParser` understands (`AIza…`, `AQ.…`, `gsk_…`, `sk-…`,
  `sk-or-…`, `tvly-…`, a UUID and a bare 32-character token) plus the query
  parameters `key`, `api_key`, `apikey`, `access_token`, `token` and any
  `Authorization`/`Bearer` value. It is applied to `msg`, `err`, `stack` and
  `provider`, so `exportText()` can never carry a key.
- Wired chokepoints only (never inside a streaming or per-token loop):
  `runZonedGuarded` in `main.dart` (the binding is created inside the zone) with
  both global handlers, the files that used to `debugPrint` a caught error
  (`main`, `chat_controller`, `app_storage`, `math_sheet`,
  `research_background_service`, `offline_ai_service`), the three
  `ChatController.handleResearchExportAction` failure paths (action + report
  title), provider key rejection (401/402/403/429), the 90 s stall watchdog and
  every cross-tier fallback in `ResearchService` — provider name only, never the
  key.
- `lib/screens/logs_page.dart` (`سجل الأخطاء`, reachable from the settings tile)
  lists the entries newest first with time, level chip, stage and message, and
  offers `نسخ الكل`, a txt share sheet and `مسح السجل` behind a confirmation. The
  empty state is `لا توجد أخطاء مسجلة حتى الآن.` — Arabic, Cairo, RTL.
- `print` stays banned; `debugPrint` is gone from `lib/`.

## LUXURY export defects (Q36, Q37, glyph survival)

- `ResearchQualityRules._dropEmptyTables()` backs rule **Q36**: a `<table>` with a
  header row and no data row (`_tableHasDataRows`) is dropped together with its
  `Table N …` / `جدول N …` caption and the empty `short-table` wrapper, and
  `_dropEmptyListItems()` removes the `<ol start="2"><li></li></ol>` shell a lone
  markdown `2.` produces. Both are formatting repairs of the same writer defect.
- Rule **Q37** (`_dropEngineLabels`) deletes the pipeline label
  `Engine 4 — 10-pillar autonomous scientific lab` from the export, including
  inside `<pre>`/`<code>`: the label used to survive in the quoted protocol
  docstring because every other text repair skips code by design. The source is
  fixed too — `ExperimentsEngine.buildProtocolScript()` now opens with
  `"""Reproducible experiment protocol for the locked contract.`
- The Q11 repair no longer deletes a non-ASCII code point when the font coverage
  is unknown (`_coverage.isEmpty`, i.e. the font bundle did not load): that silent
  strip was the only stage in the export able to erase Greek letters and
  operators. `_normaliseCharacters` also runs with `skipMath: true`, so a math
  span's glyphs are never rewritten.
- `ResearchExportService.resolveReportTitle()` keeps a real topic: the English
  branch falls back to the Arabic topic instead of `Academic Research Report`,
  and the non-English branch reads the first H1 before the placeholder.
  `exportFileName()` drops a trailing `_1`…`_9` duplicate marker from the slug.
- A resumed run keeps Engine 4's figures: `ResearchService._beginRun({keepFigures})`
  only clears `PdfExporter.engineFigures` for a full run. A resume
  (`existingDrafts`/`onlyChapterIndices`) used to wipe the registry while the
  experiments station never re-ran, so the exported document kept `fig_N.png`
  markers that resolved to nothing.

## Scientific integrity gates (F1–F8)

Eight deterministic gates sit between the pipeline and the reader. Every one of
them decides in Dart — no gate may ask a model to verify a number, a citation or
a verdict — and every one is either a repair or a BLOCK. Their diagnostics
(violations, scores, ledger rows) go to the progress line, the run metadata and
`AppLog`, and **never** into the reader-facing document; none of them restores
Appendix C.

- **Dataset alignment (F1)** — `lib/services/dataset_alignment_auditor.dart`
  (`DatasetAlignmentAuditor`). `ExperimentDataSource.fromDocuments()` only marks
  a harvested series `real: true` when its indicator shares a term with the
  research topic (energy/power ontology) and hits no macro-economic deny-list
  (GDP, inflation, population…). A misaligned harvest falls back to
  `syntheticSeries` labelled `Synthetic generator (misaligned harvest: X)`, and
  the violation (topic terms + indicator) is recorded, so an energy paper can no
  longer "validate" on World Bank GDP growth. `ExperimentRun.dataAligned` carries
  the verdict into the evidence certificate.
- **Evidence certificate (F2)** — `lib/models/evidence_level.dart`
  (`EvidenceLevel`: theoretical → staticallyVerified → runtimeVerified →
  empiricallyValidated, with English/Arabic labels and a one-line definition
  each; `EvidenceCertificate`). Computed once per run from what the engine
  actually produced (`executed`, `unavailable`, `protocolExecuted`, `lintIssues`,
  `dataSource`) plus the F1 verdict; attached to the run checkpoint, the
  `ResearchResult` metadata and the PDF cover, and printed as one line in the
  experiments heading and on the cover. Rule **Q38** BLOCKs any sentence that
  claims more than the certificate allows (`validated`, `proves`,
  `verified experimentally`, `تحقق تجريبيًا`, `أثبت`, `نتائج مؤكدة`, …) and
  softens it deterministically.
- **DOI existence (F3)** — `lib/services/doi_resolver.dart`. `DoiResolver` asks
  `https://doi.org/api/handles/<doi>` once per cited DOI (2 s timeout, in-memory
  cache, at most 8 in flight) and `DoiReferencePruner` drops a reference whose
  DOI answers 404, remapping the in-text citations into a contiguous `1..k`
  bibliography. A timeout or transport error is fail-open: the reference is kept
  and reported as unverified. The network is never touched when the bibliography
  carries no DOI, and the export is never blocked on it.
- **Recomputed verdicts (F4)** — `ExperimentsEngine.recomputeVerdicts()`. The
  `__METRICS_JSON__` contract carries `id`, `test`, `statistic`, `p_value`,
  `effect_size`, `alpha` and `decision` per hypothesis; Dart decides CONFIRMED
  only when `p <= alpha` **and** `|effect| >= 0.1`, FALSIFIED when `p > alpha`,
  and `UNVERIFIED` (never CONFIRMED) when a number is missing or NaN. A
  contradiction keeps the recomputed value and records both in
  `ExperimentRun.verdictViolations`; the hypotheses table prints the recomputed
  label.
- **Synthetic labels (F5)** — `lib/services/synthetic_number_labeller.dart`.
  When the bound series is synthetic, Dart appends `[Synthetic]` after the first
  value of every numeric results row and every inline metric sentence of the
  experiments chapter (never inside fenced code, a data-URI image, or twice).
  `ResearchText.stripStraySyntheticTags()` keeps a `[Synthetic]` that annotates a
  value and still removes a stray tag in prose; the E7 repair/audit and
  `VerificationEditorService` both use it, so no later pass strips the label.
- **Semantic citation audit (F6)** — `lib/services/semantic_citation_auditor.dart`.
  For every in-text `[n]` the carrying sentence is scored against the reference's
  own vocabulary (`|sentence ∩ reference| / min(|sentence|, |reference|)` over
  stemmed content tokens). Below 0.30 the marker is removed, the sentence is
  kept and the hit (sentence, reference, score) is recorded; references never
  cited are reported too. It runs once on the assembled chapters, skips fenced
  code and table cells, and never calls a model.
- **Source reconciliation (F7)** — `lib/models/source_reconciliation.dart`.
  Appendix B states the three counts explicitly (`harvested 20 · accepted 12 ·
  cited 8`, English and Arabic), the bibliography is exactly the cited entries
  renumbered `1..k` through `ResearchEvidenceDrawer.bibliographyPlan()` (which
  also returns the body remap), and the assembly is refused with
  `SourceReconciliationException` when cited > accepted or a cited number falls
  outside `1..accepted`.
- **Claim / evidence ledger (F8)** — `lib/services/claim_evidence_ledger.dart`.
  Every chapter is split into claim sentences (percentage, metric name or result
  verb, English and Arabic) and each one binds to literature (a citation F6
  kept), runtime evidence (every number appears in the executed payload) or an
  appendix table. An unbound numeric claim gets one deterministic marker —
  `(modelled estimate)` / `(تقدير نموذجي)`, or `(theoretical, not executed)` /
  `(نظري غير منفّذ)` for a theoretical certificate — and is never reworded or
  deleted; a chapter with no bound claim and at least three unbound ones gets one
  closing sentence stating it is a design analysis. The ledger rows (claim,
  chapter, binding, evidence id, PASS/FAIL) go to `integrity['claimLedger']` and
  `AppLog`, never to the document.

`test/scientific_integrity_gates_test.dart` holds one focused case per gate.

## Report regression gates (G1–G8)

A real 47-page luxury report was audited after F1–F8 shipped and proved eight
further defects. They are fixed by the gates below, every one of them
deterministic (no gate asks a model anything), and each one has exactly one
focused test file.

- **One topic gate (G1)** — `lib/services/topic_alignment.dart`
  (`TopicAlignment`). The F1 ontology, aliases and macro-economic deny-list live
  once; `DatasetAlignmentAuditor` delegates to it and
  `SemanticCitationAuditor.audit(..., topic: …)` gates every reference on title +
  venue + snippet *before* reading a score. A refused reference is `OFF_TOPIC`
  (`CitationRejection.offTopic`), all of its markers leave the document, it
  leaves the bibliography and the violation records the score with both term
  sets. The gate is active whenever the research topic is inside the catalogue:
  `TopicAlignment.classify()` scores nine built-in lexicons and the research
  domain comes from the locked topic first, the plan second. Test:
  `test/topic_alignment_gate_test.dart`, `test/multi_domain_lexicon_test.dart`.
- **Sentence repair after a marker removal (G2)** —
  `lib/services/citation_sentence_repair.dart` (`CitationSentenceRepair`).
  Removing a marker is a text edit and owns the grammar: (a) a surviving marker
  → only the marker goes; (b) a surviving aligned reference supports the
  sentence → re-attribute as `Author (Year) [n]`; (c) the marker sat in a
  subordinate clause → delete the clause; (d) the sentence existed only to
  describe the refused reference → delete it. A cross-domain justification of a
  refused source is always deleted. `CitationSentenceRepair.audit()` is the
  global BLOCK: no sentence may open with Whereas/While/And/But/As/In contrast
  (or بينما/كما/أو), keep a dangling connector clause (`while offers`) or end on a
  bare comma; `CitationAuditReport.proseFindings` carries the survivors. Test:
  `test/citation_sentence_repair_test.dart`.
- **Claim binding (G3)** — the ledger receives `survivingNumbers` (topic gate ∧
  support score, recomputed after the citation pass) plus `rejectedCitations`, so
  a marker pointing at a refused entry binds nothing: the claim stays unbound,
  is recorded as `rejected [n]` and gets the deterministic marker of its
  certificate level. Test: `test/claim_binding_gate_test.dart`.
- **Evidence reason codes (G4)** — `EvidenceReasonCode` in
  `lib/models/evidence_level.dart`: `NOT_REQUESTED`, `PYODIDE_UNAVAILABLE`,
  `WEBVIEW_UNAVAILABLE`, `TIMEOUT`, `HEAL_EXHAUSTED`, `LINT_BLOCKED`,
  `NO_ALIGNED_DATA`, `SCRIPT_MISSING` (English + Arabic definition each).
  `EvidenceCertificate.reasonFromFacts()` derives it from the facts
  `ExperimentRun` records and the certificate prints
  `Evidence level: Theoretical (no executed run) — reason: NO_ALIGNED_DATA`
  (`مستوى الدليل: … — السبب: …`). Test: `test/evidence_reason_code_test.dart`.
- **Summary ↔ bibliography (G5/G6)** — `lib/services/report_consistency_gate.dart`
  (`ReportConsistencyGate`). Runs after the bibliography is pinned: the summary
  count sentence becomes `N sections · M accepted sources · K cited · evidence
  level: L`, a theoretical report opens it with the protocol statement, a
  surviving "N verified sources" claim is a blocking finding, an uncited
  bibliography entry leaves the list, and fewer than
  `minimumEvidenceBase = 8` cited sources appends the limited-base sentence to
  the summary and the limitations. Tests:
  `test/report_summary_consistency_test.dart`,
  `test/evidence_base_minimum_test.dart`.
- **Integrity status page (G7)** — `lib/services/scientific_integrity_gate.dart`
  (`ScientificIntegrityGate`). **The export is never refused**: a run that waited
  ten minutes for a 47-page report always gets its file. The gate audits the
  assembled HTML against the verified set the pipeline registered
  (`registerReport`, plain data so it crosses the export isolate) and appends one
  `<section class="integrity-status">` before the References section — in the
  standard PDF, the luxury PDF and the Word export, because it runs inside
  `ResearchExportService.assembleExportDocument()` after `verifyBeforeWrite()` —
  titled `Integrity status` / `حالة السلامة العلمية` with six deterministic lines:
  `Evidence level: <level> (reason: <CODE>)`, `Sources: harvested N · accepted M ·
  cited K`, `Citations rejected as off-topic: X`, `Citations with weak support:
  Y`, `Numeric claims without evidence: Z`, `Sentences removed or rewritten for
  broken prose: W`. Rules `G1`/`G2`/`G3` are BLOCK-level registry rules: the
  finding is recorded in `ResearchErrorRegistry.lastReport` (never in the
  document) and counted on the page. A document exported outside the research
  pipeline carries no certificate and gets no page. Test:
  `test/integrity_status_page_test.dart`.
- **Publication sanitiser** — `VerificationEditorService.selfReferencePhrases`
  also drops completion claims (`nothing failed in this run`, `all verification
  checks passed`, `the companion code station passed`, Arabic mirrors), and
  `shieldClaimMarkers()`/`restoreClaimMarkers()` protect the ledger markers from
  every sanitising pass (the execution-status rule that removes "not executed"
  used to delete the whole sentence, marker included).
- **Regression fixture (G8)** — `test/report_regression_test.dart` holds the
  audited report's own text: the "Whereas demonstrates … while offers …"
  paragraph, the three off-topic references (cited drops to 2), the "36 verified
  sources" summary, the percentage claims and the "nothing failed in this run"
  verdict.
- **Multi-domain lexicon (G1 follow-up)** — `TopicAlignment` carries one
  `DomainLexicon` per discipline in `domainOrder`: `energy_power`, `physics`,
  `economics_finance`, `medicine_health`, `computer_science`, `education`,
  `environment`, `social_sciences`, `life_sciences`. `classify(text)` returns
  `DomainClassification(domain, score, terms)` — every lexicon is matched with
  word boundaries over the canonical terms and their aliases, the domain with the
  most distinct hits wins, `score` is its share of the hits and `domainOrder`
  breaks a tie, so the result never depends on map iteration.
  `researchDomain(topic, plan)` lets the locked topic decide and falls back to
  the plan only. `evaluate()` judges a dataset or a reference against the
  research domain (same domain ⇒ on topic even with different wording; another
  domain ⇒ off-topic), and the macro-economic deny-list still overrides
  alignment — scoped to `physicalDomains` (`energy_power`, `environment`) so an
  economics study can research GDP without refusing its own sources. Test:
  `test/multi_domain_lexicon_test.dart`.
- **Export file name from the topic** — `ResearchExportService.exportFileName()`
  builds `<Stem>_Standard.pdf` / `_Luxury.pdf` / `<Stem>.doc` from the locked
  topic, never from a counter and never `Academic_Research_Report` while the
  topic has a usable word. `significantWords()` strips fenced code, HTML and
  entities, display/inline math, LaTeX commands, markdown links/emphasis and
  Arabic diacritics; drops `fileNameStopWords` (English + Arabic function words
  and the academic filler `research/report/paper/study`); keeps the first
  `maxFileWords = 8`; Title_Cases Latin while acronyms (`MCMC`, `GDP`), mixed
  case (`PyMC`) and numerals keep their shape, and Arabic is untouched.
  `_fitSlug()` joins with one `_`, caps at `maxFileNameSlug = 65` on a word
  boundary (a single longer word is cut at a rune boundary), `_tidyName()`
  collapses separators, drops the Android/Windows illegal characters and escapes
  the reserved device names. Fewer than two usable words gives
  `<Domain>_<Year>`, none gives `Research_Report_<yyyyMMdd_HHmmss>`. A fresh
  export is never numbered: `exportPdf`/`exportWord` pass an `exists` predicate
  and only a real collision adds `_<yyyyMMdd_HHmm>`. Test:
  `test/export_file_name_from_topic_test.dart`.

Developer diagnostics (violations, scores, ledger rows, audit findings) go to
the progress line, the run metadata (`integrity`), the in-app audit log
(`AppLog`) and the integrity status page counts. They never enter the
reader-facing prose, and none of these gates restores Appendix C.
