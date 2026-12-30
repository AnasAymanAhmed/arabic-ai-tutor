import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:flutter_test/flutter_test.dart';

ResearchEvidenceCard _card({
  required int number,
  required String title,
  String? uri,
  String type = 'academic',
  List<String> authors = const ['A. Author'],
  int? year = 2021,
}) => ResearchEvidenceCard(
  number: number,
  title: title,
  type: type,
  authors: authors,
  year: year,
  uri: uri,
);

void main() {
  test('keeps Arabic-language academic sources in an English bibliography', () {
    final drawer = ResearchEvidenceDrawer([
      _card(
        number: 1,
        title: 'نماذج فضاء الحالة الموسمية',
        authors: const ['الزمني'],
        uri: 'https://doi.org/10.1000/arabic-paper',
      ),
      _card(
        number: 2,
        title: 'State space models',
        authors: const ['Smith'],
        uri: 'https://doi.org/10.1000/english-paper',
      ),
    ]);

    final bibliography = drawer.bibliographyFor(isEnglish: true);
    expect(bibliography, contains('doi.org/10.1000/arabic-paper'));
    expect(bibliography, contains('doi.org/10.1000/english-paper'));
    expect(bibliography, startsWith('## References & Verified Sources'));
  });

  test('falls back to every curated card when the host filter empties', () {
    final drawer = ResearchEvidenceDrawer([
      _card(
        number: 1,
        title: 'Wiki page',
        type: 'web',
        uri: 'https://en.wikipedia.org/wiki/state_space',
      ),
    ]);

    expect(
      drawer.bibliographyFor(isEnglish: true),
      contains('wikipedia.org/wiki/state_space'),
    );
  });

  test('strips a model-written bibliography but keeps the appendices', () {
    const text = '''
# Report

## 1. Body
Text.

## References
[1] Draft reference. https://doi.org/10.1000/draft

## Appendix A — Search protocol
Protocol content.

## Appendix C — Reproducibility checklist
Checklist content.
''';
    final drawer = ResearchEvidenceDrawer([
      _card(number: 1, title: 'Paper', uri: 'https://doi.org/10.1000/paper'),
    ]);

    final stripped = drawer.stripReferences(text);
    expect(stripped, isNot(contains('Draft reference')));
    expect(stripped, contains('Appendix A'));
    expect(stripped, contains('Appendix C'));
  });

  test('pins the bibliography after Appendix C', () {
    const text = '''
# Report

## 1. Body
Text.

## Appendix A — Search protocol
A.

## Appendix C — Reproducibility checklist
C.
''';
    final drawer = ResearchEvidenceDrawer([
      _card(number: 1, title: 'Paper', uri: 'https://doi.org/10.1000/paper'),
    ]);

    final result = drawer.appendReferences(text, stripExisting: false);
    expect(result.indexOf('Appendix C'), greaterThan(-1));
    expect(result.indexOf('References'), greaterThan(result.indexOf('Appendix C')));
  });

  test('a prose line starting with References is not a heading', () {
    const text = '''
References to prior work are listed in the body.

## Appendix A — Search protocol
A.
''';
    final drawer = ResearchEvidenceDrawer([
      _card(number: 1, title: 'Paper', uri: 'https://doi.org/10.1000/paper'),
    ]);

    expect(drawer.stripReferences(text), contains('References to prior work'));
  });
}
