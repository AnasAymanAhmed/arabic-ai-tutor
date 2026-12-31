/// The five stations of the Academic HIGH pipeline, surfaced verbatim in the
/// unified live mission card.
class ResearchStation {
  ResearchStation._();

  static const int discovery = 0;
  static const int contract = 1;
  static const int writing = 2;
  static const int audit = 3;
  static const int delivery = 4;

  static const int count = 5;

  static String label(int station, {required bool isAcademicHigh}) {
    switch (station) {
      case discovery:
        return isAcademicHigh
            ? 'تنقية وتصنيف المصادر'
            : 'جمع المصادر وتفكيك السؤال';
      case contract:
        return isAcademicHigh ? 'بناء العقد المنظم والخطة' : 'بناء الخطة البحثية';
      case writing:
        return 'كتابة الفصول';
      case audit:
        return isAcademicHigh ? 'الحارس الحتمي والتحكيم' : 'تنسيق المراجع';
      default:
        return 'توليد وتنسيق وثيقة الـ PDF';
    }
  }

  static String description(int station, {required bool isAcademicHigh}) {
    switch (station) {
      case discovery:
        return isAcademicHigh
            ? 'OpenAlex + Tavily + Google ثم استبعاد الأوراق خارج التخصص'
            : 'Tavily + OpenAlex + Google Grounding';
      case contract:
        return isAcademicHigh
            ? 'قاموس الرموز + الصيغة الرياضية + النطاق الحصري لكل فصل'
            : 'الأسئلة البحثية والمحاور';
      case writing:
        return isAcademicHigh
            ? 'كتّاب متخصصون + مهندس الكود المستقل (الفصل 10)'
            : 'كتابة المحاور على المزوّدين المتاحين';
      case audit:
        return isAcademicHigh
            ? 'تصحيح الاستشهادات + ترقيم الفصول + تدقيق النزاهة'
            : 'توليد قائمة المصادر';
      default:
        return 'تنسيق Markdown ثم PDF جاهز للتحميل';
    }
  }
}

/// The five specialised engines of the automatic academic pipeline. They run
/// back to back — Literature & Evidence, Foundations & Notation, Mathematics &
/// Algorithms, Experiments & Execution, and Verification & Publication — with
/// no user decision between them. This is the single source of truth for the
/// five-engine tracker and the always-on stage bar.
class ResearchEngineStage {
  final String label;
  final String description;

  /// Regex source used to attribute a live trace line to this engine.
  final String keywords;

  const ResearchEngineStage({
    required this.label,
    required this.description,
    required this.keywords,
  });

  static const int count = 5;

  static const String arrow = '➔';

  static const List<ResearchEngineStage> stages = [
    ResearchEngineStage(
      label: 'البحث والتوثيق',
      description: 'OpenAlex + CrossRef + Semantic Scholar + arXiv',
      keywords:
          r'المحرك الأول|البحث والتوثيق|OpenAlex|CrossRef|Semantic Scholar|arXiv',
    ),
    ResearchEngineStage(
      label: 'التأسيس وعقد الرموز',
      description: 'PRISMA 2020 + ModelContract + القسمان 1–2',
      keywords:
          r'المحرك الثاني|التأسيس|عقد النموذج|Contract|Notation|PRISMA|المحطة 2',
    ),
    ResearchEngineStage(
      label: 'الرياضيات والخوارزميات',
      description: 'LaTeX validator + البراهين والخوارزميات',
      keywords:
          r'المحرك الثالث|الرياضيات|LaTeX|المعادلات|الخوارزميات|Skeptical|Critic',
    ),
    ResearchEngineStage(
      label: 'التجارب والتنفيذ',
      description: 'Pyodide headless + Matplotlib + stdout',
      keywords: r'المحرك الرابع|التجارب|Pyodide|Python|Matplotlib|stdout',
    ),
    ResearchEngineStage(
      label: 'التدقيق والإخراج',
      description: 'Citation / Symbol / Semantic guards + PDF',
      keywords:
          r'المحرك الخامس|التدقيق|الإخراج|PDF|quality gates|الملخص التنفيذي',
    ),
  ];

  static ResearchEngineStage at(int index) =>
      stages[index.clamp(0, count - 1)];

  static RegExp pattern(int index) =>
      RegExp(at(index).keywords, caseSensitive: false);

  static String labelOf(int index) => at(index).label;

  static String descriptionOf(int index) => at(index).description;

  /// `البحث والتوثيق ➔ التأسيس وعقد الرموز ➔ الرياضيات والخوارزميات ➔ التجارب
  /// والتنفيذ ➔ التدقيق والإخراج`
  static String get flowLabel =>
      [for (var index = 0; index < count; index++) labelOf(index)]
          .join(' $arrow ');

  /// The engine that owns a pipeline station, used only when no live trace line
  /// names an engine yet.
  static int forStation(int station) {
    switch (station) {
      case ResearchStation.discovery:
        return 0;
      case ResearchStation.contract:
        return 1;
      case ResearchStation.writing:
        return 2;
      default:
        return 4;
    }
  }

  /// Last trace line that names an engine wins; otherwise [fallback].
  static int forTrace(Iterable<String> lines, {int fallback = 0}) {
    final snapshot = lines.toList(growable: false);
    for (var line = snapshot.length - 1; line >= 0; line--) {
      for (var index = 0; index < count; index++) {
        if (pattern(index).hasMatch(snapshot[line])) return index;
      }
    }
    return fallback;
  }
}

/// One timestamped behind-the-scenes line of the live mission card.
class ResearchTraceEvent {
  /// Milliseconds since the run started.
  final int atMs;
  final int station;

  /// 1-based chapter number, or 0 when the line is not chapter-specific.
  final int chapter;
  final String text;

  const ResearchTraceEvent({
    this.atMs = 0,
    this.station = ResearchStation.discovery,
    this.chapter = 0,
    required this.text,
  });

  Map<String, dynamic> toJson() => {
    't': atMs,
    's': station,
    'c': chapter,
    'x': text,
  };

  static ResearchTraceEvent? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final text = raw['x']?.toString() ?? '';
    if (text.trim().isEmpty) return null;
    final at = raw['t'];
    final station = raw['s'];
    final chapter = raw['c'];
    return ResearchTraceEvent(
      atMs: at is num ? at.toInt() : 0,
      station: station is num ? station.toInt().clamp(0, ResearchStation.count - 1) : 0,
      chapter: chapter is num ? chapter.toInt() : 0,
      text: text,
    );
  }

  static List<ResearchTraceEvent> parseList(Object? raw) {
    if (raw is! List) return const [];
    final events = <ResearchTraceEvent>[];
    for (final entry in raw) {
      final event = tryParse(entry);
      if (event != null) events.add(event);
    }
    return events;
  }

  /// `[00:14]` — the elapsed stamp printed next to every trace line.
  static String formatStamp(int atMs) {
    final total = (atMs ~/ 1000).clamp(0, 35999);
    final minutes = (total ~/ 60).toString().padLeft(2, '0');
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '[$minutes:$seconds]';
  }
}

/// Deterministic mapping from a persisted progress message to the station that
/// produced it. Used for runs stored before structured trace events existed.
int researchStationForStatus(String status) {
  final text = status.toLowerCase();
  // Engine milestone lines carry no stage keywords of their own.
  if (text.contains('المحرك الثالث')) return ResearchStation.audit;
  if (text.contains('المحرك الثاني')) return ResearchStation.writing;
  if (text.contains('المحرك الأول')) return ResearchStation.discovery;
  if (text.contains('pdf') ||
      text.contains('وثيقة') ||
      text.contains('تنسيق') ||
      text.contains('تصدير')) {
    return ResearchStation.delivery;
  }
  if (text.contains('التحكيم') ||
      text.contains('تدقيق') ||
      text.contains('الحارس') ||
      text.contains('المراجع') ||
      text.contains('integrity') ||
      text.contains('audit') ||
      text.contains('peer-review')) {
    return ResearchStation.audit;
  }
  if (text.contains('صياغة') ||
      text.contains('كتابة') ||
      text.contains('محور') ||
      text.contains('فصل') ||
      text.contains('drafting') ||
      text.contains('section')) {
    return ResearchStation.writing;
  }
  if (text.contains('خطة') ||
      text.contains('عقد') ||
      text.contains('فجوات') ||
      text.contains('plan') ||
      text.contains('contract')) {
    return ResearchStation.contract;
  }
  return ResearchStation.discovery;
}
