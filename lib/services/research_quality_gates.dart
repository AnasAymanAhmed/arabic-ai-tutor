import '../models/research_evidence_drawer.dart';
import 'citation_attribution_auditor.dart';
import 'cross_chapter_redundancy_auditor.dart';
import 'notation_contract_enforcer.dart';

/// The three deterministic guards of Engine 3, reported together so Appendix C
/// can print one honest row per guard.
class ResearchQualityGateReport {
  const ResearchQualityGateReport({
    this.attribution = const AttributionReport(),
    this.notation = const NotationReport(),
    this.redundancy = const RedundancyReport(),
  });

  final AttributionReport attribution;
  final NotationReport notation;
  final RedundancyReport redundancy;

  bool get allPassed =>
      attribution.passes && notation.passes && redundancy.passes;

  /// One trace line per guard, so the live mission card shows them by name.
  List<String> progressLines({required bool isEnglish}) => [
    isEnglish
        ? '🔗 Semantic attribution: ${attribution.summary(isEnglish: true)}.'
        : '🔗 الإسناد الدلالي: ${attribution.summary(isEnglish: false)}.',
    isEnglish
        ? '🧮 Notation contract: ${notation.summary(isEnglish: true)}.'
        : '🧮 عقد الرموز: ${notation.summary(isEnglish: false)}.',
    isEnglish
        ? '♻️ Cross-chapter redundancy: '
              '${redundancy.summary(isEnglish: true)}.'
        : '♻️ التكرار بين الفصول: '
              '${redundancy.summary(isEnglish: false)}.',
  ];

  /// Bullets appended under Appendix C's table: only the items that need an
  /// author decision, never the whole audit log.
  String detailsMarkdown({required bool isEnglish}) {
    final lines = <String>[
      ...attribution.detailLines(isEnglish: isEnglish),
      ...notation.detailLines(isEnglish: isEnglish),
      ...redundancy.detailLines(isEnglish: isEnglish),
    ];
    if (lines.isEmpty) return '';
    return [
      isEnglish
          ? '### Deterministic quality-gate details'
          : '### تفاصيل بوابات الجودة الحتمية',
      for (final line in lines) '- $line',
    ].join('\n');
  }
}

/// Runs the three zero-LLM quality gates over the finished chapters.
///
/// The gates only rewrite text they can prove is wrong (an unsupported
/// citation, a duplicated paragraph); the notation audit reports without
/// editing, because a symbol rename is an author decision.
class ResearchQualityGates {
  const ResearchQualityGates();

  ({Map<int, String> chapters, ResearchQualityGateReport report}) run({
    required Map<int, String> chapters,
    required List<ResearchEvidenceCard> cards,
    required Map<String, String> symbols,
    required bool isEnglish,
  }) {
    final attribution = const CitationAttributionAuditor().audit(
      chapters: chapters,
      cards: cards,
      isEnglish: isEnglish,
    );
    final redundancy = const CrossChapterRedundancyAuditor().repair(
      chapters: attribution.chapters,
      isEnglish: isEnglish,
    );
    final notation = const NotationContractEnforcer().run(
      text: [
        for (final index in redundancy.chapters.keys.toList()..sort())
          redundancy.chapters[index] ?? '',
      ].join('\n\n'),
      symbols: symbols,
    );
    return (
      chapters: redundancy.chapters,
      report: ResearchQualityGateReport(
        attribution: attribution.report,
        notation: notation,
        redundancy: redundancy.report,
      ),
    );
  }
}
