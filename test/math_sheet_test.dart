import 'package:arabic_ai_tutor/features/math_sheet/math_sheet.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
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
      const raw =
          '```json\n{"steps":[{"en":"x = 7","ar":"الناتج"}],"answer":"x = 7"}\n```';

      final solution = MathSolution.parse(raw);

      expect(solution.steps, hasLength(1));
      expect(solution.steps.single.expression, 'x = 7');
      expect(solution.answer, 'x = 7');
    });

    test('falls back to numbered lines when the model replies with text', () {
      const raw = '1. 2x = 12\n2) x = 6';

      final solution = MathSolution.parse(raw);

      expect(solution.steps.map((step) => step.expression), [
        '2x = 12',
        'x = 6',
      ]);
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

      // The topic comes from the student's question, not from the reply body.
      expect(solution.topic, isEmpty);
      expect(solution.given, ['2x + 5 = 17']);
      expect(solution.required, 'إيجاد قيمة x');
      expect(solution.formula, 'ax + b = c');
      // The final answer lives in its own box, never as a numbered step.
      expect(solution.steps.map((step) => step.expression), ['2x = 12']);
      expect(solution.answer, 'x = 6');
      expect(solution.note, 'تحقق بالتعويض');
    });

    test(
      'keeps unlabelled equation lines as steps and picks the last answer',
      () {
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
        ]);
        expect(solution.answer, 'x = 6');
      },
    );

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
      expect(solution.steps, hasLength(1));
      expect(solution.answer, 'x = 6');
    });

    test('keeps the reply order and never numbers a sub heading', () {
      const reply = r'''
**المعطيات:**
- AC = 6
- AB = 8

**خطوات الحل:**

**Step 1:** نستخدم نظرية منصف الزاوية

$$ \frac{AC}{AB} = \frac{CD}{DB} $$

**Step 2:** نعوض بالقيم

$$ DB = 4 \text{ cm} $$

**الإجابة:** CB = 7 cm
''';

      final solution = MathSolution.fromReply(reply);

      expect(solution.given, ['AC = 6', 'AB = 8']);
      expect(solution.steps.map((step) => step.expression), [
        r'$$ \frac{AC}{AB} = \frac{CD}{DB} $$',
        r'$$ DB = 4 \text{ cm} $$',
      ]);
      expect(solution.steps.first.note, 'نستخدم نظرية منصف الزاوية');
      expect(solution.answer, 'CB = 7 cm');
      expect(solution.topic, isEmpty);
    });

    test('drops markdown emphasis and bullet markers', () {
      const reply = '''
**الخطوات:**
- **2x = 12**
- **2x = 12**
''';

      final solution = MathSolution.fromReply(reply);

      expect(solution.steps.map((step) => step.expression), [
        '2x = 12',
        '2x = 12',
      ]);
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
        instructions: 'اكتب القانون قبل التعويض',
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
      expect(restored.instructions, 'اكتب القانون قبل التعويض');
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

  group('MathSheetSettingsPanel', () {
    testWidgets('drops the switches and keeps a free-form instructions box', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: MathSheetSettingsPanel()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.byType(DropdownButtonFormField<Object>), findsNothing);
      expect(find.text('لغة الورقة'), findsOneWidget);
      expect(find.text('تعليمات الورقة'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'تعليمات الورقة'),
        'اكتب القانون قبل التعويض',
      );
      await tester.pumpAndSettle();

      final saved = await MathSheetSettingsStore.load();
      expect(saved.instructions, 'اكتب القانون قبل التعويض');
    });
  });

  group('MathSheetImage', () {
    const solution = MathSolution(
      topic: 'Linear equations',
      given: ['2x + 5 = 17'],
      steps: [MathStep(expression: 'x = 6', note: 'نقسم على 2')],
      answer: 'x = 6',
    );

    test('sanitises the exported image name', () {
      const messy = MathSolution(topic: 'Solve: x/2 = 4?');
      expect(MathSheetImage.fileName(messy), 'Math_Solve_x_2_4');
      expect(MathSheetImage.fileName(const MathSolution()), 'Math_Solution');
      expect(MathSheetImage.fileName(solution), 'Math_Linear_equations');
    });

    testWidgets('captures the sheet as PNG bytes', (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: const SizedBox(
              width: 200,
              height: 100,
              child: ColoredBox(color: Color(0xFF123456)),
            ),
          ),
        ),
      );
      final bytes = await tester.runAsync(() => MathSheetImage.capture(key));
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(100));
      expect(bytes.sublist(1, 4), equals(<int>[0x50, 0x4E, 0x47]));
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
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: 420,
                child: MathNotebookSheet(
                  solution: solution,
                  settings: settings,
                ),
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
      // The header already says «خطوات الحل», so «الخطوات» is never repeated.
      expect(find.text('الخطوات'), findsNothing);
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
      expect(find.text('خطوات الحل'), findsOneWidget);
    });

    testWidgets('shows the Arabic side note in the dual language mode', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        solution: solution,
        settings: const MathSheetSettings(language: MathSheetLanguage.dualSide),
      );

      expect(find.textContaining('نطرح 5 من الطرفين'), findsOneWidget);
      expect(find.textContaining('2x = 12'), findsOneWidget);
    });

    testWidgets('follows an English question into an LTR English sheet', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        solution: const MathSolution(
          steps: [
            MathStep(expression: 'x = 6', note: 'Divide both sides by 2'),
          ],
          answer: 'x = 6',
        ),
        settings: const MathSheetSettings(
          language: MathSheetLanguage.followQuestion,
        ),
      );

      expect(find.textContaining('Final answer'), findsOneWidget);
      final direction = tester.widget<Directionality>(
        find
            .descendant(
              of: find.byType(MathNotebookSheet),
              matching: find.byType(Directionality),
            )
            .first,
      );
      expect(direction.textDirection, TextDirection.ltr);
    });

    testWidgets('keeps an Arabic solution RTL in follow-question mode', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        solution: solution,
        settings: const MathSheetSettings(
          language: MathSheetLanguage.followQuestion,
        ),
      );

      expect(find.text('المعطيات'), findsOneWidget);
      final direction = tester.widget<Directionality>(
        find
            .descendant(
              of: find.byType(MathNotebookSheet),
              matching: find.byType(Directionality),
            )
            .first,
      );
      expect(direction.textDirection, TextDirection.rtl);
    });

    testWidgets('renders bare LaTeX commands through Math.tex', (tester) async {
      await pumpSheet(
        tester,
        solution: const MathSolution(
          steps: [
            MathStep(
              expression: r'\overline{AB} \parallel \overline{CD}',
              note: r'\triangle ABC',
            ),
          ],
          answer: r'\overrightarrow{AB} = 2 \text{ cm}',
        ),
        settings: const MathSheetSettings(language: MathSheetLanguage.english),
      );

      expect(find.byType(Math), findsWidgets);
      expect(find.textContaining(r'\overline{AB}'), findsNothing);
      expect(find.textContaining(r'\triangle'), findsNothing);
    });

    testWidgets('grows naturally instead of shrinking with FittedBox', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        solution: solution,
        settings: const MathSheetSettings(fontSize: 18),
      );

      expect(find.byType(FittedBox), findsNothing);
      expect(find.byType(AspectRatio), findsNothing);
      final text = tester.widget<Text>(find.text('خطوات الحل'));
      expect(text.style?.fontSize, 22);
    });
  });
}
