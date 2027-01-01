# Research Errors & Prevention Specification

This file is the single source of truth for the defects that have reached a
published research report, and for the rules that must hold before a new
document is exported. It is **not** documentation only: every rule below is
enforced by `lib/services/research_error_registry.dart` and verified by
`test/research_errors_registry_test.dart`.

## How the specification is enforced

| Layer | Responsibility |
| --- | --- |
| `ResearchExportService.buildDocumentHtml()` | Single funnel for PDF (`Printing.convertHtml`) and Word (`.doc`). Runs `ResearchErrorRegistry.enforceDocument()` before the HTML leaves the service. |
| `ResearchExportService.buildPdfBytes()` | Embeds the Engine 4 figures, then runs `ResearchErrorRegistry.enforceFigures()` on the final document. |
| `ResearchExportService.buildWordHtml()` | Runs `ResearchErrorRegistry.enforceFigures()` so Word keeps the same figure contract as the PDF. |
| `ResearchErrorRegistry` | Repairs what is deterministic, then re-audits the produced document and records the remaining violations in `ResearchErrorRegistry.lastReport`. The export never fails silently: a violation is a run diagnostic, never reader-facing text. |

Machine-readable contract:

* every rule carries a stable id — `E1`…`E7` for historical errors, `P1`…`P5`
  for the anticipated ones;
* the id list of this file and `ResearchErrorRegistry.rules` must stay
  identical, otherwise the specification and the code have drifted and CI
  (`flutter test`) fails;
* `ResearchErrorRegistry.audit()` returns **0 violations** for a document that
  left the pipeline.

---

## Section 1 — Historical errors observed in past research reports (must never recur)

### E1 · Chapter splitting by Python comments

* **Observed:** an un-fenced `# Requirements:` line inside the Chapter 10 Python
  block was read as a Markdown H1, so Chapter 10 was split into a fake
  Chapter 11 and the document gained blank pages.
* **Root cause:** `splitChapters()` treated every `^#` line as a chapter
  boundary, and code that lost its fence was indistinguishable from a heading.
* **Prevention:** `ResearchText.fenceUnfencedPython()` re-fences orphan Python
  before splitting; `splitChapters()` masks fenced blocks and dependency
  headings; once a document numbers its chapters an unnumbered heading stays in
  the body. `ResearchErrorRegistry` downgrades any surviving
  `Requirements`/`Dependencies`/`Imports`/`Setup` heading to a paragraph.
* **Guard check:** no `<h2>` may carry a code artefact (`#`, `import`,
  `pymc>=5.10`, `Requirements:` …).

### E2 · Double chapter and section numbering

* **Observed:** the Table of Contents and headings rendered `1. 1. Title`, and
  the sub-headings of Chapter 4 restarted at `1.` instead of `4.1`.
* **Root cause:** the writer numbered its own headings and the exporter added
  its own counter on top; sub-headings were never re-based on the chapter.
* **Prevention:** `_stripLeadingSectionNumber()` removes *every* leading number
  before the exporter numbers a title; `_numberSubheadings()` re-bases `h3`
  headings on the chapter (`4.1`, `4.2`, …). The registry collapses a residual
  `N. N.` prefix and rewrites a mis-based sub-heading prefix to the chapter
  number.
* **Guard check:** no `N. N.` sequence in `<h2>`/`<li>`; every numbered `<h3>`
  starts with its own chapter number.

### E3 · Unparsed Markdown tables containing math

* **Observed:** tables with inline LaTeX (`$...$`) or bold cells rendered as raw
  `| --- |` pipes, or appeared inside a black code block, instead of a real
  table.
* **Root cause:** a pipe inside inline math split the row, the delimiter row no
  longer matched the header width, and GFM refused to build a table; a fenced
  table stayed `<pre><code>`.
* **Prevention:** `ResearchExportService.normalizeTables()` repairs delimiter
  rows, merges blank-line-separated rows, un-fences table-only fences and keeps
  math/code pipes inside their cell; it runs before the LaTeX `$` stripping.
* **Guard check:** no paragraph may start with `|`, and no `<pre><code>` block
  may contain a table delimiter row.

### E4 · Missing Chapter 1 notation table

* **Observed:** Chapter 1 referenced the locked Notation & Dimensionality
  contract but the table itself was absent.
* **Root cause:** the writer was asked for the table but not guaranteed to
  produce it, and nothing re-inserted the compiled contract.
* **Prevention:** `FoundationsEngine.ensureCanonicalNotationTable()` inserts the
  deterministic `ResearchIR.notationTable()` below Section 1's introductory
  sentence, and `stripDuplicateNotationTables()` keeps exactly one copy.
* **Guard check:** when the document mentions the notation contract, a table
  whose header carries `Symbol`/`الرمز` must exist.

### E5 · LaTeX and symbol corruption

* **Observed:** `\frac{1}{2}` collapsed to `12`, Greek letters (`\theta`,
  `\gamma`) mutated into `0`/`Y`, complexity became `O!(T;p;k)`, and raw
  `aligned` / `$` tokens leaked into the prose.
* **Root cause:** successive regex passes deleted braces and backslashes without
  a canonical replacement map, and `&`/`\\` alignment markers survived.
* **Prevention:** `LatexCanonicalizer` + `_sanitizeMathSymbols()` replace macros
  longest-command-first; `ResearchText.stripRawLatexEnvironments()` removes
  environment markers, alignment ampersands and stray `$` outside code; the
  registry runs the same canonicalisation on text nodes before export.
* **Guard check:** no LaTeX command, `\begin{`/`\end{`, `aligned`, `O!(` or
  `$…$` pair may survive in prose (code blocks excluded).

### E6 · Missing simulation figures

* **Observed:** Pyodide-generated PNG charts (`fig_1`, `fig_2`, `fig_3`) were
  sometimes absent from Chapter 7 in the exported PDF.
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

* **Observed:** internal evidence ids (`[H17]`, `[H23]`) and pipeline
  meta-disclaimers (`10-pillar mathematical formalism`, `every simulation number
  is synthetic`, `theoretical—no empirical results are claimed`) reached the
  published report.
* **Root cause:** the audit appendix and the execution-status tags were written
  by the engines into the chapter bodies and no gate removed them.
* **Prevention:** `VerificationEditorService.sanitizeForPublication()` drops the
  integrity appendix, the execution-status tags and the AI/pipeline
  self-references; `ResearchText.stripExecutionDisclaimers()` removes them from
  prose and table cells. The registry removes any residual evidence id or leak
  sentence from text nodes.
* **Guard check:** no `[H<n>]`, `[Synthetic]`, `10-pillar`, `synthetic unless a
  real …`, `no empirical results are claimed`, `as an AI` or
  `لا توجد مصادر كافية` may remain.

---

## Section 2 — Anticipated future errors & strict prevention rules

### P1 · Complex math, tensor and stochastic notation overflow

Multi-index tensors (`\mathcal{X}`, `\times_n`, `\otimes`), jump processes
(`\Delta L_t`) and long multi-line equations must never be corrupted or clipped,
in KaTeX (luxury) and in the standard PDF alike.

* **Rule:** no raw structural macro (`\mathcal`, `\otimes`, `\times_`, `\sum_`,
  `\int_`, `\Delta L_`, `\mathbb{`) may reach the document; the stylesheet must
  allow breaking a long math run (`overflow-wrap: anywhere`).
* **Enforcement:** the canonicaliser maps the macros to Unicode
  (`\mathcal{X}` → `X`, `\otimes` → `⊗`, `\times` → `×`, `\sum` → `∑`,
  `\int` → `∫`, `\Delta` → `Δ`); the registry injects the overflow guard into
  the stylesheet and re-audits.

### P2 · Wide multi-column table overflow

Large parameter/benchmark tables must never overflow the page margin.

* **Rule:** the stylesheet must declare `table-layout: fixed`,
  `word-wrap: break-word` and `overflow-wrap`/`word-break` on `th`/`td`.
* **Enforcement:** `ResearchErrorRegistry` injects the fixed-layout table guard
  into every export stylesheet (standard and luxury) when it is missing, so
  cells wrap proportionally instead of pushing the table off the page.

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

---

## Enforcement matrix

| Rule | Code | Test |
| --- | --- | --- |
| E1 | `ResearchText.fenceUnfencedPython`, `ResearchExportService.splitChapters`, `_downgradeCodeHeadings` | `an un-fenced dependency line never becomes a phantom chapter` |
| E2 | `_stripLeadingSectionNumber`, `_numberSubheadings`, `_collapseDoubleNumbers` | `a title with two numbers yields one Table of Contents number` |
| E3 | `ResearchExportService.normalizeTables`, `_splitTableRow` | `keeps a pipe that belongs to inline math inside its cell` |
| E4 | `FoundationsEngine.ensureCanonicalNotationTable` | `is inserted right below the introductory sentence` |
| E5 | `LatexCanonicalizer`, `_sanitizeMathSymbols`, `ResearchText.stripRawLatexEnvironments` | `raw LaTeX environments and dollars are removed from prose` |
| E6 | `PdfExporter.registerEngineFigures`, `resolveFigureMarkers`, `enforceFigures` | `embeds the captured figures and keeps their captions` |
| E7 | `VerificationEditorService.sanitizeForPublication`, `ResearchText.stripExecutionDisclaimers` | `the publication gate drops the theoretical-protocol tags` |
| P1 | `_sanitizeTextNodes`, guard stylesheet injection | `complex tensor notation never reaches the document raw` |
| P2 | guard stylesheet injection | `wide benchmark tables carry the fixed-layout guard` |
| P3 | `_collapseBreaks`, `_dropEmptyChapters` | `blank pages are collapsed` |
| P4 | `_rectifyCitations` | `orphan citations are stripped and duplicates removed` |
| P5 | `enforceFigures`, `.chart-figure` CSS | `every figure keeps its caption directly beneath` |

## Change protocol

1. Add the new rule to the matching section above with the next free id
   (`E8`, `P6`, …) and the *Observed* / *Prevention* / *Guard check* triple.
2. Add the id to `ResearchErrorRegistry.rules` with the same title.
3. Implement the check in `ResearchErrorRegistry.audit()` and, when the fix is
   deterministic, the repair in `enforceDocument()` / `enforceFigures()`.
4. Add the regression case to `test/research_errors_registry_test.dart`; the
   suite fails if the document and the registry disagree on the id list.
