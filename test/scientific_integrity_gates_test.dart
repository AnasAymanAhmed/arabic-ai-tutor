import 'package:arabic_ai_tutor/models/evidence_level.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/models/source_reconciliation.dart';
import 'package:arabic_ai_tutor/services/academic_high_appendix.dart';
import 'package:arabic_ai_tutor/services/claim_evidence_ledger.dart';
import 'package:arabic_ai_tutor/services/doi_resolver.dart';
import 'package:arabic_ai_tutor/services/engines/experiments_engine.dart';
import 'package:arabic_ai_tutor/services/research_error_registry.dart';
import 'package:arabic_ai_tutor/services/research_fulltext_harvester.dart';
import 'package:arabic_ai_tutor/services/semantic_citation_auditor.dart';
import 'package:arabic_ai_tutor/services/synthetic_number_labeller.dart';
import 'package:arabic_ai_tutor/services/verification_editor_service.dart';
import 'package:arabic_ai_tutor/utils/research_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// A verifier with fixed verdicts: `true` exists, `false` 404, `null` unknown
/// (timeout / transport error).
class _FakeDoiVerifier implements DoiVerifier {
  _FakeDoiVerifier(this.verdicts);

  final Map<String, bool?> verdicts;

  @override
  Future<bool?> exists(String doi) async =>
      verdicts[DoiResolver.normalise(doi)];
}

/// One focused case per scientific-integrity gate.
///
/// The gates are deterministic Dart checks: they must decide without a model.

HarvestedDocument _worldBankGdpDocument() => HarvestedDocument(
  channel: 'worldbank',
  source: 'World Bank Open Data · NY.GDP.MKTP.KD.ZG',
  title: 'GDP growth (annual %)',
  text: 'Official World Bank indicator NY.GDP.MKTP.KD.ZG — '
      'GDP growth (annual %).\n'
      '${[
    for (var index = 0; index < 14; index++)
      'World (${2010 + index}): ${(1.5 + index * 0.1).toStringAsFixed(3)}',
  ].join('\n')}',
);

HarvestedDocument _openMeteoSolarDocument() => HarvestedDocument(
  channel: 'open-meteo',
  source: 'Open-Meteo reanalysis · Cairo',
  title: 'Hourly solar, wind and climate time-series — Cairo',
  text: 'Real hourly reanalysis data (ERA5) for Cairo.\n'
      '${[
    for (var index = 0; index < 14; index++)
      '2025-01-${(index + 1).toString().padLeft(2, '0')} — '
          'mean T ${(20.0 + index * 0.3).toStringAsFixed(1)} °C '
          '(min 14.0 / max 28.0), shortwave radiation 5.12 kWh/m², '
          'mean wind 3.4 m/s, precipitation 0.0 mm',
  ].join('\n')}',
);

void main() {
  group('F1 · dataset alignment auditor', () {
    test('a GDP harvest never becomes the energy study real dataset', () {
      const topic = 'Short-horizon microgrid energy load forecasting';
      final refused = ExperimentDataSource.fromDocuments([
        _worldBankGdpDocument(),
      ], topic: topic);

      expect(refused.data, isNotNull);
      expect(refused.data!.real, isFalse);
      expect(refused.data!.dataAligned, isFalse);
      expect(refused.data!.label, contains('misaligned harvest'));
      expect(refused.data!.label, contains('GDP growth'));

      expect(refused.violations, hasLength(1));
      final violation = refused.violations.single;
      expect(violation.indicator, contains('GDP growth'));
      expect(
        violation.topicTerms,
        containsAll(['microgrid', 'energy', 'load', 'forecast']),
      );
      expect(violation.deniedTerm, 'gdp');
      expect(violation.summary, contains('GDP growth'));

      final aligned = ExperimentDataSource.fromDocuments([
        _openMeteoSolarDocument(),
      ], topic: 'Solar irradiance forecasting for a microgrid');

      expect(aligned.violations, isEmpty);
      expect(aligned.data, isNotNull);
      expect(aligned.data!.real, isTrue);
      expect(aligned.data!.dataAligned, isTrue);
      expect(aligned.data!.points, greaterThanOrEqualTo(12));
    });
  });

  group('F2 · evidence certificate', () {
    /// The smallest document that declares a certificate and one claim.
    String document(EvidenceLevel level, String claim) =>
        '<!doctype html><html><head><title>Zakerly Report</title></head>'
        '<body><h2>6. Experiments</h2>'
        '<p>${level.line(isEnglish: true)}</p><p>$claim</p></body></html>';

    test('the certificate bounds every claim the report may print', () {
      EvidenceLevel levelOf({
        bool hasRun = true,
        bool unavailable = false,
        bool executed = true,
        bool dataAligned = false,
        bool lintPassed = true,
      }) => EvidenceCertificate.fromFacts(
        hasRun: hasRun,
        unavailable: unavailable,
        executed: executed,
        dataAligned: dataAligned,
        lintPassed: lintPassed,
      ).level;

      expect(levelOf(hasRun: false), EvidenceLevel.theoretical);
      expect(levelOf(unavailable: true, executed: false), EvidenceLevel.theoretical);
      expect(levelOf(executed: false), EvidenceLevel.staticallyVerified);
      expect(levelOf(executed: false, lintPassed: false), EvidenceLevel.theoretical);
      expect(levelOf(), EvidenceLevel.runtimeVerified);
      expect(levelOf(dataAligned: true), EvidenceLevel.empiricallyValidated);

      const claim =
          'The structural model is empirically validated on the held-out '
          'window.';

      final theoretical = document(EvidenceLevel.theoretical, claim);
      expect(
        ResearchErrorRegistry.audit(theoretical).failedRuleIds,
        contains('Q38'),
        reason: 'a theoretical report may not claim empirical validation',
      );
      final softened = ResearchErrorRegistry.enforceDocument(
        theoretical,
      ).html.toLowerCase();
      expect(softened, isNot(contains('empirically validated')));
      expect(softened, contains('proposed as a design hypothesis'));
      expect(
        ResearchErrorRegistry.audit(softened).failedRuleIds,
        isNot(contains('Q38')),
      );

      final empirical = ResearchErrorRegistry.enforceDocument(
        document(EvidenceLevel.empiricallyValidated, claim),
      ).html;
      expect(empirical, contains('empirically validated'));
      expect(
        ResearchErrorRegistry.audit(empirical).failedRuleIds,
        isNot(contains('Q38')),
      );
    });
  });

  group('F3 · DOI existence verification', () {
    const document = '''
# 6. Experiments

The forecast improves on the baseline [1] and the calibration holds [2]. The
nowcast follows the measured irradiance [3].

## References & Verified Sources

[1] Smith, J. (2020). Load forecasting with LSTMs. *Energy Journal*. https://doi.org/10.1000/real.1

[2] Doe, A. (2021). GDP growth and energy demand. *Macro Letters*. https://doi.org/10.1000/missing.2

[3] Roe, B. (2019). Solar irradiance nowcasting. *Solar Energy*. https://doi.org/10.1000/real.3
''';

    test('a 404 reference is dropped and its citations remapped', () async {
      final pruned = await DoiReferencePruner(
        verifier: _FakeDoiVerifier({
          '10.1000/real.1': true,
          '10.1000/missing.2': false,
          '10.1000/real.3': true,
        }),
      ).prune(document, isEnglish: true);

      expect(pruned.report.checked, 3);
      expect(pruned.report.missing, 1);
      expect(pruned.report.dropped, contains('10.1000/missing.2'));
      expect(pruned.report.remap, {3: 2});

      expect(pruned.text, isNot(contains('10.1000/missing.2')));
      // The surviving bibliography is contiguous 1..2 and the third claim now
      // points at entry 2.
      expect(pruned.text, contains('[1] Smith'));
      expect(pruned.text, contains('[2] Roe'));
      expect(pruned.text, isNot(contains('[3] Roe')));
      expect(pruned.text, contains('follows the measured irradiance [2]'));
      expect(pruned.text, contains('the calibration holds.'));

      // Fail-open: a timeout keeps the reference and reports it as unverified.
      final timedOut = await DoiReferencePruner(
        verifier: _FakeDoiVerifier({
          '10.1000/real.1': true,
          '10.1000/missing.2': null,
          '10.1000/real.3': true,
        }),
      ).prune(document, isEnglish: true);
      expect(timedOut.report.missing, 0);
      expect(timedOut.report.unverified, 1);
      expect(timedOut.text, document);
    });
  });

  group('F4 · verdicts recomputed in Dart', () {
    test('a printed CONFIRMED never overrides the numbers', () {
      const engine = ExperimentsEngine();

      final lied = engine.recomputeVerdicts({
        'hypotheses': [
          {
            'id': 'H1',
            'test': 'wilcoxon',
            'statistic': 3.5,
            'p_value': 0.4,
            'effect_size': 0.22,
            'alpha': 0.05,
            'decision': 'CONFIRMED',
            'statement': 'the proposed model lowers the RMSE',
          },
        ],
      });
      expect(lied.verdicts['H1'], 'FALSIFIED');
      expect(lied.rows.single.decision, VerdictDecision.falsified);
      expect(lied.violations, hasLength(1));
      expect(lied.violations.single, contains('CONFIRMED'));
      expect(lied.violations.single, contains('FALSIFIED'));

      final incomplete = engine.recomputeVerdicts({
        'hypotheses': [
          {
            'id': 'H2',
            'test': 'wilcoxon',
            'statistic': 1.0,
            'effect_size': 0.4,
            'alpha': 0.05,
            'verdict': 'CONFIRMED',
          },
        ],
      });
      expect(incomplete.verdicts['H2'], 'UNVERIFIED');
      expect(incomplete.rows.single.decision, VerdictDecision.undetermined);
      expect(incomplete.verdicts['H2'], isNot('CONFIRMED'));

      final honest = engine.recomputeVerdicts({
        'hypotheses': [
          {
            'id': 'H3',
            'test': 'wilcoxon',
            'p_value': 0.01,
            'effect_size': 0.25,
            'alpha': 0.05,
            'decision': 'CONFIRMED',
          },
        ],
      });
      expect(honest.verdicts['H3'], 'CONFIRMED');
      expect(honest.violations, isEmpty);
    });
  });

  group('F5 · synthetic numbers labelled by code', () {
    const chapter = '''
## 7. Executed Results

| Metric | Value |
| --- | ---: |
| RMSE | 0.1234 |
| MAE | 0.0987 |

The proposed model improves the RMSE by 12% over the strongest baseline.

```python
print('RMSE: 0.1234')
```
''';

    test('a synthetic run marks every numeric row and keeps the marker', () {
      final synthetic = SyntheticNumberLabeller.label(
        chapter,
        isSynthetic: true,
      );
      expect(synthetic, contains('| RMSE | 0.1234 [Synthetic] |'));
      expect(synthetic, contains('| MAE | 0.0987 [Synthetic] |'));
      expect(synthetic, contains('improves the RMSE by 12% [Synthetic]'));
      // The header row, the separator row and the fenced code stay clean.
      expect(synthetic, contains('| Metric | Value |'));
      expect(synthetic, contains('| --- | ---: |'));
      expect(synthetic, contains("print('RMSE: 0.1234')"));
      // Never twice.
      expect(
        SyntheticNumberLabeller.label(synthetic, isSynthetic: true),
        synthetic,
      );
      // A real aligned run carries no marker at all.
      final real = SyntheticNumberLabeller.label(chapter, isSynthetic: false);
      expect(real, chapter);
      expect(real, isNot(contains(SyntheticNumberLabeller.marker)));
      // The marker survives the publication sanitiser.
      final sanitized = VerificationEditorService().sanitizeForPublication(
        synthetic,
        isEnglish: true,
      );
      expect(sanitized, contains('0.1234 [Synthetic]'));
      // A stray tag in prose is still an internal leak.
      expect(
        ResearchText.hasStraySyntheticTag('tagged [Synthetic] here'),
        isTrue,
      );
      expect(
        ResearchText.hasStraySyntheticTag('| RMSE | 0.1 [Synthetic] |'),
        isFalse,
      );
    });
  });

  group('F6 · deterministic semantic citation audit', () {
    test('a GDP reference cannot carry an irradiance claim', () {
      const chapter = '''
## 3. Data and Evidence

The solar irradiance nowcasting pipeline reproduces the measured irradiance series [2].

The solar irradiance forecast improves the energy yield by 9% [1].
''';
      final result = const SemanticCitationAuditor().audit(
        chapter,
        references: const [
          CitationReference(number: 1, title: 'GDP growth (annual %)'),
          CitationReference(
            number: 2,
            title: 'Solar irradiance nowcasting for PV plants',
          ),
          CitationReference(number: 3, title: 'Grid tariff regulation review'),
        ],
      );

      // The matching pair keeps its marker, the mismatched one loses it.
      expect(result.text, contains('irradiance series [2]'));
      expect(result.text, isNot(contains('energy yield by 9% [1]')));
      expect(result.text, contains('energy yield by 9%.'));

      expect(result.report.citationsChecked, 2);
      expect(result.report.unsupported, hasLength(1));
      expect(result.report.unsupported.single.reference, 1);
      expect(result.report.unsupported.single.score, 0);
      expect(result.report.supportedNumbers, contains(2));
      // The reverse direction: a reference no sentence cites.
      expect(result.report.neverCited, contains(3));
    });
  });

  group('F7 · source count reconciliation', () {
    List<ResearchEvidenceCard> cards(int count) => [
      for (var index = 1; index <= count; index++)
        ResearchEvidenceCard(
          number: index,
          title: 'Solar irradiance nowcasting study $index',
          uri: 'https://doi.org/10.1000/source$index',
          authors: ['Author $index'],
          year: 2020,
          type: 'academic',
        ),
    ];

    test('the ledger states harvested/accepted/cited, list stays 1..k', () {
      final accepted = cards(12);
      final cited = {for (var index = 1; index <= 8; index++) index};
      final reconciliation = SourceReconciliation.from(
        harvested: 20,
        accepted: accepted.length,
        citedNumbers: cited,
      );
      expect(reconciliation.isConsistent, isTrue);
      expect(reconciliation.counts(), 'harvested 20 · accepted 12 · cited 8');

      final appendix = const AcademicHighAppendix().build(
        topic: 'Solar irradiance nowcasting',
        cards: accepted,
        queries: const ['solar irradiance nowcasting'],
        isEnglish: true,
        reconciliation: reconciliation,
      );
      expect(appendix, contains('harvested 20 · accepted 12 · cited 8'));

      final body = StringBuffer('# 3. Data\n\n');
      for (final number in cited) {
        body.writeln('The record follows series [$number].\n');
      }
      final document = ResearchEvidenceDrawer(accepted).appendReferences(
        '$body',
        onlyNumbers: cited,
        stripExisting: false,
      );

      // Exactly the eight cited entries, contiguous 1..8.
      for (var number = 1; number <= 8; number++) {
        expect(document, contains('[$number]'));
      }
      expect(document, isNot(contains('[9]')));
      expect(
        RegExp(r'^\[\d+\]', multiLine: true).allMatches(document).length,
        8,
      );

      // A citation of a source that is not in the accepted set fails.
      final broken = SourceReconciliation.from(
        harvested: 20,
        accepted: 12,
        citedNumbers: {1, 2, 13},
      );
      expect(broken.isConsistent, isFalse);
      expect(broken.failure(isEnglish: true), contains('13'));
    });
  });

  group('F8 · claim / evidence ledger', () {
    test('an unbound numeric claim is marked, a bound one is not', () {
      const engine = ClaimEvidenceLedger();
      const chapter = '''
## 6. Results

The model reduces error by 12%.

| Metric | Value |
| --- | ---: |
| RMSE | 0.1234 |
''';

      final unbound = engine.audit(
        chapter,
        isEnglish: true,
        theoretical: false,
      );
      expect(
        unbound.text,
        contains('reduces error by 12% (modelled estimate).'),
      );
      expect(unbound.report.repaired, 1);
      expect(unbound.report.failures, hasLength(1));
      expect(unbound.report.failures.single.binding, ClaimBinding.none);
      expect(unbound.report.failures.single.claim, contains('reduces error'));

      // The same sentence bound to the executed metric keeps no marker.
      final bound = engine.audit(
        chapter,
        isEnglish: true,
        theoretical: false,
        runtimeNumbers: const {'12'},
      );
      expect(bound.text, contains('reduces error by 12%.'));
      expect(bound.text, isNot(contains('(modelled estimate)')));
      expect(bound.report.repaired, 0);
      expect(bound.report.failures, isEmpty);
      expect(bound.report.boundCount, 1);

      // A theoretical certificate uses its own marker.
      final theoretical = engine.audit(
        chapter,
        isEnglish: true,
        theoretical: true,
      );
      expect(
        theoretical.text,
        contains('reduces error by 12% (theoretical, not executed).'),
      );
      expect(theoretical.text, isNot(contains('(modelled estimate)')));
    });
  });
}
