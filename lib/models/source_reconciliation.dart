/// Reconciliation of the three source counts a report carries.
///
/// Appendix B lists every harvested source, the bibliography lists only the
/// accepted and cited ones, so the printed counts disagreed with no
/// explanation. This value object states all three and refuses an assembly whose
/// bibliography cannot be contiguous.
class SourceReconciliation {
  const SourceReconciliation({
    required this.harvested,
    required this.accepted,
    required this.cited,
    this.exceededNumbers = const [],
  });

  /// [harvested] is whatever the retrieval recorded; it is never reported below
  /// [accepted], because the accepted set is a subset of the harvest.
  factory SourceReconciliation.from({
    required int harvested,
    required int accepted,
    required Set<int> citedNumbers,
  }) => SourceReconciliation(
    harvested: harvested < accepted ? accepted : harvested,
    accepted: accepted,
    cited: citedNumbers.length,
    exceededNumbers: [
      for (final number in citedNumbers.toList()..sort())
        if (number < 1 || number > accepted) number,
    ],
  );

  final int harvested;
  final int accepted;
  final int cited;

  /// Cited numbers outside `1..accepted` — a citation of a source that is not in
  /// the accepted set.
  final List<int> exceededNumbers;

  /// Cited never exceeds accepted and every cited number resolves to an entry.
  bool get isConsistent => cited <= accepted && exceededNumbers.isEmpty;

  /// `harvested 20 · accepted 12 · cited 8`.
  String counts() => 'harvested $harvested · accepted $accepted · cited $cited';

  String countsArabic() =>
      'المحصود $harvested · المقبول $accepted · المستشهد به $cited';

  String header({required bool isEnglish}) => isEnglish
      ? 'Source reconciliation — ${counts()}. Appendix B lists every harvested '
            'source; the bibliography lists the cited subset, numbered 1..$cited.'
      : 'مواءمة المصادر — ${countsArabic()}. يسرد الملحق ب كل مصدر محصود، '
            'بينما تسرد قائمة المراجع المجموعة المستشهد بها مرقّمة 1..$cited.';

  String failure({required bool isEnglish}) {
    final exceeded = exceededNumbers.isEmpty
        ? ''
        : isEnglish
        ? ' Cited numbers outside 1..$accepted: $exceededNumbers.'
        : ' أرقام مستشهد بها خارج 1..$accepted: $exceededNumbers.';
    return isEnglish
        ? 'Source reconciliation failed: ${counts()}.$exceeded'
        : 'فشلت مواءمة المصادر: ${countsArabic()}.$exceeded';
  }

  Map<String, dynamic> toJson() => {
    'harvested': harvested,
    'accepted': accepted,
    'cited': cited,
    'consistent': isConsistent,
    if (exceededNumbers.isNotEmpty) 'exceededNumbers': exceededNumbers,
  };
}

/// Thrown when a report's bibliography cannot be reconciled with its sources.
class SourceReconciliationException implements Exception {
  const SourceReconciliationException(this.message);

  final String message;

  @override
  String toString() => 'SourceReconciliationException: $message';
}
