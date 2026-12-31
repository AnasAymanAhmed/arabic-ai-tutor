import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/academic_high_appendix.dart';
import 'package:arabic_ai_tutor/services/research_search_providers.dart';

void main() {
  test('appendix renders the exact protocol without any internal audit log', () {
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
      protocolStats: const SearchProtocolStats(
        queryStats: [
          SearchQueryStat(query: 'state space', channel: 'Tavily', rawCount: 7),
        ],
        rawRecords: 7,
        deduplicatedRecords: 5,
        acceptedRecords: 3,
      ),
    );
    expect(appendix, contains('Exact executed protocol'));
    expect(appendix, contains('Tavily'));
    expect(appendix, contains('Appendix A'));
    expect(appendix, contains('Appendix B'));
    // The published report carries no internal verification appendix.
    expect(appendix, isNot(contains('Appendix C')));
    expect(appendix, isNot(contains('الملحق ج')));
    expect(appendix, isNot(contains('Granular audit warnings')));
  });
}
