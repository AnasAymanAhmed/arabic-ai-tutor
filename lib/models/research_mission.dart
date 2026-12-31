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

/// The three specialised engines of the academic deep path. They run back to
/// back — Literature & Evidence (the old Low level), Synthesis & Modeling (the
/// old High level) and Verification & Publishing (the old Medium level) — with
/// no user decision between them.
class ResearchEngine {
  ResearchEngine._();

  static const int literature = 0;
  static const int synthesis = 1;
  static const int verification = 2;

  static const int count = 3;

  static const String arrow = '➔';

  static String label(int engine) {
    switch (engine) {
      case literature:
        return 'البحث والتوثيق';
      case synthesis:
        return 'الصياغة والتحليل';
      default:
        return 'التدقيق والإخراج';
    }
  }

  static String description(int engine) {
    switch (engine) {
      case literature:
        return 'OpenAlex + Tavily + Google ثم تثبيت المراجع والعقد المقفول';
      case synthesis:
        return 'كتابة الفصول الـ 11 + مهندس الكود (الفصل 10) على العقد المقفول';
      default:
        return 'مطابقة الاستشهادات + الترقيم والفهارس + توليد الـ PDF';
    }
  }

  /// The engine that owns a given [ResearchStation].
  static int forStation(int station) {
    if (station >= ResearchStation.audit) return verification;
    if (station == ResearchStation.writing) return synthesis;
    return literature;
  }

  static List<int> stationsOf(int engine) {
    switch (engine) {
      case literature:
        return const [ResearchStation.discovery, ResearchStation.contract];
      case synthesis:
        return const [ResearchStation.writing];
      default:
        return const [ResearchStation.audit, ResearchStation.delivery];
    }
  }

  /// Chapters are written — and repaired — by the synthesis engine alone.
  static bool ownsChapters(int engine) => engine == synthesis;

  /// `البحث والتوثيق ➔ الصياغة والتحليل ➔ التدقيق والإخراج`
  static String get flowLabel =>
      [for (var engine = 0; engine < count; engine++) label(engine)]
          .join(' $arrow ');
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
