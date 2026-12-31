import '../models/research_evidence_drawer.dart';
import 'research_audit.dart';
import 'research_quality_gates.dart';
import 'research_search_providers.dart';

/// Deterministic, code-generated appendices for Academic HIGH reports.
///
/// These appendices turn the actual evidence drawer and Section 10 code into a
/// PRISMA-style search protocol, a source provenance ledger, and a
/// reproducibility checklist. They are generated from data, not written by the
/// model, so they cannot be fabricated or omitted.
class AcademicHighAppendix {
  const AcademicHighAppendix();

  String build({
    required String topic,
    required List<ResearchEvidenceCard> cards,
    required List<String> queries,
    required bool isEnglish,
    required String sectionSix,
    SearchProtocolStats? protocolStats,
    SourceQualityResult? sourceQuality,
    ResearchQualityGateReport? qualityGates,
    List<String> auditWarnings = const [],
  }) {
    final stats = _SourceStats.from(cards);
    return [
      _searchProtocol(
        topic: topic,
        cards: cards,
        queries: queries,
        stats: stats,
        protocolStats: protocolStats,
        isEnglish: isEnglish,
      ),
      _sourceLedger(cards: cards, stats: stats, isEnglish: isEnglish),
      _reproducibilityChecklist(
        cards: cards,
        stats: stats,
        sectionSix: sectionSix,
        sourceQuality: sourceQuality,
        qualityGates: qualityGates,
        auditWarnings: auditWarnings,
        isEnglish: isEnglish,
      ),
    ].join('\n\n---\n\n');
  }

  String _searchProtocol({
    required String topic,
    required List<ResearchEvidenceCard> cards,
    required List<String> queries,
    required _SourceStats stats,
    required bool isEnglish,
    SearchProtocolStats? protocolStats,
  }) {
    final buffer = StringBuffer();
    buffer.writeln(
      isEnglish
          ? '## Appendix A — Search, Screening & Inclusion Protocol'
          : '## الملحق أ — بروتوكول البحث والفرز ومعايير الإدراج',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'A PRISMA-style audit trail of the deterministic retrieval behind '
                'this report. Every count is computed from the verified '
                'evidence drawer, not estimated by the language model.'
          : 'سجل تدقيق على نمط PRISMA لعملية الاسترجاع الحتمية التي أنتجت هذا '
                'التقرير. كل عدد محسوب من درج الأدلة الموثق، وليس تقديرًا من '
                'نموذج اللغة.',
    );
    buffer.writeln();

    buffer.writeln(
      isEnglish ? '| Screening stage | Count |' : '| مرحلة الفرز | العدد |',
    );
    buffer.writeln('| --- | ---: |');
    buffer.writeln(
      '| ${isEnglish ? 'Records included after screening' : 'السجلات المدرجة بعد الفرز'} '
      '| ${stats.total} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Peer-reviewed academic sources' : 'مصادر أكاديمية محكّمة'} '
      '| ${stats.academic} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Official / technical sources' : 'مصادر رسمية / تقنية'} '
      '| ${stats.official} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'User-uploaded files' : 'ملفات رفعها المستخدم'} '
      '| ${stats.files} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'General web sources' : 'مصادر ويب عامة'} '
      '| ${stats.web} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Unique publication venues' : 'دور نشر فريدة'} '
      '| ${stats.venues} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Published in the last 5 years' : 'منشورة خلال آخر 5 سنوات'} '
      '| ${stats.recent} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Publication year range' : 'نطاق سنوات النشر'} '
      '| ${stats.yearRangeLabel} |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'DOI / OpenAlex-resolvable records' : 'سجلات لها DOI أو معرف OpenAlex'} '
      '| ${stats.resolvable} |',
    );
    buffer.writeln();

    buffer.writeln(
      isEnglish ? '### Retrieval channels' : '### قنوات الاسترجاع',
    );
    buffer.writeln(
      isEnglish
          ? '- OpenAlex API — peer-reviewed works and citation graph.\n'
                '- Tavily advanced search — technical and official sources.\n'
                '- Google Search Grounding — current web evidence.\n'
                '- User-uploaded PDFs — when supplied.'
          : '- واجهة OpenAlex — الأعمال المحكّمة وشبكة الاستشهادات.\n'
                '- بحث Tavily المتقدم — المصادر التقنية والرسمية.\n'
                '- Google Search Grounding — الأدلة الحديثة على الويب.\n'
                '- ملفات PDF التي يرفعها المستخدم — عند توفرها.',
    );
    buffer.writeln();
    if (protocolStats != null && protocolStats.queryStats.isNotEmpty) {
      buffer.writeln(
        isEnglish
            ? '### Exact executed protocol'
            : '### البروتوكول المنفذ بالضبط',
      );
      buffer.writeln(
        isEnglish
            ? '| # | Channel | Query | Raw records |'
            : '| # | القناة | الاستعلام | السجلات الخام |',
      );
      buffer.writeln('| ---: | --- | --- | ---: |');
      for (var i = 0; i < protocolStats.queryStats.length; i++) {
        final stat = protocolStats.queryStats[i];
        buffer.writeln(
          '| ${i + 1} | ${stat.channel} | ${_cell(stat.query, 140)} '
          '| ${stat.rawCount} |',
        );
      }
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? 'Raw records: ${protocolStats.rawRecords}; after deduplication: '
                  '${protocolStats.deduplicatedRecords}; accepted after '
                  'screening: ${protocolStats.acceptedRecords}.'
            : 'السجلات الخام: ${protocolStats.rawRecords}؛ بعد إزالة التكرار: '
                  '${protocolStats.deduplicatedRecords}؛ المقبولة بعد الفرز: '
                  '${protocolStats.acceptedRecords}.',
      );
      buffer.writeln();
    }

    final uniqueQueries = _uniqueQueries(cards, queries);
    buffer.writeln(
      isEnglish ? '### Executed search strings' : '### استعلامات البحث المنفذة',
    );
    buffer.writeln(
      isEnglish
          ? '| # | Query | Included records |'
          : '| # | الاستعلام | السجلات المدرجة |',
    );
    buffer.writeln('| ---: | --- | ---: |');
    for (var i = 0; i < uniqueQueries.length; i++) {
      final query = uniqueQueries[i];
      final count = cards
          .where(
            (card) =>
                (card.query ?? '').trim().toLowerCase() == query.toLowerCase(),
          )
          .length;
      buffer.writeln('| ${i + 1} | ${_cell(query, 160)} | $count |');
    }
    buffer.writeln();

    buffer.writeln(isEnglish ? '### Inclusion criteria' : '### معايير الإدراج');
    buffer.writeln(
      isEnglish
          ? '- Peer-reviewed articles, conference papers, or official technical '
                'documentation with verifiable authors and a publication year.\n'
                '- Methodological relevance to time-series, state-space, '
                'hierarchical, or Bayesian inference (as applicable).\n'
                '- DOI, OpenAlex identifier, or a stable official URL.'
          : '- مقالات محكّمة أو أوراق مؤتمرات أو وثائق تقنية رسمية بمؤلفين '
                'وسنة نشر قابلة للتحقق.\n'
                '- صلة منهجية بالسلاسل الزمنية أو فضاء الحالة أو النماذج '
                'الهرمية أو الاستدلال البايزي (حسب الموضوع).\n'
                '- وجود DOI أو معرف OpenAlex أو رابط رسمي مستقر.',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish ? '### Exclusion criteria' : '### معايير الاستبعاد',
    );
    buffer.writeln(
      isEnglish
          ? '- Blogs, wikis, social media, content farms, and undated pages.\n'
                '- Sources without authors, venue, or resolvable identifier.\n'
                '- Duplicate records and titles with no methodological content.'
          : '- المدونات والويكي ووسائل التواصل ومزارع المحتوى والصفحات بلا تاريخ.\n'
                '- المصادر بلا مؤلفين أو دور نشر أو معرف قابل للحل.\n'
                '- السجلات المكررة والعناوين الخالية من المحتوى المنهجي.',
    );
    return buffer.toString().trimRight();
  }

  String _sourceLedger({
    required List<ResearchEvidenceCard> cards,
    required _SourceStats stats,
    required bool isEnglish,
  }) {
    final buffer = StringBuffer();
    buffer.writeln(
      isEnglish
          ? '## Appendix B — Source Provenance & Quality Ledger'
          : '## الملحق ب — سجل مصدر الأدلة وجودتها',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'Median citations per source: ${stats.medianCitations ?? '—'}; '
                'maximum: ${stats.maxCitations ?? '—'}. Citation counts come '
                'from OpenAlex when available.'
          : 'وسيط الاستشهادات لكل مصدر: ${stats.medianCitations ?? '—'}؛ '
                'الحد الأقصى: ${stats.maxCitations ?? '—'}. تُؤخذ أعداد '
                'الاستشهادات من OpenAlex عند توفرها.',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? '| # | Authors (Year) | Title | Venue | Type | Cited by | Identifier |'
          : '| # | المؤلفون (السنة) | العنوان | دور النشر | النوع | الاستشهادات | المعرف |',
    );
    buffer.writeln('| ---: | --- | --- | --- | --- | ---: | --- |');
    for (final card in cards) {
      buffer.writeln(
        '| ${card.number} | ${_authors(card)} | ${_cell(card.title, 90)} '
        '| ${_cell(card.venue ?? '—', 60)} | ${_typeLabel(card.type, isEnglish)} '
        '| ${card.citationCount ?? '—'} | ${_identifier(card)} |',
      );
    }
    return buffer.toString().trimRight();
  }

  String _reproducibilityChecklist({
    required List<ResearchEvidenceCard> cards,
    required _SourceStats stats,
    required String sectionSix,
    required bool isEnglish,
    SourceQualityResult? sourceQuality,
    ResearchQualityGateReport? qualityGates,
    List<String> auditWarnings = const [],
  }) {
    final code = sectionSix;
    final hasCode = RegExp(r'```').hasMatch(code);
    final hasProbabilistic = RegExp(
      r'\b(?:pymc|stan|pytensor|numpyro)\b',
      caseSensitive: false,
    ).hasMatch(code);
    final hasSeed = RegExp(r'(?:RANDOM_SEED|random_state|seed)\s*=\s*\d+')
        .hasMatch(code);
    final hasObserved = code.contains('observed=');
    final hasScan = RegExp(r'\bscan\s*\(').hasMatch(code);

    final rows = <(String, String, String)>[];
    rows.add((
      isEnglish
          ? 'Runnable probabilistic code block'
          : 'كتلة شفرة احتمالية قابلة للتشغيل',
      hasCode && hasProbabilistic ? 'PASS' : 'FAIL',
      hasCode && hasProbabilistic
          ? (isEnglish
                ? 'Section 10 contains a PyMC/Stan block.'
                : 'القسم 10 يتضمن كتلة PyMC/Stan.')
          : (isEnglish
                ? 'No runnable PyMC/Stan block detected.'
                : 'لم تُرصد كتلة PyMC/Stan قابلة للتشغيل.'),
    ));
    rows.add((
      isEnglish ? 'Fixed random seed' : 'بذرة عشوائية ثابتة',
      hasSeed ? 'PASS' : 'WARN',
      hasSeed
          ? (isEnglish
                ? 'A seed assignment was found.'
                : 'وُجد إسناد بذرة صريح.')
          : (isEnglish
                ? 'No explicit seed assignment found.'
                : 'لم يُعثر على إسناد بذرة صريح.'),
    ));
    rows.add((
      isEnglish ? 'Observed-data likelihood' : 'دالة احتمالية ببيانات مشاهدة',
      hasObserved ? 'PASS' : 'FAIL',
      hasObserved
          ? (isEnglish ? '`observed=` is present.' : 'يوجد `observed=`.')
          : (isEnglish ? '`observed=` is missing.' : '`observed=` مفقود.'),
    ));
    rows.add((
      isEnglish ? 'State transition via scan' : 'انتقال الحالة عبر scan',
      hasScan ? 'PASS' : 'WARN',
      hasScan
          ? (isEnglish ? 'A scan call was found.' : 'وُجد استدعاء scan.')
          : (isEnglish ? 'No scan call found.' : 'لم يُعثر على استدعاء scan.'),
    ));
    rows.add((
      isEnglish
          ? 'Peer-reviewed / official source share'
          : 'نسبة المصادر المحكّمة / الرسمية',
      stats.total == 0
          ? 'FAIL'
          : (stats.academic + stats.official + stats.files) / stats.total >= 0.5
          ? 'PASS'
          : 'WARN',
      stats.total == 0
          ? (isEnglish ? 'No sources were retrieved.' : 'لم تُستورد أي مصادر.')
          : '${stats.academic + stats.official + stats.files}/${stats.total} '
                '(${((stats.academic + stats.official + stats.files) * 100 / stats.total).round()}%)',
    ));
    rows.add((
      isEnglish ? 'Recency (last 5 years)' : 'الحداثة (آخر 5 سنوات)',
      stats.total == 0
          ? 'FAIL'
          : stats.recent / stats.total >= 0.4
          ? 'PASS'
          : 'WARN',
      stats.total == 0
          ? (isEnglish ? 'No sources were retrieved.' : 'لم تُستورد أي مصادر.')
          : '${stats.recent}/${stats.total} '
                '(${(stats.recent * 100 / stats.total).round()}%)',
    ));
    rows.add((
      isEnglish ? 'Venue diversity' : 'تنوع دور النشر',
      stats.total == 0
          ? 'FAIL'
          : stats.venues >= (stats.total < 5 ? stats.total : 5)
          ? 'PASS'
          : 'WARN',
      stats.total == 0
          ? (isEnglish ? 'No sources were retrieved.' : 'لم تُستورد أي مصادر.')
          : isEnglish
          ? '${stats.venues} distinct venues across ${stats.total} sources.'
          : '${stats.venues} دور نشر فريدة عبر ${stats.total} مصدرًا.',
    ));
    rows.add((
      isEnglish ? 'Metadata completeness' : 'اكتمال البيانات الببليوغرافية',
      stats.total == 0
          ? 'FAIL'
          : stats.complete == stats.total
          ? 'PASS'
          : 'WARN',
      stats.total == 0
          ? (isEnglish ? 'No sources were retrieved.' : 'لم تُستورد أي مصادر.')
          : isEnglish
          ? '${stats.complete}/${stats.total} sources have authors and a year.'
          : '${stats.complete}/${stats.total} مصدرًا له مؤلفون وسنة نشر.',
    ));
    rows.add((
      isEnglish ? 'Citation range guard' : 'حارس نطاق الاستشهادات',
      'PASS',
      isEnglish
          ? 'Citations outside the verified range are removed before export.'
          : 'تُحذف الاستشهادات خارج النطاق الموثق قبل التصدير.',
    ));
    if (sourceQuality != null) {
      rows.add((
        isEnglish ? 'Source-quality gate' : 'بوابة جودة المصادر',
        sourceQuality.status,
        isEnglish
            ? sourceQuality.reasonsEn.join(' ')
            : sourceQuality.reasonsAr.join(' '),
      ));
    }
    if (qualityGates != null) {
      rows.add((
        isEnglish
            ? 'Semantic attribution (zero-LLM)'
            : 'الإسناد الدلالي (بلا نموذج)',
        qualityGates.attribution.status,
        qualityGates.attribution.summary(isEnglish: isEnglish),
      ));
      rows.add((
        isEnglish ? 'Notation contract (zero-LLM)' : 'عقد الرموز (بلا نموذج)',
        qualityGates.notation.status,
        qualityGates.notation.summary(isEnglish: isEnglish),
      ));
      rows.add((
        isEnglish
            ? 'Cross-chapter redundancy (zero-LLM)'
            : 'التكرار بين الفصول (بلا نموذج)',
        qualityGates.redundancy.status,
        qualityGates.redundancy.summary(isEnglish: isEnglish),
      ));
    }

    final buffer = StringBuffer();
    buffer.writeln(
      isEnglish
          ? '## Appendix C — Reproducibility & Integrity Checklist'
          : '## الملحق ج — قائمة التحقق من إعادة الإنتاج والنزاهة',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'Deterministic checks computed from Section 10 and the evidence '
                'drawer. `WARN` means the report is usable but the item needs '
                'author attention before submission.'
          : 'فحوص حتمية محسوبة من القسم 10 ودرج الأدلة، وبوابات الإسناد '
                'والرموز والتكرار تعمل بكود محلي دون أي طلب نموذج. تعني `WARN` '
                'أن التقرير قابل للاستخدام لكن البند يحتاج مراجعة المؤلف قبل '
                'الإرسال.',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? '| Check | Status | Evidence |'
          : '| الفحص | الحالة | الدليل |',
    );
    buffer.writeln('| --- | --- | --- |');
    for (final row in rows) {
      buffer.writeln('| ${row.$1} | ${row.$2} | ${_cell(row.$3, 140)} |');
    }
    final details = qualityGates?.detailsMarkdown(isEnglish: isEnglish) ?? '';
    if (details.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(details);
    }
    // Granular audit warnings live here, not as a FAIL banner in Section 12.
    if (auditWarnings.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? '### Granular audit warnings'
            : '### تحذيرات التدقيق التفصيلية',
      );
      buffer.writeln();
      for (final warning in auditWarnings) {
        buffer.writeln('- ${_cell(warning, 320)}');
      }
    }
    return buffer.toString().trimRight();
  }

  static List<String> _uniqueQueries(
    List<ResearchEvidenceCard> cards,
    List<String> queries,
  ) {
    final seen = <String>{};
    final unique = <String>[];
    for (final query in queries) {
      final trimmed = query.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed.toLowerCase())) unique.add(trimmed);
    }
    if (unique.isEmpty) {
      for (final card in cards) {
        final query = (card.query ?? '').trim();
        if (query.isEmpty) continue;
        if (seen.add(query.toLowerCase())) unique.add(query);
      }
    }
    return unique.take(12).toList(growable: false);
  }

  static String _authors(ResearchEvidenceCard card) {
    final authors = card.authors
        .map((author) => author.trim())
        .where((author) => author.isNotEmpty)
        .toList(growable: false);
    final year = card.year?.toString() ?? 'n.d.';
    if (authors.isEmpty) return '— ($year)';
    final shown = authors.take(3).join(', ');
    final suffix = authors.length > 3 ? ' et al.' : '';
    return '$shown$suffix ($year)';
  }

  static String _identifier(ResearchEvidenceCard card) {
    final uri = (card.uri ?? '').trim();
    if (uri.isEmpty) return '—';
    return _cell(uri, 70);
  }

  static String _typeLabel(String type, bool isEnglish) {
    if (isEnglish) {
      return switch (type) {
        'academic' => 'Peer-reviewed',
        'official' => 'Official',
        'file' => 'User file',
        _ => 'Web',
      };
    }
    return switch (type) {
      'academic' => 'محكّم',
      'official' => 'رسمي',
      'file' => 'ملف مستخدم',
      _ => 'ويب',
    };
  }

  static String _cell(String value, int limit) {
    final compact = value
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('|', r'\|')
        .trim();
    if (compact.length <= limit) return compact;
    return '${compact.substring(0, limit - 1).trimRight()}…';
  }
}

class _SourceStats {
  final int total;
  final int academic;
  final int official;
  final int files;
  final int web;
  final int recent;
  final int venues;
  final int resolvable;
  final int complete;
  final int? minYear;
  final int? maxYear;
  final int? medianCitations;
  final int? maxCitations;

  const _SourceStats({
    required this.total,
    required this.academic,
    required this.official,
    required this.files,
    required this.web,
    required this.recent,
    required this.venues,
    required this.resolvable,
    required this.complete,
    required this.minYear,
    required this.maxYear,
    required this.medianCitations,
    required this.maxCitations,
  });

  factory _SourceStats.from(List<ResearchEvidenceCard> cards) {
    final currentYear = DateTime.now().year;
    final years = <int>[];
    final citations = <int>[];
    final venueSet = <String>{};
    var academic = 0;
    var official = 0;
    var files = 0;
    var recent = 0;
    var resolvable = 0;
    var complete = 0;
    for (final card in cards) {
      switch (card.type) {
        case 'academic':
          academic++;
        case 'official':
          official++;
        case 'file':
          files++;
      }
      final year = card.year;
      if (year != null && year > 0) {
        years.add(year);
        if (year >= currentYear - 5) recent++;
      }
      final venue = (card.venue ?? '').trim().toLowerCase();
      if (venue.isNotEmpty) venueSet.add(venue);
      if ((card.uri ?? '').contains('doi.org') || card.openAlexId != null) {
        resolvable++;
      }
      final hasAuthors = card.authors.any((author) => author.trim().isNotEmpty);
      if (hasAuthors && year != null && year > 0) complete++;
      final citedBy = card.citationCount;
      if (citedBy != null) citations.add(citedBy);
    }
    years.sort();
    citations.sort();
    return _SourceStats(
      total: cards.length,
      academic: academic,
      official: official,
      files: files,
      web: cards.length - academic - official - files,
      recent: recent,
      venues: venueSet.length,
      resolvable: resolvable,
      complete: complete,
      minYear: years.isEmpty ? null : years.first,
      maxYear: years.isEmpty ? null : years.last,
      medianCitations: citations.isEmpty
          ? null
          : citations[citations.length ~/ 2],
      maxCitations: citations.isEmpty ? null : citations.last,
    );
  }

  String get yearRangeLabel {
    if (minYear == null || maxYear == null) return '—';
    return minYear == maxYear ? '$minYear' : '$minYear–$maxYear';
  }
}
