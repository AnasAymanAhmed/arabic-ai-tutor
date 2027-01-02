import 'dart:io';
import 'dart:typed_data';

import 'package:arabic_ai_tutor/services/research_character_audit.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rule Q11 against the fonts that are actually bundled in `assets/fonts/`.
void main() {
  final cairo = FontCoverage.parse(
    'ZakerlyText',
    Uint8List.fromList(File('assets/fonts/Cairo-Regular.ttf').readAsBytesSync()),
  );
  final math = FontCoverage.parse(
    'NotoSansMath',
    Uint8List.fromList(
      File('assets/fonts/NotoSansMath-Regular.ttf').readAsBytesSync(),
    ),
  );

  test('the cmap of both bundled fonts is parsed', () {
    expect(cairo.isEmpty, isFalse);
    expect(math.isEmpty, isFalse);
  });

  test('the body font covers latin, latin-extended, greek and punctuation', () {
    for (final rune in 'AaZz0123456789 .,;:!?()[]{}<>=+-*/%'.runes) {
      expect(cairo.covers(rune), isTrue, reason: 'U+${rune.toRadixString(16)}');
    }
    for (final rune in 'éèêüçñÉÜÇÑßøåæö'.runes) {
      expect(cairo.covers(rune), isTrue, reason: 'latin extended ${rune.toRadixString(16)}');
    }
    expect(cairo.covers(0x2019), isTrue);
    expect(cairo.covers(0x2013), isTrue);
    expect(cairo.covers(0x2026), isTrue);
    for (final rune in 'ابتثجحخدذرزسشصضطظعغفقكلمنهوي'.runes) {
      expect(cairo.covers(rune), isTrue, reason: 'arabic ${rune.toRadixString(16)}');
    }
  });

  test('Cairo has no Greek: a Greek run must live in a math span', () {
    expect(cairo.covers(0x3B8), isFalse);
    expect(
      ResearchCharacterAudit.audit('θ', fonts: [cairo]).uncovered,
      contains(0x3B8),
    );
    expect(
      ResearchCharacterAudit.audit('θ', fonts: [cairo, math]).isClean,
      isTrue,
    );
  });

  test('the math font covers the symbols the reports typeset', () {
    for (final rune in 'αβγθλμσφΔΣ∇∑√∞≤≥≈∈ℝ→∂∫'.runes) {
      expect(math.covers(rune), isTrue, reason: 'U+${rune.toRadixString(16)}');
    }
  });

  test('an emoji is uncovered, and the repair chain strips it', () {
    const text = 'a \u{1F600} b';
    final report = ResearchCharacterAudit.audit(text, fonts: [cairo, math]);
    expect(report.uncovered, contains(0x1F600));

    final repaired = ResearchCharacterAudit.repair(text, fonts: [cairo, math]);
    expect(repaired.text, 'a  b');
    expect(repaired.report.stripped, contains(0x1F600));
    expect(
      ResearchCharacterAudit.audit(repaired.text, fonts: [cairo, math]).isClean,
      isTrue,
    );
  });

  test('safe equivalents are mapped instead of stripped', () {
    final repaired = ResearchCharacterAudit.repair(
      'a\u2212b\u2018c\u2019\u2013d\u00a0e\u2026',
      fonts: [FontCoverage.explicit('ZakerlyText', {for (var c = 32; c < 127; c++) c})],
    );
    expect(repaired.text, "a-b'c'-d e...");
    expect(repaired.report.repaired, isNotEmpty);
    expect(repaired.report.stripped, isEmpty);
  });

  test('invisible characters vanish and are not reported as violations', () {
    final repaired = ResearchCharacterAudit.repair(
      'a\u200bb\u00adc',
      fonts: [cairo],
    );
    expect(repaired.text, 'abc');
    expect(repaired.report.uncovered, isEmpty);
  });

  test('no font registered means no false violation', () {
    expect(
      ResearchCharacterAudit.audit('anything \u{1F600}', fonts: const []).isClean,
      isTrue,
    );
  });

  test('an empty or broken payload degrades quietly', () {
    final broken = FontCoverage.parse('Broken', Uint8List.fromList([1, 2, 3]));
    expect(broken.isEmpty, isTrue);
    expect(broken.covers(0x41), isFalse);
    final report = ResearchCharacterAudit.audit('A', fonts: [broken]);
    expect(report.isClean, isTrue);
  });
}
