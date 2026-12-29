import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/models/research_topic_profile.dart';
import 'package:arabic_ai_tutor/services/research_search_providers.dart';

void main() {
  const curator = ReferenceCurator();

  ResearchEvidenceCard card(
    String title, {
    String? uri,
    int number = 1,
    String? excerpt,
  }) => ResearchEvidenceCard(
    number: number,
    title: title,
    uri: uri,
    excerpt: excerpt,
    type: 'academic',
  );

  test('normalizes titles by removing punctuation, diacritics, and casing', () {
    expect(
      ReferenceCurator.normalizeTitle('Bayesian,  Hierarchical—Models!'),
      'bayesian hierarchical models',
    );
    expect(
      ReferenceCurator.normalizeTitle('النماذجُ الهرميةُ البايزيةُ'),
      'النماذج الهرميه البايزيه',
    );
  });

  test('drops truncated titles shorter than 15 chars or under 3 words', () {
    expect(ReferenceCurator.isUsableTitle('Bayesian models'), isFalse);
    expect(ReferenceCurator.isUsableTitle('A very short title'), isTrue);
    expect(
      ReferenceCurator.isUsableTitle('Bayesian hierarchical models'),
      isTrue,
    );
  });

  test('deduplicates the same paper returned by two providers with different URLs',
      () {
    final cards = [
      card(
        'Bayesian hierarchical models for seasonal forecasting',
        uri: 'https://pubmed.ncbi.nlm.nih.gov/12345678/',
        excerpt: 'abstract from PubMed',
      ),
      card(
        'Bayesian Hierarchical Models for Seasonal Forecasting',
        uri: 'https://arxiv.org/abs/2401.00001',
        excerpt: 'abstract from arXiv',
        number: 2,
      ),
    ];

    final curated = curator.curate(cards);

    expect(curated, hasLength(1));
  });

  test('keeps distinct papers even when they share some vocabulary', () {
    final cards = [
      card(
        'Bayesian hierarchical models for seasonal forecasting',
        uri: 'https://example.org/a',
      ),
      card(
        'Deep learning approaches for financial volatility prediction',
        uri: 'https://example.org/b',
        number: 2,
      ),
    ];

    expect(curator.curate(cards), hasLength(2));
  });

  test('prefers the copy most relevant to the search keywords', () {
    final profile = ResearchTopicProfile.fallback(
      'renewable energy storage forecasting',
    );
    final cards = [
      card(
        'Bayesian hierarchical models for seasonal forecasting',
        uri: 'https://example.org/irrelevant',
        excerpt: 'generic time series notes',
      ),
      card(
        'Bayesian hierarchical models for seasonal forecasting',
        uri: 'https://example.org/relevant',
        excerpt: 'renewable energy storage forecasting results',
        number: 2,
      ),
    ];

    final curated = curator.curate(cards, topicProfile: profile);

    expect(curated, hasLength(1));
    expect(curated.single.uri, 'https://example.org/relevant');
  });

  test('never drops local PDF file extracts for short generated titles', () {
    final cards = [
      ResearchEvidenceCard(
        number: 1,
        title: 'notes.pdf — extract 1',
        type: 'file',
        kind: 'pdf',
        fullText: 'local text',
      ),
    ];

    expect(curator.curate(cards), hasLength(1));
  });
}
