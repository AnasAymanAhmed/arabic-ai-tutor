import 'package:arabic_ai_tutor/services/evidence_dossier.dart';
import 'package:arabic_ai_tutor/services/full_text_synthesizer.dart';
import 'package:arabic_ai_tutor/services/research_fulltext_harvester.dart';
import 'package:flutter_test/flutter_test.dart';

String _filler(String seed, int words) =>
    List.generate(words, (index) => '$seed$index').join(' ');

HarvestedDocument _document(
  String text, {
  String channel = 'ar5iv',
  String source = 'ar5iv · 2401.01234',
  int? year,
}) => HarvestedDocument(
  channel: channel,
  source: source,
  title: 'Harvested $channel',
  text: text,
  year: year,
  fullText: true,
);

void main() {
  group('paragraph segmentation', () {
    test('keeps every paragraph inside the 200–350 word band', () {
      final text = List.generate(
        40,
        (index) =>
            'Sentence $index describes the seasonal state space '
            'recursion and its posterior behaviour in detail.',
      ).join(' ');

      final paragraphs = EvidenceRanker.segmentIntoParagraphs(text);

      expect(paragraphs, isNotEmpty);
      for (final paragraph in paragraphs) {
        final words = paragraph.split(RegExp(r'\s+')).length;
        expect(words, greaterThanOrEqualTo(EvidenceRanker.minUsableWords));
        expect(
          words,
          lessThanOrEqualTo(EvidenceRanker.maxParagraphWords),
          reason: 'a paragraph may never exceed the 350-word cap',
        );
      }
    });

    test('splits an over-long single sentence instead of keeping it whole', () {
      final sentence = '${_filler('word', 900)}.';
      final paragraphs = EvidenceRanker.segmentIntoParagraphs(sentence);

      expect(paragraphs.length, greaterThan(1));
      for (final paragraph in paragraphs) {
        expect(
          paragraph.split(RegExp(r'\s+')).length,
          lessThanOrEqualTo(EvidenceRanker.maxParagraphWords),
        );
      }
    });
  });

  group('BM25 + evidence ranking', () {
    test('prefers quantitative paragraphs over plain prose', () {
      final prose = _document(
        '${_filler('state', 220)} the model is discussed in general terms.',
      );
      final quantitative = _document(
        '${_filler('state', 200)} The model reaches RMSE 0.42 with '
        'R² = 0.91, p < 0.01 and a 37% error reduction against the baseline. '
        'It outperforms the seasonal benchmark on every horizon.',
        source: 'Europe PMC · PMID 42',
        channel: 'europepmc',
      );

      final dossier = const EvidenceRanker().rank(
        topic: 'state space forecasting',
        queries: ['state space forecast accuracy'],
        documents: [prose, quantitative],
      );

      expect(dossier.chunks, isNotEmpty);
      expect(dossier.chunks.first.text, contains('RMSE'));
      expect(dossier.chunks.first.flags, contains('quantitative'));
      expect(dossier.chunks.first.flags, contains('comparative'));
    });

    test('applies the negative domain filter', () {
      final offDomain = _document(
        '${_filler('nurse', 200)} the intravenous dosing chart for each '
        'patient is recorded by nursing staff.',
        channel: 'europepmc',
      );
      final onDomain = _document(
        '${_filler('posterior', 200)} the posterior predictive check of the '
        'seasonal state space model converges.',
      );

      final dossier = const EvidenceRanker().rank(
        topic: 'state space forecasting',
        queries: ['posterior predictive check'],
        documents: [offDomain, onDomain],
      );

      expect(
        dossier.chunks.any(
          (chunk) => chunk.text.toLowerCase().contains('intravenous'),
        ),
        isFalse,
      );
      expect(dossier.chunks, hasLength(1));
    });

    test('caps the dossier at the top 35 chunks', () {
      final documents = [
        for (var index = 0; index < 60; index++)
          _document(
            '${_filler('term$index', 220)} forecasting benchmark $index.',
            channel: 'openalex',
            source: 'OpenAlex · W$index',
          ),
      ];

      final dossier = const EvidenceRanker().rank(
        topic: 'forecasting benchmark',
        queries: ['forecasting benchmark evaluation'],
        documents: documents,
      );

      expect(dossier.chunks, hasLength(EvidenceRanker.topChunks));
      expect(dossier.paragraphs, 60);
      expect(dossier.wordsScanned, greaterThan(10000));
      expect(
        [for (var i = 0; i < dossier.chunks.length; i++) dossier.chunks[i].id],
        [for (var i = 1; i <= EvidenceRanker.topChunks; i++) i],
      );
    });

    test('survives an empty corpus', () {
      final dossier = const EvidenceRanker().rank(
        topic: 'nothing',
        queries: const [],
        documents: const [],
      );

      expect(dossier.isEmpty, isTrue);
      expect(dossier.toPromptBlock(), isEmpty);
    });
  });

  group('dossier serialisation', () {
    test('round-trips through JSON and exposes a prompt block', () {
      final dossier = const EvidenceRanker().rank(
        topic: 'solar forecasting',
        queries: ['solar forecasting accuracy'],
        documents: [
          _document(
            '${_filler('irradiance', 210)} RMSE 0.31 and p < 0.05 confirm the '
            'gain.',
          ),
        ],
      );

      final restored = EvidenceDossier.fromJson(dossier.toJson());

      expect(restored.chunks, hasLength(1));
      expect(restored.chunks.first.source, dossier.chunks.first.source);
      expect(restored.words, dossier.words);
      final block = restored.toPromptBlock(isEnglish: true);
      expect(block, contains('FULL-TEXT HARVEST DOSSIER'));
      expect(block, contains('[H1]'));
      expect(block, contains('ar5iv · 2401.01234'));
    });
  });

  group('Map-Reduce synthesis', () {
    EvidenceDossier bigDossier() => const EvidenceRanker().rank(
      topic: 'solar forecasting',
      queries: ['solar forecasting accuracy'],
      documents: [
        for (var index = 0; index < 6; index++)
          _document(
            '${_filler('metric$index', 250)} source $index reports RMSE 0.1$index.',
            channel: 'doaj',
            source: 'DOAJ · $index',
          ),
      ],
    );

    test('maps every batch and reduces the summaries', () async {
      final prompts = <String>[];
      final digest =
          await const FullTextSynthesizer(
            batchSize: 2,
            maxReduceWords: 3,
          ).synthesize(
            dossier: bigDossier(),
            isEnglish: true,
            complete: (system, user) async {
              prompts.add(user);
              return 'condensed findings block ${prompts.length} with [H1] marker';
            },
          );

      expect(prompts.length, greaterThanOrEqualTo(4));
      expect(prompts.last, contains('Reduce the Map summaries'));
      expect(digest, contains('FULL-TEXT HARVEST DOSSIER'));
      expect(digest, contains('condensed findings block'));
    });

    test(
      'falls back to the deterministic dossier when the model fails',
      () async {
        final digest =
            await const FullTextSynthesizer(
              batchSize: 2,
              maxReduceWords: 3,
            ).synthesize(
              dossier: bigDossier(),
              isEnglish: true,
              complete: (system, user) async =>
                  throw StateError('provider down'),
            );

        expect(digest, contains('FULL-TEXT HARVEST DOSSIER'));
        expect(digest, contains('[H1]'));
      },
    );

    test('skips the LLM entirely for a small dossier', () async {
      var calls = 0;
      final digest = await const FullTextSynthesizer().synthesize(
        dossier: const EvidenceRanker().rank(
          topic: 'small',
          queries: const ['small'],
          documents: [_document(_filler('tiny', 210))],
        ),
        isEnglish: false,
        complete: (system, user) async {
          calls++;
          return 'never used';
        },
      );

      expect(calls, 0);
      expect(digest, contains('FULL-TEXT HARVEST DOSSIER'));
      expect(digest, isNot(contains('never used')));
    });
  });
}
