import 'package:arabic_ai_tutor/services/research_query_angles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('produces the four deterministic angles in order', () {
    final angles = ResearchQueryAngles.expand(
      'Bayesian hierarchical forecasting',
    );

    expect(
      [for (final angle in angles) angle.id],
      [
        ResearchQueryAngles.theory,
        ResearchQueryAngles.empirical,
        ResearchQueryAngles.critical,
        ResearchQueryAngles.recent,
      ],
    );
    expect(angles.first.query, contains('mathematical formulation'));
    expect(angles[1].query, contains('empirical benchmark evaluation'));
    expect(angles[2].query, contains('limitations failure modes'));
    expect(angles[3].query, contains('recent advances'));
  });

  test('flags the recent angle with the 2024 publication floor', () {
    final angles = ResearchQueryAngles.expand('solar forecasting');

    expect(angles[3].fromYear, 2024);
    expect(angles.take(3).every((angle) => angle.fromYear == null), isTrue);
  });

  test('every query stays short and English', () {
    for (final angle in ResearchQueryAngles.expand(
      'solar photovoltaic energy',
    )) {
      final words = angle.query.split(RegExp(r'\s+'));
      expect(words.length, greaterThanOrEqualTo(3));
      expect(words.length, lessThanOrEqualTo(6));
      expect(RegExp(r'^[A-Za-z0-9\s-]+$').hasMatch(angle.query), isTrue);
      expect(angle.label, isNotEmpty);
    }
  });

  test('an Arabic topic borrows the Latin keywords from the seeds', () {
    final angles = ResearchQueryAngles.expand(
      'التنبؤ بالطاقة الشمسية',
      seeds: const ['solar photovoltaic forecasting'],
    );

    for (final angle in angles) {
      expect(RegExp(r'[A-Za-z]').hasMatch(angle.query), isTrue);
      expect(angle.query, contains('solar'));
    }
  });

  test('falls back to generic keywords when nothing Latin is available', () {
    final angles = ResearchQueryAngles.expand('الذكاء الاصطناعي');

    expect(angles, hasLength(4));
    for (final angle in angles) {
      expect(angle.query.split(RegExp(r'\s+')).length, greaterThanOrEqualTo(3));
    }
  });
}
