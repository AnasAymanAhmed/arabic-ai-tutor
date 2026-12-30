import 'package:arabic_ai_tutor/features/math_sheet/math_sheet.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('MathSolution.parse', () {
    test('reads the structured JSON answer', () {
      const raw = '''
{"topic":"Linear equations","given":["2x + 5 = 17"],"required":"Find x","formula":"ax + b = c","steps":[{"en":"2x = 12","ar":"نطرح 5 من الطرفين"},{"en":"x = 6","ar":"نقسم على 2"}],"answer":"x = 6","note":"check by substitution"}
''';

      final solution = MathSolution.parse(raw);

      expect(solution.topic, 'Linear equations');
      expect(solution.given, ['2x + 5 = 17']);
      expect(solution.required, 'Find x');
      expect(solution.formula, 'ax + b = c');
      expect(solution.steps, hasLength(2));
      expect(solution.steps.first.expression, '2x = 12');
      expect(solution.steps.first.note, 'نطرح 5 من الطرفين');
      expect(solution.answer, 'x = 6');
      expect(solution.note, 'check by substitution');
      expect(solution.isEmpty, isFalse);
    });

    test('tolerates code fences around the JSON payload', () {
      const raw = '```json\n{"steps":[{"en":"x = 7","ar":"الناتج"}],"answer":"x = 7"}\n```';

      final solution = MathSolution.parse(raw);

      expect(solution.steps, hasLength(1));
      expect(solution.steps.single.expression, 'x = 7');
      expect(solution.answer, 'x = 7');
    });

    test('falls back to numbered lines when the model replies with text', () {
      const raw = '1. 2x = 12\n2) x = 6';

      final solution = MathSolution.parse(raw);

      expect(solution.steps.map((step) => step.expression), ['2x = 12', 'x = 6']);
      expect(solution.answer, isEmpty);
    });
  });

  group('MathSolution.fromReply', () {
    test('maps a sectioned Arabic reply into the sheet fields', () {
      const reply = '''
## حل المعادلة
المعطيات:
- 2x + 5 = 17
المطلوب: إيجاد قيمة x
القانون: ax + b = c
الخطوات:
1. 2x = 12
2. x = 6
الإجابة: x = 6
ملاحظة: تحقق بالتعويض
''';

      final solution = MathSolution.fromReply(reply);

      expect(solution.topic, 'حل المعادلة');
      expect(solution.given, ['2x + 5 = 17']);
      expect(solution.required, 'إيجاد قيمة x');
      expect(solution.formula, 'ax + b = c');
      expect(solution.steps.map((step) => step.expression), ['2x = 12', 'x = 6']);
      expect(solution.answer, 'x = 6');
      expect(solution.note, 'تحقق بالتعويض');
    });

    test('keeps unlabelled equation lines as steps and picks the last answer', () {
      const reply = '''
حل المعادلة:
2x + 5 = 17
2x = 12
x = 6
''';

      final solution = MathSolution.fromReply(reply);

      expect(solution.steps.map((step) => step.expression), [
        '2x + 5 = 17',
        '2x = 12',
        'x = 6',
      ]);
      expect(solution.answer, 'x = 6');
    });

    test('reads the English answer keyword', () {
      const reply = '''
Given: 2x + 5 = 17
Steps:
1. 2x = 12
2. x = 6
Therefore: x = 6
''';

      final solution = MathSolution.fromReply(reply);

      expect(solution.given, ['2x + 5 = 17']);
      expect(solution.steps, hasLength(2));
      expect(solution.answer, 'x = 6');
    });

    test('drops markdown emphasis and bullet markers', () {
      const reply = '''
**الخطوات:**
- **2x = 12**
- **x = 6**
''';

      final solution = MathSolution.fromReply(reply);

      expect(solution.steps.map((step) => step.expression), ['2x = 12', 'x = 6']);
    });
  });

  group('MathSheetSettings', () {
    test('round-trips through JSON', () {
      const settings = MathSheetSettings(
        language: MathSheetLanguage.dualSide,
        detail: MathSheetDetail.detailed,
        paper: MathSheetPaper.classic,
        hand: MathSheetHand.handwriting,
        margin: MathSheetMargin.blue,
        ink: MathSheetInk.black,
        arabicNumerals: true,
        showRings: false,
        headerTitle: 'Steps',
        fontSize: 18,
        templatePath: '/tmp/sheet.png',
      );

      final restored = MathSheetSettings.fromJson(settings.toJson());

      expect(restored.language, MathSheetLanguage.dualSide);
      expect(restored.detail, MathSheetDetail.detailed);
      expect(restored.paper, MathSheetPaper.classic);
      expect(restored.hand, MathSheetHand.handwriting);
      expect(restored.margin, MathSheetMargin.blue);
      expect(restored.ink, MathSheetInk.black);
      expect(restored.arabicNumerals, isTrue);
      expect(restored.showRings, isFalse);
      expect(restored.headerTitle, 'Steps');
      expect(restored.fontSize, 18);
      expect(restored.templatePath, '/tmp/sheet.png');
      expect(restored.rendersHandwriting, isTrue);
    });

    test('ignores unknown values and keeps the defaults', () {
      final restored = MathSheetSettings.fromJson(<String, dynamic>{
        'language': 'unknown-language',
        'paper': 'unknown-paper',
      });

      expect(restored.language, MathSheetLanguage.followQuestion);
      expect(restored.paper, MathSheetPaper.notebook);
      expect(restored.headerTitle, 'خطوات الحل');
    });

    test('persists through the store', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const settings = MathSheetSettings(
        language: MathSheetLanguage.english,
        fontSize: 13,
      );

      await MathSheetSettingsStore.save(settings);
      final loaded = await MathSheetSettingsStore.load();

      expect(loaded.language, MathSheetLanguage.english);
      expect(loaded.fontSize, 13);
    });
  });

  group('MathSheetPdf', () {
    const solution = MathSolution(
      topic: 'Linear equations',
      given: ['2x + 5 = 17'],
      required: 'Find x',
      formula: 'ax + b = c',
      steps: [MathStep(expression: 'x = 6', note: 'نقسم على 2')],
      answer: 'x = 6',
      note: 'تحقق بالتعويض',
    );

    test('builds an RTL HTML document with every visible section', () {
      final html = MathSheetPdf.buildHtml(
        solution: solution,
        settings: const MathSheetSettings(),
      );

      expect(html, contains('dir="rtl"'));
      expect(html, contains('خطوات الحل'));
      expect(html, contains('المعطيات'));
      expect(html, contains('الإجابة النهائية'));
      expect(html, contains('x = 6'));
      expect(html, contains('تحقق بالتعويض'));
    });

    test('switches to English labels and hides disabled sections', () {
      final html = MathSheetPdf.buildHtml(
        solution: solution,
        settings: const MathSheetSettings(
          language: MathSheetLanguage.english,
          showGiven: false,
          showNote: false,
        ),
      );

      expect(html, contains('dir="ltr"'));
      expect(html, contains('Steps'));
      expect(html, contains('Final answer'));
      expect(html, isNot(contains('المعطيات')));
      expect(html, isNot(contains('تحقق بالتعويض')));
    });

    test('sanitises the exported file name', () {
      const messy = MathSolution(topic: 'Solve: x/2 = 4?');
      expect(MathSheetPdf.fileName(messy), 'Math_Solve_x_2_4.pdf');
      expect(
        MathSheetPdf.fileName(const MathSolution()),
        'Math_Solution.pdf',
      );
    });
  });

  group('زر الثلاث نقاط', () {
    testWidgets('opens the math sheet from a chat reply', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              msg: {
                'role': 'ai',
                'modelId': 'curriculum-mode',
                'text': 'الخطوات:\n1. 2x = 12\n2. x = 6\nالإجابة: x = 6',
              },
              isLastAi: true,
              isLoading: false,
              onEdit: () {},
              onRegenerate: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('المزيد'));
      await tester.pumpAndSettle();
      expect(find.text('ورقة ماث'), findsOneWidget);

      await tester.tap(find.text('ورقة ماث'));
      await tester.pumpAndSettle();

      expect(find.text('ورقة الماث'), findsOneWidget);
      expect(find.text('خطوات الحل'), findsOneWidget);
      expect(find.textContaining('x = 6'), findsWidgets);
    });
  });

  group('MathNotebookSheet', () {
    Future<void> pumpSheet(
      WidgetTester tester, {
      required MathSolution solution,
      required MathSheetSettings settings,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 420,
                height: 594,
                child: MathNotebookSheet(solution: solution, settings: settings),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const solution = MathSolution(
      topic: 'Linear equations',
      given: ['2x + 5 = 17'],
      required: 'Find x',
      formula: 'ax + b = c',
      steps: [
        MathStep(expression: '2x = 12', note: 'نطرح 5 من الطرفين'),
        MathStep(expression: 'x = 6', note: 'نقسم على 2'),
      ],
      answer: 'x = 6',
      note: 'تحقق بالتعويض',
    );

    testWidgets('renders every section in Arabic', (tester) async {
      await pumpSheet(
        tester,
        solution: solution,
        settings: const MathSheetSettings(),
      );

      expect(find.text('خطوات الحل'), findsOneWidget);
      expect(find.text('المعطيات'), findsOneWidget);
      expect(find.text('الخطوات'), findsOneWidget);
      expect(find.textContaining('x = 6'), findsWidgets);
      expect(find.textContaining('نطرح 5 من الطرفين'), findsOneWidget);
    });

    testWidgets('hides disabled sections', (tester) async {
      await pumpSheet(
        tester,
        solution: solution,
        settings: const MathSheetSettings(
          showGiven: false,
          showFormula: false,
          showNote: false,
        ),
      );

      expect(find.text('المعطيات'), findsNothing);
      expect(find.text('القانون'), findsNothing);
      expect(find.textContaining('تحقق بالتعويض'), findsNothing);
      expect(find.text('الخطوات'), findsOneWidget);
    });

    testWidgets('shows the Arabic side note in the dual language mode',
        (tester) async {
      await pumpSheet(
        tester,
        solution: solution,
        settings: const MathSheetSettings(
          language: MathSheetLanguage.dualSide,
        ),
      );

      expect(find.textContaining('نطرح 5 من الطرفين'), findsOneWidget);
      expect(find.textContaining('2x = 12'), findsOneWidget);
    });
  });
}
