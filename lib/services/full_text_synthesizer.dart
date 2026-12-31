import 'evidence_dossier.dart';

/// Map-Reduce compaction of a large full-text dossier.
///
/// A run harvests 30k–60k words, and no single prompt can carry them. The Map
/// phase condenses each batch of ranked paragraphs on its own, the Reduce phase
/// merges the batch summaries into one bounded digest, and the digest is what
/// the synthesis chapters receive. Generation ceilings stay at 8192 tokens on
/// the caller side, so each stage still produces long, dense output.
class FullTextSynthesizer {
  const FullTextSynthesizer({
    this.batchSize = 8,
    this.maxMapWords = 260,
    this.maxReduceWords = 1500,
    this.maxDigestChars = 12000,
  });

  /// Ranked paragraphs per Map call.
  final int batchSize;
  final int maxMapWords;
  final int maxReduceWords;
  final int maxDigestChars;

  Future<String> synthesize({
    required EvidenceDossier dossier,
    required bool isEnglish,
    required Future<String> Function(String system, String user) complete,
    void Function(String stage)? onProgress,
  }) async {
    if (dossier.isEmpty) return '';
    final batches = <List<DossierChunk>>[];
    for (var start = 0; start < dossier.chunks.length; start += batchSize) {
      batches.add(
        dossier.chunks.sublist(
          start,
          (start + batchSize).clamp(0, dossier.chunks.length),
        ),
      );
    }
    if (batches.length == 1 && dossier.words <= maxReduceWords) {
      return _withHeader(dossier, dossier.toPromptBlock(isEnglish: isEnglish));
    }

    onProgress?.call(
      isEnglish
          ? '🧠 Map-Reduce: condensing ${dossier.chunks.length} ranked '
                'paragraphs in ${batches.length} Map passes...'
          : '🧠 الخريطة-الاختزال: ضغط ${dossier.chunks.length} فقرة مرتّبة على '
                '${batches.length} تمريرة...',
    );
    final reduced = <String>[];
    for (var index = 0; index < batches.length; index++) {
      final batch = batches[index];
      final raw = _batchBlock(batch, isEnglish: isEnglish);
      String summary;
      try {
        summary = await complete(
          _mapSystem(isEnglish),
          _mapPrompt(
            batch: index + 1,
            total: batches.length,
            topic: dossier.topic,
            body: raw,
            isEnglish: isEnglish,
          ),
        );
      } on Object {
        summary = '';
      }
      reduced.add(
        summary.trim().isEmpty
            ? _clip(raw, maxDigestChars ~/ batches.length + 1200)
            : summary.trim(),
      );
    }
    final merged = reduced.join('\n\n');
    if (merged.trim().isEmpty) {
      return _withHeader(dossier, dossier.toPromptBlock(isEnglish: isEnglish));
    }
    if (_words(merged) <= maxReduceWords) {
      return _withHeader(dossier, merged);
    }
    try {
      final digest = await complete(
        _reduceSystem(isEnglish),
        _reducePrompt(topic: dossier.topic, body: merged, isEnglish: isEnglish),
      );
      if (digest.trim().isNotEmpty) {
        return _withHeader(dossier, _clip(digest.trim(), maxDigestChars));
      }
    } on Object {
      // Falls back to the deterministic Map output below.
    }
    return _withHeader(dossier, _clip(merged, maxDigestChars));
  }

  String _withHeader(EvidenceDossier dossier, String body) => [
    dossier.channels.isEmpty
        ? 'FULL-TEXT HARVEST DOSSIER'
        : 'FULL-TEXT HARVEST DOSSIER (${dossier.channels.join(', ')})',
    '${dossier.chunks.length} ranked paragraphs · '
        '${dossier.paragraphs} segmented · ${dossier.wordsScanned} words scanned',
    '',
    body,
  ].join('\n');

  String _batchBlock(List<DossierChunk> batch, {required bool isEnglish}) => [
    for (final chunk in batch)
      '[H${chunk.id}] ${chunk.source}\n${_clip(chunk.text, 1400)}',
  ].join('\n\n');

  String _mapSystem(bool isEnglish) => isEnglish
      ? 'You are a research evidence condenser. Keep every number, metric, '
            'equation and comparative claim from the supplied passages. Drop '
            'prose, greetings and caveats. Output compact bullet findings, one '
            'per line, each prefixed with its [H#] source marker.'
      : 'أنت مُكثِّف أدلة بحثية. حافظ على كل رقم ومقياس ومعادلة وادعاء مقارن من '
            'المقاطع المعطاة، واحذف الحشو والمجاملات. أخرج نقاطًا موجزة، بندًا '
            'لكل سطر، يبدأ كل بند بعلامة المصدر [H#].';

  String _mapPrompt({
    required int batch,
    required int total,
    required String topic,
    required String body,
    required bool isEnglish,
  }) => isEnglish
      ? 'Topic: $topic\nMap pass $batch of $total. Condense to at most '
            '$maxMapWords words. Keep the [H#] markers.\n\n$body'
      : 'الموضوع: $topic\nتمريرة الخريطة $batch من $total. لخّص في حدود '
            '$maxMapWords كلمة مع الحفاظ على علامات [H#].\n\n$body';

  String _reduceSystem(bool isEnglish) => isEnglish
      ? 'You are a research synthesizer. Merge the condensed findings into one '
            'evidence dossier: group by finding, keep every quantitative value, '
            'metric and equation with its [H#] marker, and state explicitly '
            'where sources agree and where they conflict.'
      : 'أنت مُولِّف توليف بحثي. ادمج النقاط المكثفة في درج أدلة واحد: جمّع حسب '
            'النتيجة، واحفظ كل قيمة كمية ومقياس ومعادلة مع علامتها [H#]، وبيّن '
            'صراحة أين تتفق المصادر وأين تتعارض.';

  String _reducePrompt({
    required String topic,
    required String body,
    required bool isEnglish,
  }) => isEnglish
      ? 'Topic: $topic\nReduce the Map summaries into at most '
            '$maxReduceWords words. No preamble.\n\n$body'
      : 'الموضوع: $topic\nاختزل ملخصات الخريطة في حدود $maxReduceWords كلمة، '
            'دون مقدمة.\n\n$body';

  static int _words(String text) =>
      text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;

  static String _clip(String text, int limit) {
    final trimmed = text.trim();
    if (trimmed.length <= limit) return trimmed;
    final cut = trimmed.lastIndexOf(' ', limit);
    return '${trimmed.substring(0, cut > limit ~/ 2 ? cut : limit).trimRight()}…';
  }
}
