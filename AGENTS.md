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

PDF handling never truncates: `PdfAttachmentService.extractPages()` returns every
page (text or a rendered PNG for scanned pages) and `ChatAttachment.pageTexts`
carries them into the workspace as `[UserDoc-N, Page X]` chunks.
