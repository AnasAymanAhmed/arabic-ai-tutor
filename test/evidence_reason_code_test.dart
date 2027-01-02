/// Gate G4 — a theoretical run must say why.
///
/// The audited cover printed "Evidence level: Theoretical (no executed run)"
/// while the script header showed a misaligned harvest and the engine had eight
/// possible causes for the same line. The certificate now carries one reason
/// code and prints it next to the level, in both languages.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/evidence_level.dart';

void main() {
  test('each of the eight reason codes prints its own certificate line', () {
    const expectations = {
      EvidenceReasonCode.notRequested: 'NOT_REQUESTED',
      EvidenceReasonCode.pyodideUnavailable: 'PYODIDE_UNAVAILABLE',
      EvidenceReasonCode.webViewUnavailable: 'WEBVIEW_UNAVAILABLE',
      EvidenceReasonCode.timeout: 'TIMEOUT',
      EvidenceReasonCode.healExhausted: 'HEAL_EXHAUSTED',
      EvidenceReasonCode.lintBlocked: 'LINT_BLOCKED',
      EvidenceReasonCode.noAlignedData: 'NO_ALIGNED_DATA',
      EvidenceReasonCode.scriptMissing: 'SCRIPT_MISSING',
    };

    // The real report: a harvest F1 refused, so nothing could be executed.
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: true,
        unavailable: false,
        executed: false,
        lintPassed: true,
        scriptPresent: true,
        misalignedHarvest: true,
      ),
      EvidenceReasonCode.noAlignedData,
    );
    // The other causes are derived from the facts the engine records.
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: true,
        unavailable: true,
        executed: false,
        lintPassed: true,
        scriptPresent: true,
        misalignedHarvest: false,
        note: 'the headless WebView could not be mounted',
      ),
      EvidenceReasonCode.webViewUnavailable,
    );
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: true,
        unavailable: true,
        executed: false,
        lintPassed: true,
        scriptPresent: true,
        misalignedHarvest: false,
      ),
      EvidenceReasonCode.pyodideUnavailable,
    );
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: true,
        unavailable: false,
        executed: false,
        lintPassed: true,
        scriptPresent: true,
        misalignedHarvest: false,
        note: 'execution timed out after 45 s',
      ),
      EvidenceReasonCode.timeout,
    );
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: true,
        unavailable: false,
        executed: false,
        lintPassed: true,
        scriptPresent: true,
        misalignedHarvest: false,
        healAttempts: 3,
      ),
      EvidenceReasonCode.healExhausted,
    );
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: true,
        unavailable: false,
        executed: false,
        lintPassed: false,
        scriptPresent: true,
        misalignedHarvest: false,
      ),
      EvidenceReasonCode.lintBlocked,
    );
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: true,
        unavailable: false,
        executed: false,
        lintPassed: true,
        scriptPresent: false,
        misalignedHarvest: false,
      ),
      EvidenceReasonCode.scriptMissing,
    );
    expect(
      EvidenceCertificate.reasonFromFacts(
        hasRun: false,
        unavailable: false,
        executed: false,
        lintPassed: true,
        scriptPresent: false,
        misalignedHarvest: false,
      ),
      EvidenceReasonCode.notRequested,
    );

    // Every code prints next to the level, in both languages.
    for (final entry in expectations.entries) {
      final certificate = EvidenceCertificate(
        level: EvidenceLevel.theoretical,
        reasonCode: entry.key,
      );
      expect(
        certificate.line(isEnglish: true),
        'Evidence level: Theoretical (no executed run) — reason: ${entry.value}',
      );
      expect(
        certificate.line(isEnglish: false),
        contains('مستوى الدليل: نظري'),
      );
      expect(certificate.line(isEnglish: false), contains('— السبب: ${entry.value}'));
      expect(certificate.toJson()['reasonCode'], entry.value);
    }
    // A runtime certificate carries no reason code at all.
    const runtime = EvidenceCertificate(level: EvidenceLevel.runtimeVerified);
    expect(runtime.line(isEnglish: true), 'Evidence level: Runtime Verified '
        '(SEED = 42, Pyodide)');
  });
}
