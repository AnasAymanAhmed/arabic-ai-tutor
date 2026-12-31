/// The publication template used when a research report is exported.
///
/// [standard] is the classic monochrome academic typesetting; [luxury] renders
/// the same HTML through a rich institutional stylesheet (navy/slate headers,
/// shaded theorem boxes, zebra-striped tables and KaTeX math).
enum ResearchPdfStyle {
  standard('standard', 'قياسي — بحث أكاديمي تقليدي'),
  luxury('luxury', 'فاخر — تصميم المجلات العلمية الملون');

  final String id;
  final String label;

  const ResearchPdfStyle(this.id, this.label);

  static ResearchPdfStyle fromId(Object? value) {
    final raw = (value?.toString() ?? '').trim().toLowerCase();
    for (final style in ResearchPdfStyle.values) {
      if (style.id == raw || style.name == raw) return style;
    }
    return ResearchPdfStyle.standard;
  }

  static ResearchPdfStyle fromSettings(Map<String, dynamic> settings) =>
      fromId(settings['researchPdfStyle']);

  bool get isLuxury => this == ResearchPdfStyle.luxury;
}
