class ResearchEvidenceCard {
  final int number;
  final String title;
  final String? uri;
  final String? excerpt;
  final String type;
  final List<String> authors;
  final int? year;

  const ResearchEvidenceCard({
    required this.number,
    required this.title,
    this.uri,
    this.excerpt,
    this.type = 'web',
    this.authors = const [],
    this.year,
  });

  Map<String, dynamic> toJson() => {
        'number': number,
        'title': title,
        if (uri != null) 'uri': uri,
        if (excerpt != null) 'excerpt': excerpt,
        'type': type,
        if (authors.isNotEmpty) 'authors': authors,
        if (year != null) 'year': year,
      };

  factory ResearchEvidenceCard.fromJson(Map value) => ResearchEvidenceCard(
        number: value['number'] as int? ?? 1,
        title: value['title'] as String? ?? 'مصدر',
        uri: value['uri'] as String?,
        excerpt: value['excerpt'] as String?,
        type: value['type'] as String? ?? 'web',
        authors: (value['authors'] as List?)?.whereType<String>().toList() ??
            const [],
        year: value['year'] as int?,
      );

  String toReference() {
    final authorText = authors.isEmpty ? '' : '${authors.join(', ')}. ';
    final yearText = year == null ? '' : '($year). ';
    return '[$number] $authorText$title. $yearText${uri ?? ''}'.trim();
  }
}

class ResearchEvidenceDrawer {
  final List<ResearchEvidenceCard> cards;

  ResearchEvidenceDrawer(Iterable<ResearchEvidenceCard> sources)
      : cards = List.unmodifiable(_numberSources(sources.toList()));

  static List<ResearchEvidenceCard> _numberSources(
    List<ResearchEvidenceCard> sources,
  ) =>
      [
        for (var index = 0; index < sources.length; index++)
          ResearchEvidenceCard(
            number: index + 1,
            title: sources[index].title,
            uri: sources[index].uri,
            excerpt: sources[index].excerpt,
            type: sources[index].type,
            authors: sources[index].authors,
            year: sources[index].year,
          ),
      ];

  List<Map<String, dynamic>> toJson() =>
      cards.map((card) => card.toJson()).toList(growable: false);

  String get references => cards.map((card) => card.toReference()).join('\n');

  String appendReferences(String text) {
    if (cards.isEmpty) return text;
    final withoutReferences = text.replaceFirst(
      RegExp(
        r'\n{1,2}#{0,3}\s*(?:المراجع|References)(?:\s|$)[\s\S]*$',
        caseSensitive: false,
      ),
      '',
    );
    return '$withoutReferences\n\n## المراجع\n$references';
  }
}
