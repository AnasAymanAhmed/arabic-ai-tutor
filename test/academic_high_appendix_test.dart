import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/academic_high_appendix.dart';
import 'package:arabic_ai_tutor/services/research_audit.dart';
import 'package:arabic_ai_tutor/services/research_search_providers.dart';

void main() {
  test('appendix renders the exact protocol and the source-quality gate', () {
    final card = ResearchEvidenceCard(
      number: 1,
      title: 'Hierarchical state-space models',
      type: 'academic',
      authors: const ['A. Author'],
      year: DateTime.now().year - 1,
      venue: 'Journal of Forecasting',
      query: 'state space',
    );
    final appendix = const AcademicHighAppendix().build(
      topic: 'state space',
      cards: [card],
      queries: const ['state space'],
      isEnglish: true,
      sectionSix: '```python\nobserved=y\n```',
      protocolStats: const SearchProtocolStats(
        queryStats: [
          SearchQueryStat(query: 'state space', channel: 'Tavily', rawCount: 7),
        ],
        rawRecords: 7,
        deduplicatedRecords: 5,
        acceptedRecords: 3,
      ),
      sourceQuality: const SourceQualityAudit().audit([card]),
    );
    expect(appendix, contains('Exact executed protocol'));
    expect(appendix, contains('Tavily'));
    expect(appendix, contains('Source-quality gate'));
    expect(appendix, contains('Appendix C'));
  });
}
