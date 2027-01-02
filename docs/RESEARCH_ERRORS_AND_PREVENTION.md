# Research Errors & Prevention Specification

This file is the permanent, living specification of the research export
pipeline. **Part 1** records every defect that already reached a published
report (`Report_11`, `Report_13`, `Report_14`). **Part 2** records the failure
modes the upcoming Spatio-Temporal Tensor / Lévy-jump reports will hit and the
guardrail that must already stop them.

The document is not documentation only: every rule below carries a stable id and
is enforced by `lib/services/research_error_registry.dart`, then verified by
`test/research_errors_registry_test.dart` and
`test/proactive_pdf_guard_test.dart`.

## How the specification is enforced

| Layer | Responsibility |
| --- | --- |
| `ResearchExportService.buildDocumentHtml()` | Single funnel for PDF (`Printing.convertHtml`) and Word (`.doc`). Runs `ResearchErrorRegistry.enforceDocument()` before the HTML leaves the service. |
| `ResearchExportService.prepareDocumentHtml()` | Runs the publication sanitiser, embeds the Engine 4 figures, then `ResearchErrorRegistry.healUntilClean()` + `verifyBeforeWrite()` — the post-render self-audit — before any byte is produced. The whole assembly runs in a background isolate (`ResearchExportService.assembleExportDocument`). |
| `ResearchExportService.buildPdfBytes()` | Standard **and** luxury PDF bytes: `prepareDocumentHtml()` → `Printing.convertHtml`. |
| `ResearchExportService.buildWordHtml()` | Runs `ResearchErrorRegistry.enforceFigures()` + `healUntilClean()` so Word obeys the same contract as the PDF. |
| `ResearchErrorRegistry` | Repairs what is deterministic, re-audits the produced document and records what is left in `ResearchErrorRegistry.lastReport`. |

Machine-readable contract:

* every rule carries a stable id — `E1`…`E9` for the errors already observed in
  `Report_11`, `Report_13` and `Report_14`, `P1`…`P12` for the anticipated ones
  (including the Phase 3 export defects: generic file names, DOI duplicates,
  lost diacritics and the math font shadowing the text font);
* the id list of this file and `ResearchErrorRegistry.rules` must stay
  identical, otherwise the specification and the code have drifted and CI
  (`flutter test`) fails;
* `ResearchErrorRegistry.audit()` returns **0 violations** for a document that
  left the pipeline, and `healUntilClean()` re-runs the repairs until that is
  true (at most three passes; a surviving violation is a developer signal, never
  reader-facing text).

---

# Part 1 — Historical errors observed in past research reports

Every rule in this part was observed in a real export. `Report_11` produced a
phantom Chapter 11 and a duplicated Table of Contents; `Report_13` shipped a
notation contract without its table, a mangled `\theta`/`\gamma` and no
simulation figures; `Report_14` leaked the internal audit vocabulary and the
evidence ids into the published PDF.

### E1 · Chapter splitting by Python comments

* **Observed (`Report_11`):** an un-fenced `# Requirements:` line inside the
  Chapter 10 Python block was read as a Markdown H1, so Chapter 10 was split
  into a fake Chapter 11 and the document gained blank pages.
* **Root cause:** `splitChapters()` treated every `^#` line as a chapter
  boundary, and code that lost its fence was indistinguishable from a heading.
* **Prevention:** `ResearchText.fenceUnfencedPython()` re-fences orphan Python
  before splitting; `splitChapters()` masks fenced **and** indented code blocks
  and dependency headings ("Code-Fence Shield"), so no comment, docstring or
  `# Requirements: pymc>=5.10` line can ever act as a heading again.
  `ResearchErrorRegistry` downgrades any surviving
  `Requirements`/`Dependencies`/`Imports`/`Setup` heading to a paragraph.
* **Guard check:** no `<h2>` may carry a code artefact (`#`, `import`,
  `pymc>=5.10`, `Requirements:` …).

### E2 · Double chapter and section numbering

* **Observed (`Report_11`):** the Table of Contents and the headings rendered
  `1. 1. Problem Formulation`, and the sub-headings of Chapter 4 restarted at
  `1.` instead of `4.1`.
* **Root cause:** the writer numbered its own headings and the exporter added
  its own counter on top; sub-headings were never re-based on the chapter.
* **Prevention:** `_stripLeadingSectionNumber()` removes *every* leading number
  before the exporter numbers a title; `_numberSubheadings()` re-bases `h3`
  headings on the chapter (`4.1`, `4.2`, …). The registry collapses a residual
  `N. N.` prefix in `<h2>`/`<li>` and rewrites a mis-based sub-heading prefix.
  The Table of Contents and the body heading share one label
  (`ResearchExportService._tocLabel()`), and both stylesheets plus the injected
  guard suppress the list marker (`ol.toc { list-style: none }`) because the
  canonical `N.` prefix is already part of the item text — an automatic marker
  on top of it is exactly what printed the duplicate number on page 1.
* **Guard check:** no `N. N.` sequence in `<h2>`/`<li>`/`<style>`; every numbered
  `<h3>` starts with its own chapter number; a document with an `ol.toc` must
  carry the marker-suppression rule.

### E3 · Unparsed Markdown tables containing math

* **Observed (`Report_13`):** tables with inline LaTeX (`$...$`) or bold cells
  rendered as raw `| --- |` pipes, or appeared inside a black code block,
  instead of a real table.
* **Root cause:** a pipe inside inline math split the row, the delimiter row no
  longer matched the header width, and GFM refused to build a table; a fenced
  table stayed `<pre><code>`.
* **Prevention:** `ResearchExportService.normalizeTables()` repairs delimiter
  rows, merges blank-line-separated rows, un-fences table-only fences and keeps
  math/code pipes inside their cell; it runs before the LaTeX `$` stripping and
  again inside `_markdownToHtml()`.
* **Guard check:** no paragraph may start with `|`, and no `<pre><code>` block
  may contain a table delimiter row.

### E4 · Missing Chapter 1 notation table

* **Observed (`Report_13`):** Chapter 1 referenced the locked Notation &
  Dimensionality contract but the table itself was absent.
* **Root cause:** the writer was asked for the table but not guaranteed to
  produce it, and nothing re-inserted the compiled contract.
* **Prevention:** `FoundationsEngine.ensureCanonicalNotationTable()` inserts the
  deterministic `ResearchIR.notationTable()` below Section 1's introductory
  sentence, `stripDuplicateNotationTables()` keeps exactly one copy, and the
  exporter re-dedupes the Markdown before the chapters are split.
  `ResearchErrorRegistry._pinNotationTableBelowIntro()` additionally moves the
  locked table (with its own heading) directly under the introducing paragraph
  when the writer emitted it pages later, because a sentence that says "the
  contract table below" must not point three pages ahead.
* **Guard check:** when the document mentions the notation contract, a table
  whose header carries `Symbol`/`الرمز` must exist, and the first paragraph that
  announces it must be followed by that table.

### E5 · LaTeX and symbol corruption

* **Observed (`Report_13`):** `\frac{1}{2}` collapsed to `12`, Greek letters
  (`\theta`, `\gamma`) mutated into `0`/`Y`, complexity became `O!(T;p;k)`,
  `MCMC` degraded to `Mcjs`, and raw `aligned` / `$` tokens leaked into prose.
* **Root cause:** successive regex passes deleted braces and backslashes without
  a canonical replacement map, and `&`, `\\` and environment markers survived.
* **Prevention:** `LatexCanonicalizer` + `_sanitizeMathSymbols()` replace macros
  longest-command-first into Unicode (`\alpha` → α … `\otimes` → ⊗),
  `ResearchText.stripRawLatexEnvironments()` removes environment markers,
  alignment ampersands and stray `$` outside code,
  `PdfExporter.injectMathFont()` embeds
  `assets/fonts/NotoSansMath-Regular.ttf`, and the registry runs the same
  canonicalisation on every text node before export.
  The registry merges its macro table with `ResearchText.latexGlyphs`, so the
  uppercase Greek (`\Theta`, `\Gamma`, `\Lambda`), the relations and `\mid`
  that only existed in one of the two tables can no longer fall through and
  print as a blank; `\hat{R}` keeps its combining mark (`R̂`) instead of
  collapsing to `R`.
* **Guard check:** no LaTeX command, `\begin{`/`\end{`, `aligned`, `O!(` or
  `$…$` pair may survive in prose (code blocks excluded), and the `O!(…)` repair
  uses `replaceAllMapped` — `replaceAll` does not expand `$1` and shipped the
  literal `O($1)` after a repair.

### E6 · Missing simulation figures

* **Observed (`Report_13`):** the Pyodide PNG charts (`fig_1`, `fig_2`,
  `fig_3`) were absent from Chapter 7 in the exported PDF.
* **Root cause:** figure markers were sanitised away when the registry of
  captured PNGs did not reach the exporter, and duplicate payloads were dropped
  silently.
* **Prevention:** `PdfExporter.registerEngineFigures()` → `resolveFigureMarkers()`
  rewrites `![Caption](fig_N.png)` into a data URI; `protectImageMarkers()`
  shields markers from the publication sanitiser; `enforceFigures()` wraps and
  audits every payload.
* **Guard check:** every registered figure payload must appear in the final HTML
  and no `fig_N.png` marker may survive.

### E7 · Internal audit and tag leakage

* **Observed (`Report_14`):** internal evidence ids (`[H17]`, `[H23]`) and
  pipeline meta-disclaimers (`10-pillar mathematical formalism`,
  `Every reported number comes from executed stdout`, `every simulation number
  is synthetic`, `the protocol is theoretical`, `no empirical results are
  claimed`, `ResearchIR`) reached the published report.
* **Root cause:** the audit appendix and the execution-status tags were written
  by the engines into the chapter bodies and no gate removed them.
* **Prevention:** `VerificationEditorService.sanitizeForPublication()` drops the
  integrity appendix, the execution-status tags and the AI/pipeline
  self-references; `ResearchText.stripExecutionDisclaimers()` removes them from
  prose and table cells. The registry deletes the offending **sentence** (never
  the surrounding science) and any residual evidence id from every text node,
  using the same blacklist (`ResearchErrorRegistry` holds
  `every reported number comes from executed stdout`, `researchir`,
  `the protocol is theoretical`, `every simulation number is synthetic`,
  `no empirical results are claimed`, …).
* **Guard check:** no `[H<n>]`, `[Synthetic]`, `10-pillar`, `ResearchIR`,
  `executed stdout`, `no empirical results are claimed`, `as an AI` or
  `لا توجد مصادر كافية` may remain.

### E8 · Phantom chapters beyond the locked 11-chapter structure

* **Observed (`Report_11`):** a stray dependency comment plus two writer-created
  "sections" pushed the document to a twelfth and thirteenth chapter; both were
  one-line phantom chapters that rendered as blank pages and broke the table of
  contents.
* **Root cause:** nothing bounded the number of chapters, so any heading that
  survived the code shield became a full chapter with its own page break.
* **Prevention:** `ResearchExportService._lockChapterStructure()` keeps Chapters
  `1`–`11` (`ResearchErrorRegistry.lockedChapterCount`) plus Appendices A/B and
  the References, and folds anything the writer added beyond Chapter 11 into the
  last real chapter as a sub-section instead of a new chapter.
* **Guard check:** no numbered `<h2>` above `11`; no chapter number twice.

### E9 · Orphaned notation contract paragraph without its table

* **Observed (`Report_13`):** the sentence "This paper fixes the Canonical
  Notation and Dimensionality Contract below" survived while its table was lost,
  so the report pointed the reader at nothing.
* **Root cause:** the table and its introduction travelled through separate
  sanitisers; one could be dropped while the other survived.
* **Prevention:** `ResearchErrorRegistry._dropOrphanNotationParagraphs()` removes
  a notation-contract paragraph whose next block is not the table, so the reader
  never sees a dangling promise.
* **Guard check:** every paragraph that announces the notation contract is
  immediately followed by a `<table>` (directly, or inside its wrapper).

---

# Part 2 — Anticipated future errors & mandatory guardrails

The next reports (Spatio-Temporal Tensor models, Lévy-jump processes, multi-city
benchmarks) will push notation, table width and page geometry past what
`Report_11`–`Report_14` exercised. The following rules must hold **before** the
first such report ships.

### P1 · Complex math, tensor and stochastic notation overflow

Multi-index tensors (`\mathcal{X}`, `\mathcal{G}`, `\times_1`, `\times_2`,
`\times_3`, `\otimes`, `\odot`), jump processes (`\Delta L_t`, `\nu(dz)`) and
long multi-line equations must never be corrupted or clipped, in KaTeX (luxury)
and in the standard PDF alike.

* **Rule:** no raw structural macro (`\mathcal`, `\otimes`, `\odot`, `\times_`,
  `\sum_`, `\int_`, `\Delta L_`, `\mathbb{`, `\nu(dz)`) may reach the document;
  the stylesheet must allow breaking a long math run (`overflow-wrap: anywhere`)
  and keep the Unicode operators intact.
* **Enforcement:** the canonicaliser maps the macros to Unicode
  (`\mathcal{X}` → `X`, `\otimes` → `⊗`, `\odot` → `⊙`, `\times` → `×`,
  `\sum` → `∑`, `\int` → `∫`, `\Delta` → `Δ`, `\nu` → `ν`); the registry injects
  the overflow guard into the stylesheet and re-audits.

### P2 · Wide multi-column table overflow

Large parameter/tensor benchmark tables must never overflow the page margin.

* **Rule:** the stylesheet must declare `table-layout: fixed`,
  `word-wrap: break-word` and `overflow-wrap`/`word-break` on `th`/`td`; the
  standard PDF keeps proportional column widths.
* **Enforcement:** `ResearchErrorRegistry` injects the fixed-layout table guard
  into every export stylesheet (standard and luxury) when it is missing, so
  cells wrap proportionally instead of pushing the table off the page.
  `_markWideTables()` tags every table with six or more columns as
  `class="wide-table"`; the guard (and both templates) give it a smaller font and
  `word-break: normal`, so a header keeps `Benchmark`/`Complexity` intact instead
  of being shredded into `Benchmar-k` by the global `overflow-wrap: anywhere`.
* **Guard check:** a table with six or more columns must carry the
  `wide-table` class.

### P3 · Blank / orphan pages and broken page breaks

No blank page may appear anywhere in the document.

* **Rule:** no two consecutive `<div class="chapter-break"></div>`, no break
  directly after `<body>` or directly before `</body>`, and no chapter that is
  only a heading followed by another break.
* **Enforcement:** the registry collapses repeated breaks, trims the leading and
  trailing break and drops a heading-only chapter together with its break.

### P4 · Citation mismatch and duplicate bibliography entries

Every in-text citation must resolve to exactly one bibliography entry.

* **Rule:** when a References section is present, each in-text `[n]` must have a
  matching `[n]` entry, and no bibliography number may appear twice.
* **Enforcement:** the registry strips orphan in-text markers and keeps the
  first entry of every duplicated bibliography number; `auditClaims()` keeps
  reporting the orphans as run diagnostics.

### P5 · Chart caption and resolution integrity

Every embedded figure (`fig_1` … `fig_N`) must render at the captured DPI with
its exact caption directly beneath it, and image plus caption must never be
split across pages.

* **Rule:** each data-URI `<img>` must live inside
  `<figure class="chart-figure">` with a `<figcaption>` immediately after the
  image; `.chart-figure` must declare `page-break-inside: avoid`; no figure may
  be nested inside another.
* **Enforcement:** `enforceFigures()` wraps a bare image in a figure with the
  caption taken from its `alt` text, folds a nested figure into its parent and
  audits the structure.

### P6 · Empty math parentheses and vanished glyphs

A glyph the font cannot render, or a macro stripped with its argument, leaves an
empty slot behind: `Inv-Gamma( , \beta_0)`, `I( )`, `( , )`. The upcoming
tensor/Lévy reports multiply those slots, so the rule is absolute: no empty math
argument may ever ship.

* **Rule:** no `( ,` / `( ;` / `, )` / `( )` sequence may appear in prose or in a
  table cell.
* **Enforcement:** `ResearchErrorRegistry._fillEmptyMathSlots()` fills the slot
  with a middle dot (`(·, β₀)`), `PdfExporter.injectMathFont()` embeds the Noto
  Sans Math font so Greek letters and operators keep a glyph, and the audit
  re-checks the rendered stream.

### P7 · Figure placement inside the results chapter

`Report_13` lost its charts because a marker drifted into the appendix. In the
locked structure the Engine 4 figures belong to Chapter 7 (results).

* **Rule:** when the document numbers a Chapter 7, every captured figure lives
  inside that chapter and none appears after the bibliography.
* **Enforcement:** `ResearchExportService._pinFiguresToResultsChapter()` moves a
  stray `![…](fig_N.png)` marker into the results chapter before the HTML is
  built; the registry audits the position of every `chart-figure`.

### P8 · Near-empty orphan pages from forced chapter breaks

A chapter carrying a handful of words starts on a fresh page and leaves most of
it blank — the classic "orphan page" of long reports.

* **Rule:** a chapter under 150 characters of text (`minimumChapterCharacters`)
  and without an image must not be preceded by a forced page break.
* **Enforcement:** `ResearchErrorRegistry._dropOrphanChapterBreaks()` removes the
  forced break in front of such a chapter (the content stays, the page break
  does not), and the audit re-checks the rendered document.

### P9 · Generic export file names instead of the report topic

Every export used to land in the temp directory as `Academic Research
Report.pdf`, so three consecutive reports overwrote each other and the user could
not tell the standard sheet from the luxury one in the share sheet.

* **Rule:** the name of an export is built from the report topic — a
  filesystem-safe slug of at most 65 characters — plus the template variant and
  the real extension: `<Topic>_Standard.pdf`, `<Topic>_Luxury.pdf`, `<Topic>.doc`.
  Only a title with no usable word falls back to
  `Research_Report_<yyyyMMdd_HHmmss>`.
* **Enforcement:** `ResearchExportService.exportFileName()` (called by both
  `exportPdf()` and `exportWord()`) folds Latin accents with
  `ResearchText.foldLatinAccents()` (`Lévy` → `Levy`), keeps Arabic letters,
  collapses every other run of characters into one `_` and truncates on a word
  boundary; `ResearchExportService.topicSlug()` is the testable core.

### P10 · Duplicate references under different indices (same DOI or title)

One work can enter the bibliography twice — OpenAlex and Tavily return it with
different author formatting, a DOI in another letter case, or the writer reprints
it — and then two `[n]` markers point at the same paper while the body cites the
one that is about to be renumbered.

* **Rule:** before the final `[N]` indices are assigned, an entry is merged into
  the canonical one when its normalized DOI (`https://doi.org/10.1000/ABC` →
  `10.1000/abc`) matches, or when its normalized title is more than 90 % similar
  (`referenceTitleSimilarityThreshold`); in-text citations are rewritten to the
  surviving index, and the bibliography stays 1-to-1 with the citations.
* **Enforcement:** `ResearchExportService._parseReferenceEntries()` curates the
  markdown bibliography and returns the citation `remap` applied by
  `_remapCitations()`; `ResearchErrorRegistry._collapseDuplicateReferences()`
  performs the same merge on the rendered HTML, renumbers the survivors and
  rewrites every `[n]` outside code blocks, and `_auditReferenceDuplicates()`
  reports any duplicate as `P10`.

### P11 · Decomposed diacritics and replacement glyphs (Lévy)

`Report_14` printed `Lévy` as `L vy`: a PDF extract delivered `e` + U+0301 and
none of the export fonts carries a combining acute, so the accent slot stayed
empty. `U+FFFD` left behind by a decoder is the same class of defect.

* **Rule:** no combining Latin diacritic and no replacement character may reach
  the PDF or Word stream; accented Latin is always precomposed (`é`, `ç`, `ñ`).
  Math accents this app typesets on purpose (`\hat` U+0302, `\tilde` U+0303,
  `\bar` U+0304, `\vec` U+20D7) are never folded — `Ô` is not `Ô`.
* **Enforcement:** `ResearchText.composeLatinDiacritics()` recombines every
  supported base+mark pair; `ResearchErrorRegistry._repairDiacritics()` runs the
  pass outside fenced code and drops `U+FFFD`, and `_auditDiacritics()` reports a
  surviving pair as `P11`.

### P12 · Math font shadowing the text font (vanished Greek and accents)

The embedded `NotoSansMath` font carries the math glyphs but almost no accented
Latin. As long as it led the `body` font stack, `é` had no glyph and Greek
letters fell back to a symbol font that replaced them (`\theta` → `0`).

* **Rule:** `body` must start with a text family (`Cairo`, `Noto Sans`,
  `DejaVu Sans`); `'NotoSansMath'` / `'Noto Sans Math'` may only appear on
  `.math`, `.math-callout` and `.frac`.
* **Enforcement:** both `ResearchPdfTemplate` stylesheets declare the math font
  on the math selectors only; `ResearchErrorRegistry._auditTextFontPrecedence()`
  reports a `body` stack that starts with the math font as `P12` and
  `_repairTextFontPrecedence()` removes the math family from that stack.

---

## Export threading contract (no ANR on export)

The export pipeline is not a document rule but it is a hard contract: a report
of ~180 KB (11 chapters, 44 sections, 11 benchmark tables) needs ~1.2 s of pure
Dart assembly on a desktop CPU and several seconds on the Redmi Note 13, and
`Printing.convertHtml` adds the native render on top. Running that on the UI
isolate froze the app long enough for Android to show its "ذاكرلي isn't
responding" dialog on the first tap of **PDF قياسي** / **PDF فاخر**.

* `ResearchExportService.assembleExportDocument()` is the pure, synchronous
  funnel (document HTML → figure embedding → `healUntilClean()` →
  `enforceFigures()` → `verifyBeforeWrite()`).
* `ResearchExportService.prepareDocumentHtml()` (PDF standard + luxury) and
  `exportWord()` never call it on the UI isolate: they hand the plain-data
  payload (title, markdown, style, font bytes, figure map) to `Isolate.run()`.
  A platform without isolates falls back to the inline call so the export still
  produces a document.
* The isolate owns its own statics, so `ResearchErrorRegistry.lastReport` is
  copied back to the main isolate after the run; the figure registry is re-seeded
  from the serialised map (`PdfExporter.registerEngineFigures`).
* The UI shows the modal `جاري تجهيز ملف PDF للمشاركة...` sheet, which is
  dismissed in `finally`-style code on both success and failure.
* Regex-hygiene rule: a nested quantifier such as `(?:[…]+\s*)+` backtracks
  exponentially on a long emphasis run. `_stripLeadingSectionNumber()` uses a
  single character class instead.

---

## Part 2b — Scientific integrity gates (G1–G3)

The gates of this part judge what a report may *say*. Every one of them is a
BLOCK in the registry sense — there is no deterministic rewrite at export time,
so the finding is recorded — but **the export is never refused**: a run that
waited ten minutes for a 47-page report always gets its file. The audit runs in
`ResearchExportService.assembleExportDocument()` after `healUntilClean()` and
before any byte is written, against the verified set the research pipeline
registered for that report (`ScientificIntegrityGate.registerReport`); a document
exported outside the pipeline carries no certificate. The findings travel to
`ResearchErrorRegistry.lastReport`, to the in-app audit log and to one
deterministic status page at the end of the document. A developer diagnostic
never enters the reader-facing prose and never restores Appendix C.

### G1 · Off-topic reference still carrying an in-text marker

The audited 47-page report cited a quantum-Bayesian formalism, an ecology
population-dynamics paper and a corruption-index paper in an energy-forecasting
study: three of five bibliography entries, 50 in-text markers.

* **Detection:** a marker `[n]` of a reference the topic gate refused
  (`CitationRejection.offTopic`) survives in the body of any section.
* **Repair:** none at export time — the repair belongs to the citation pass. A
  survivor is reported and counted on the status page.

### G2 · Sentence broken by a citation removal

`[1] demonstrates Bayesian state-space estimation …` lost its marker and shipped
as `Whereas demonstrates Bayesian …`, `while offers a quantum-Bayesian
formalism`.

* **Detection:** `CitationSentenceRepair.audit()` finds a sentence that opens
  with `Whereas|While|And|But|As|In contrast` (or بينما / كما / أو), keeps a
  dangling connector clause (`while offers`) or ends on a bare comma or a
  subject-less connective.
* **Repair:** none at export time — the removal itself owns the grammar. A
  survivor is reported and counted on the status page.

### G3 · Unbound numeric claim in the exported document

The report printed 28 percentage claims (`improves CRPS by at least 5%`,
`10% lower interval score`) with no citation, no executed number and no marker.

* **Detection:** `ClaimEvidenceLedger.isClaimSentence()` on every sentence of
  every section (tables, figures, code and the bibliography are excluded): a
  claim with a number binds to nothing when it carries no `[n]` from the verified
  set, no number of the executed payload and no deterministic marker.
* **Repair:** none at export time — the ledger appends `(modelled estimate)` /
  `(theoretical, not executed)` while the chapter is written. A marker-less
  survivor is reported and counted on the status page.

### G7 · Integrity status page

The status page is the last page of every exported report and the report itself
is never withheld. `ScientificIntegrityGate.attach()` inserts one
`<section class="integrity-status">` before the References section, in the
standard PDF, the luxury PDF and the Word export (it runs inside the shared
`assembleExportDocument()` funnel, after `verifyBeforeWrite()`), titled
`Integrity status` / `حالة السلامة العلمية` and carrying six deterministic lines:

1. `Evidence level: <level> (reason: <REASON_CODE>)` (gate G4)
2. `Sources: harvested N · accepted M · cited K` (gate F7)
3. `Citations rejected as off-topic: X` (gate G1)
4. `Citations with weak support: Y` (gate F6)
5. `Numeric claims without evidence: Z` (gate F8/G3)
6. `Sentences removed or rewritten for broken prose: W` (gate G2)

---

## Part 3 — Quality rules (Q1–Q34)

Part 3 is the typographic and metadata contract of the rendered export. Every
rule is enforced by `ResearchQualityRules` (called from
`ResearchErrorRegistry.enforceDocument()` and `audit()`), so it runs inside
`healUntilClean()` before a single byte is written and again on the Word HTML.
A rule is either a **deterministic repair** or a **BLOCK**: a BLOCK has no
rewrite, the violation is recorded in `ResearchErrorRegistry.lastReport` for the
developer and the document is never silently morphed into something else. Text
repairs skip `pre`, `code`, `style` and `script` without exception.
### Q1 · Unrendered inline math

* **Detection:** inline math still wrapped in `$…$` inside a text node.
* **Repair:** convert to `.math` span, strip the `$`.
### Q2 · Unrendered LaTeX delimiters

* **Detection:** literal `\(…\)` or `\[…\]` in the output.
* **Repair:** same as Q1, the delimiters become the span.
### Q3 · Raw LaTeX commands in prose

* **Detection:** `\frac` `\mathrm` `\text` `\cite` `\ref` `\label` `\begin` outside math.
* **Repair:** unwrap and drop the command, keep its argument.
### Q4 · Unbalanced LaTeX delimiters

* **Detection:** odd `$` count per paragraph, `{`/`}` mismatch inside a math span.
* **Repair:** drop the stray delimiter.
### Q5 · Double-escaped entities

* **Detection:** `&amp;amp;` `&amp;lt;` `&amp;nbsp;`.
* **Repair:** unescape one level until stable.
### Q6 · Mojibake text

* **Detection:** `â€™` `Ã©` `Â°` `Ã¨` `â€œ`.
* **Repair:** reverse the UTF-8-as-Latin-1 decode.
### Q7 · Leaked Markdown markers

* **Detection:** `**` `__` `##` ``` ``` ``` `>` at line start outside `pre`.
* **Repair:** strip the marker, keep the text.
### Q8 · Punctuation glyph absent from the font

* **Detection:** curly quotes or dashes with no glyph.
* **Repair:** normalise to ASCII.
### Q9 · Unicode minus and dashes in numbers

* **Detection:** U+2212 or an en/em dash inside a number or a table cell.
* **Repair:** replace with `-`.
### Q10 · Invisible characters

* **Detection:** U+00A0, U+200B–U+200D, U+2060, U+FEFF, U+00AD.
* **Repair:** remove.
### Q11 · Missing glyph coverage

* **Detection:** the character audit finds an uncovered code point.
* **Repair:** the repair chain from 2C: safe equivalent, else fallback family, else strip and record.
### Q12 · Body font not embedded

* **Detection:** no `@font-face` for the family the body stack uses.
* **Repair:** inject it, BLOCK when the bytes are missing.
### Q13 · Math span without the math font

* **Detection:** the computed family of `.math`/`.frac`/`.katex` lacks the embedded math family.
* **Repair:** rewrite that element's style.
### Q14 · Network resource in the export

* **Detection:** any `http`/`https` `src` or `href` on a resource tag, or a remote `@import`.
* **Repair:** BLOCK.
### Q15 · Math not rendered before capture

* **Detection:** a `.math` span still holding backslash commands, or the readiness flag unset.
* **Repair:** BLOCK and re-render.
### Q16 · Code block overflow

* **Detection:** a `pre` line wider than the printable width.
* **Repair:** `white-space: pre-wrap` plus `word-break: break-word`.
### Q17 · Unbreakable long token

* **Detection:** a single token over 40 chars (URL, DOI, hash).
* **Repair:** wrap in `span.ref-url` with `word-break: break-all`.
### Q18 · Table row width mismatch

* **Detection:** a `tr` whose cell count differs from the widest row.
* **Repair:** pad, or merge the extra cells into the last one.
### Q19 · Block content inside a table cell

* **Detection:** `p`, `ul`, `div` or a fence inside a `td`.
* **Repair:** unwrap to inline.
### Q20 · Table without a repeating header

* **Detection:** a table over 12 rows with no `thead`.
* **Repair:** move the first row into `thead`.
### Q21 · Orphan heading

* **Detection:** a heading as the last element of a page container or right before a page break.
* **Repair:** `page-break-after: avoid`.
### Q22 · Figure separated from its caption

* **Detection:** a `figure` with a missing, empty or misplaced `figcaption`.
* **Repair:** move or recreate the caption inside the figure.
### Q23 · Placeholder tokens

* **Detection:** `TBD` `TODO` `FIXME` `[[cite]]` `[[ref]]` `%s` `%d`.
* **Repair:** BLOCK.
### Q24 · Null and NaN statistics

* **Detection:** `NaN` `Inf` `Infinity` `None` `null` `undefined` `-0.0` printed as a value.
* **Repair:** BLOCK.
### Q25 · Number formatting

* **Detection:** `p = 0.00000`, a decimal comma, a percentage over 100.
* **Repair:** normalise, BLOCK on impossible p values.
### Q26 · Duplicate consecutive paragraphs

* **Detection:** two adjacent paragraphs with a similarity over 0.9.
* **Repair:** drop the second.
### Q27 · Repeated sentence inside one paragraph

* **Detection:** the same sentence of 40+ chars three times.
* **Repair:** keep the first occurrence.
### Q28 · Heading hierarchy jump

* **Detection:** `h2` followed directly by `h4`, or a heading deeper than `h6`.
* **Repair:** re-base onto the parent.
### Q29 · TOC mismatch

* **Detection:** a TOC entry with no heading, or a heading missing from the TOC.
* **Repair:** rebuild the TOC from the final headings.
### Q30 · Reference numbering

* **Detection:** gaps, non-sequential numbers, Markdown markers inside the bibliography.
* **Repair:** renumber 1..k and strip the markers.
### Q31 · Truncated sentence at a chapter end

* **Detection:** the last text block ends with a dangling connector or an opening parenthesis.
* **Repair:** BLOCK.
### Q32 · Leaked HTML tags as text

* **Detection:** escaped `br`, `p`, `nbsp` rendered as literal text.
* **Repair:** unescape and re-parse.
### Q33 · Duplicate title in the body

* **Detection:** the document title repeated as the first body heading.
* **Repair:** drop the duplicate.
### Q34 · Export metadata

* **Detection:** missing document title, or a page size that is not A4 (A4 landscape for slides).
* **Repair:** set it, BLOCK on a mismatch.
### Q35 · Font resource does not resolve

* **Detection:** an `@font-face` `src` or any `url(…)` in the export HTML that is neither inlined (`data:`) nor a face bundled under `assets/katex/fonts/`.
* **Repair:** inline the bundled woff2 as a base64 `data:` source (the bundled
  KaTeX stylesheet references `url(fonts/KaTeX_*.woff2)` and the renderer cannot
  see the Flutter bundle, so `KaTeX_Main` used to fall back to a device serif);
  BLOCK when the bytes are missing.

### Q36 · Table with a header row and no data rows

* **Detection:** a `<table>` whose `<tbody>` (or, without a tbody, whose rows)
  carries no data row — only the header row survives.
* **Repair:** drop the table together with its caption (`Table 3 …`, `جدول 3 …`
  or `class="table-caption"`) and the empty `short-table` wrapper it leaves
  behind, so the reader never meets a framed header with nothing under it.

### Q37 · Internal engine label in the export

* **Detection:** the pipeline's own label — `Engine 4 — 10-pillar autonomous
  scientific lab` and its variants — anywhere in the export HTML, including the
  fenced code block where the generated protocol docstring is quoted.
* **Repair:** delete the label line (or the bare phrase when it sits inside a
  sentence). The protocol script header no longer emits it either; the sanitiser
  skips code by design, so the label is removed at the source *and* here.

### Q38 · Claim exceeds the evidence certificate

* **Detection:** the document declares its own certificate (`Evidence level:
  Runtime Verified (SEED = 42, Pyodide)` / `مستوى الدليل: …`) and a sentence
  claims more than that level licenses — `validated`, `empirically validated`,
  `confirmed on real data`, `verified experimentally`, `proves`, `تحقق تجريبيًا`,
  `أثبت`, `نتائج مؤكدة`, `مُثبت عمليًا`.
* **Repair:** soften the verb phrase deterministically to the certificate's own
  wording (`proposed as a design hypothesis` at
  `EvidenceLevel.theoretical`, `observed in the executed protocol run` /
  `indicates` above it) — the rest of the sentence and the science are untouched.
  BLOCK when a phrase still survives, e.g. because it was split across inline
  markup. A document that carries no certificate line is out of scope.

## Enforcement matrix

| Rule | Code | Test |
| --- | --- | --- |
| E1 | `ResearchText.fenceUnfencedPython`, `ResearchExportService.splitChapters`, `_downgradeCodeHeadings` | `an un-fenced dependency line never becomes a phantom chapter` |
| E2 | `_stripLeadingSectionNumber`, `_tocLabel`, `_numberSubheadings`, `_collapseDoubleNumbers`, `ol.toc` marker suppression | `a title with two numbers yields one Table of Contents number` |
| E3 | `ResearchExportService.normalizeTables`, `_splitTableRow` | `keeps a pipe that belongs to inline math inside its cell` |
| E4 | `FoundationsEngine.ensureCanonicalNotationTable`, `stripDuplicateNotationTables`, `_pinNotationTableBelowIntro` | `is inserted right below the introductory sentence` |
| E5 | `LatexCanonicalizer`, `_sanitizeMathSymbols`, `ResearchText.stripRawLatexEnvironments` | `raw LaTeX environments and dollars are removed from prose` |
| E6 | `PdfExporter.registerEngineFigures`, `resolveFigureMarkers`, `enforceFigures` | `embeds the captured figures and keeps their captions` |
| E7 | `VerificationEditorService.sanitizeForPublication`, `ResearchText.stripExecutionDisclaimers`, `_leakPhrases` | `the publication gate drops the theoretical-protocol tags` |
| E8 | `ResearchExportService._lockChapterStructure`, `_auditChapterLock` | `a twelfth chapter is folded back into Chapter 11` |
| E9 | `ResearchErrorRegistry._dropOrphanNotationParagraphs` | `an orphaned notation paragraph is dropped` |
| P1 | `_sanitizeTextNodes`, guard stylesheet injection | `complex tensor notation never reaches the document raw` |
| P2 | guard stylesheet injection, `_markWideTables` (six-column threshold) | `wide benchmark tables carry the fixed-layout guard` |
| P3 | `_collapseBreaks`, `_dropEmptyChapters` | `blank pages are collapsed` |
| P4 | `_rectifyCitations` | `orphan citations are stripped and duplicates removed` |
| P5 | `enforceFigures`, `.chart-figure` CSS | `every figure keeps its caption directly beneath` |
| P6 | `_fillEmptyMathSlots`, `PdfExporter.injectMathFont` | `an empty math argument is filled instead of shipped` |
| P7 | `ResearchExportService._pinFiguresToResultsChapter`, `_auditFigurePlacement` | `the captured figure is pinned to the results chapter` |
| P8 | `_dropOrphanChapterBreaks` | `a near-empty chapter never starts on a forced break` |
| P9 | `ResearchExportService.exportFileName`, `topicSlug`, `ResearchText.foldLatinAccents` | `an export is named after the report topic` |
| P10 | `ResearchExportService._parseReferenceEntries`, `_remapCitations`, `_collapseDuplicateReferences` | `a DOI duplicate collapses into one entry and keeps the citation` |
| P11 | `ResearchText.composeLatinDiacritics`, `_repairDiacritics`, `_auditDiacritics` | `a decomposed Levy keeps its accent` |
| P12 | `ResearchPdfTemplate` body stack, `_auditTextFontPrecedence`, `_repairTextFontPrecedence` | `the math font never shadows the text font` |
| Q1 | `ResearchQualityRules` Q1 repair | `Q1: unrendered inline math` |
| Q2 | `ResearchQualityRules` Q2 repair | `Q2: unrendered latex delimiters` |
| Q3 | `ResearchQualityRules` Q3 repair | `Q3: raw latex commands in prose` |
| Q4 | `ResearchQualityRules` Q4 repair | `Q4: unbalanced latex delimiters` |
| Q5 | `ResearchQualityRules` Q5 repair | `Q5: double-escaped entities` |
| Q6 | `ResearchQualityRules` Q6 repair | `Q6: mojibake text` |
| Q7 | `ResearchQualityRules` Q7 repair | `Q7: leaked markdown markers` |
| Q8 | `ResearchQualityRules` Q8 repair | `Q8: punctuation glyph absent from the font` |
| Q9 | `ResearchQualityRules` Q9 repair | `Q9: unicode minus and dashes in numbers` |
| Q10 | `ResearchQualityRules` Q10 repair | `Q10: invisible characters` |
| Q11 | `ResearchQualityRules` Q11 repair | `Q11: missing glyph coverage` |
| Q12 | `ResearchQualityRules` Q12 repair | `Q12: body font not embedded` |
| Q13 | `ResearchQualityRules` Q13 repair | `Q13: math span without the math font` |
| Q14 | `ResearchQualityRules` Q14 repair | `Q14: network resource in the export` |
| Q15 | `ResearchQualityRules` Q15 repair | `Q15: math not rendered before capture` |
| Q16 | `ResearchQualityRules` Q16 repair | `Q16: code block overflow` |
| Q17 | `ResearchQualityRules` Q17 repair | `Q17: unbreakable long token` |
| Q18 | `ResearchQualityRules` Q18 repair | `Q18: table row width mismatch` |
| Q19 | `ResearchQualityRules` Q19 repair | `Q19: block content inside a table cell` |
| Q20 | `ResearchQualityRules` Q20 repair | `Q20: table without a repeating header` |
| Q21 | `ResearchQualityRules` Q21 repair | `Q21: orphan heading` |
| Q22 | `ResearchQualityRules` Q22 repair | `Q22: figure separated from its caption` |
| Q23 | `ResearchQualityRules` Q23 repair | `Q23: placeholder tokens` |
| Q24 | `ResearchQualityRules` Q24 repair | `Q24: null and nan statistics` |
| Q25 | `ResearchQualityRules` Q25 repair | `Q25: number formatting` |
| Q26 | `ResearchQualityRules` Q26 repair | `Q26: duplicate consecutive paragraphs` |
| Q27 | `ResearchQualityRules` Q27 repair | `Q27: repeated sentence inside one paragraph` |
| Q28 | `ResearchQualityRules` Q28 repair | `Q28: heading hierarchy jump` |
| Q29 | `ResearchQualityRules` Q29 repair | `Q29: toc mismatch` |
| Q30 | `ResearchQualityRules` Q30 repair | `Q30: reference numbering` |
| Q31 | `ResearchQualityRules` Q31 repair | `Q31: truncated sentence at a chapter end` |
| Q32 | `ResearchQualityRules` Q32 repair | `Q32: leaked html tags as text` |
| Q33 | `ResearchQualityRules` Q33 repair | `Q33: duplicate title in the body` |
| Q34 | `ResearchQualityRules` Q34 repair | `Q34: export metadata` |
| Q35 | `ResearchQualityRules` Q35 repair (inlines the bundled woff2, BLOCK when absent) | `Q35: font resource does not resolve` |
| Q36 | `ResearchQualityRules._dropEmptyTables`, `_dropEmptyListItems`, `_tableHasDataRows` | `Q36: a header-only table and its caption are dropped` |
| Q37 | `ResearchQualityRules._dropEngineLabels`, `ExperimentsEngine.buildProtocolScript` header | `Q37: the engine label never survives inside a code block` |
| Q38 | `ResearchQualityRules._softenClaims`, `_auditClaimStrength`, `declaredLevel`, `EvidenceCertificate` | `F2 · evidence certificate` |

## Change protocol

1. Add the new rule to the matching part above with the next free id
   (`E10`, `P9`, …) and the *Observed* / *Prevention* / *Guard check* triple.
2. Add the id to `ResearchErrorRegistry.rules` with the same title.
3. Implement the check in `ResearchErrorRegistry.audit()` and, when the fix is
   deterministic, the repair in `enforceDocument()` / `enforceFigures()`.
4. Add the regression case to `test/research_errors_registry_test.dart` (and to
   `test/proactive_pdf_guard_test.dart` when the rule is exercised end to end);
   the suite fails if the document and the registry disagree on the id list.
