import 'package:flutter/material.dart' show TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/models/research_topic_profile.dart';
import 'package:arabic_ai_tutor/services/research_evidence_engine.dart';
import 'package:arabic_ai_tutor/services/research_search_providers.dart';
import 'package:arabic_ai_tutor/utils/assistant_text.dart';
import 'package:arabic_ai_tutor/utils/research_text.dart';

void main() {
  test('extracts dynamic keywords from colloquial Arabic prompts', () {
    final profile = ResearchTopicProfile.fallback(
      'عايز اعرف كل حاجة عن التغير المناخي',
    );

    expect(profile.keywords, contains('التغير'));
    expect(profile.keywords, contains('المناخي'));
    expect(profile.keywords, isNot(contains('عايز')));
    expect(profile.keywords, isNot(contains('حاجة')));
    expect(profile.matches('أثر التغير المناخي على الزراعة'), isTrue);
    expect(profile.matches('تاريخ روما القديمة'), isFalse);
    expect(profile.isRelevantChapter('مقدمة البحث'), isTrue);
    expect(profile.isRelevantChapter('الحضارة الفرعونية'), isFalse);
  });

  test('normalizes colloquial English prompts and filters noise', () {
    final profile = ResearchTopicProfile.fallback(
      'can you tell me about renewable energy storage',
    );

    expect(profile.subject, 'renewable energy storage');
    expect(profile.matches('Battery storage for renewable energy'), isTrue);
    expect(profile.matches('Medieval poetry and courtly love'), isFalse);
    expect(
      profile.queries.any((query) => query.contains('academic study')),
      isTrue,
    );
  });

  test('parses the normalizer JSON into Arabic and English queries', () {
    final profile = ResearchTopicProfile.parse(
      'اشرح لي الاحتباس الحراري',
      '{"subject":"الاحتباس الحراري","subject_en":"global warming",'
          '"keywords":["الاحتباس الحراري","global warming"],'
          '"queries_ar":["الاحتباس الحراري أسبابه وآثاره"],'
          '"queries_en":["global warming causes and impacts"]}',
    );

    expect(profile.normalized, isTrue);
    expect(profile.subject, 'الاحتباس الحراري');
    expect(profile.queries, contains('الاحتباس الحراري أسبابه وآثاره'));
    expect(profile.queries, contains('global warming causes and impacts'));
    expect(profile.matches('Global warming and sea level rise'), isTrue);
  });

  test('strips academic scraping boilerplate from snippets', () {
    const raw =
        'Abstract text about a study. Download full-text PDF Read full-text '
        'Copy link Link copied Salvar) Citar) Citado por 12 [PDF]]';

    final clean = ResearchText.sanitize(raw);
    expect(clean, contains('Abstract text about a study.'));
    expect(clean.toLowerCase(), isNot(contains('download full-text')));
    expect(clean.toLowerCase(), isNot(contains('copy link')));
    expect(clean, isNot(contains('Salvar')));
    expect(clean, isNot(contains('Citado por')));
    expect(clean, isNot(contains('[PDF')));
  });

  test('decodes percent-encoded URLs and keeps malformed input intact', () {
    const encoded =
        'https://ar.wikipedia.org/wiki/%D8%A7%D9%84%D8%AA%D8%BA%D9%8A%D8%B1_%D8%A7%D9%84%D9%85%D9%86%D8%A7%D8%AE%D9%8A';
    expect(ResearchText.decodeUrl(encoded), contains('التغير_المناخي'));
    expect(
      ResearchText.decodeUrl('https://example.com/%ZZ'),
      'https://example.com/%ZZ',
    );
    expect(ResearchText.domainOf('https://www.example.com/a'), 'example.com');
  });

  test(
    'drops purely clinical papers for statistical or engineering topics',
    () {
      ResearchEvidenceCard medical(String title, {String? excerpt}) =>
          ResearchEvidenceCard(
            number: 1,
            title: title,
            excerpt: excerpt,
            type: 'academic',
          );
      const topic = 'Bayesian hierarchical time series forecasting';

      expect(ReferenceCurator.isStatisticalOrEngineeringTopic(topic), isTrue);
      expect(
        ReferenceCurator.isClinicalOnlyReference(
          medical('Intravenous medicines dosing for hospital patients'),
        ),
        isTrue,
      );
      expect(
        ReferenceCurator.isClinicalOnlyReference(
          medical(
            'Clinical disease prediction with seasonal time series models',
            excerpt: 'Bayesian seasonal forecasting of admissions',
          ),
        ),
        isFalse,
        reason: 'a medical paper with time-series methodology stays eligible',
      );
      expect(
        ReferenceCurator.isStatisticalOrEngineeringTopic(
          'Clinical disease prediction in hospital patients',
        ),
        isFalse,
        reason: 'a medical topic keeps its own clinical sources',
      );
    },
  );

  test('keeps the canonical 11-section Academic HIGH outline', () {
    final chapters = [
      for (var i = 1; i <= 9; i++)
        ResearchChapter(title: 'Section $i', focus: 'Focus $i'),
      const ResearchChapter(title: 'Reproducible Implementation Pipeline'),
      const ResearchChapter(
        title: 'Critical Limitations & Open Research Frontiers',
      ),
      const ResearchChapter(title: 'Reproducible Implementation Pipeline'),
    ];

    final canonical = ResearchPlanner.canonicalizeAcademicHighChapters(
      chapters,
      isEnglish: true,
    );

    expect(canonical, hasLength(11));
    expect(
      canonical.where((c) => c.title == 'Reproducible Implementation Pipeline'),
      hasLength(1),
    );
    expect(canonical[9].title, 'Reproducible Implementation Pipeline');
    expect(
      canonical[10].title,
      'Critical Limitations & Open Research Frontiers',
    );
  });

  test('keeps Arabic numbered outline lines RTL', () {
    expect(AssistantText.directionFor('1. مقدمة البحث'), TextDirection.rtl);
    expect(
      AssistantText.directionFor('2) التحليل والنتائج'),
      TextDirection.rtl,
    );
    expect(AssistantText.directionFor('1. Introduction'), TextDirection.ltr);
  });
}
