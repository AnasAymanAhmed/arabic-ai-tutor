import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';

void main() {
  testWidgets('shows plan approval actions only on research plans', (
    tester,
  ) async {
    var started = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {
              'role': 'ai',
              'modelId': 'research-mode',
              'text': '1. مقدمة\n2. النتائج',
              'researchPlanPending': true,
            },
            isLastAi: true,
            isLoading: false,
            onEdit: () {},
            onRegenerate: () {},
            onResearchAction: (action) => started = action == 'execute-plan',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ابدأ تنفيذ البحث'), findsOneWidget);
    expect(find.text('تعديل الخطة'), findsOneWidget);
    await tester.tap(find.text('ابدأ تنفيذ البحث'));
    expect(started, isTrue);
  });

  testWidgets('renders fenced research code in a copyable language card', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {
              'role': 'ai',
              'modelId': 'research-mode',
              'text': '```python\nprint("hello")\n```',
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

    expect(find.text('python'), findsOneWidget);
    expect(find.text('نسخ كود Python'), findsOneWidget);
    expect(find.text('نسخ البحث كاملاً نظيفاً'), findsOneWidget);
  });

  testWidgets('renders blockquotes as callouts and tables as horizontal content', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {
              'role': 'ai',
              'modelId': 'research-mode',
              'text': '> قانون مهم\n\n| العمود الأول | العمود الثاني |\n| --- | --- |\n| قيمة طويلة | قيمة ثانية |',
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

    expect(find.byIcon(Icons.format_quote_rounded), findsOneWidget);
    expect(find.text('قانون مهم'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MessageBubble),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SingleChildScrollView &&
              widget.scrollDirection == Axis.horizontal,
        ),
      ),
      findsWidgets,
    );
  });

  testWidgets('offers response modification only for online or research replies', (
    tester,
  ) async {
    String? selectedAction;
    Future<void> showMessage(String modelId) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              msg: {'role': 'ai', 'modelId': modelId, 'text': 'إجابة'},
              isLastAi: true,
              isLoading: false,
              onEdit: () {},
              onRegenerate: () {},
              onModifyResponse: (action) => selectedAction = action,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await showMessage('general-mode');
    expect(find.byTooltip('تعديل الرد'), findsOneWidget);
    await tester.tap(find.byTooltip('تعديل الرد'));
    await tester.pumpAndSettle();
    expect(find.text('لخّصه في نقاط'), findsOneWidget);
    expect(find.text('اشرحه بتفصيل أكتر'), findsOneWidget);
    expect(find.text('بسّطه أكتر'), findsOneWidget);
    await tester.tap(find.text('بسّطه أكتر'));
    await tester.pumpAndSettle();
    expect(selectedAction, 'simplify');

    await showMessage('research-mode');
    expect(find.byTooltip('تعديل الرد'), findsOneWidget);
    await showMessage('offline-model');
    expect(find.byTooltip('تعديل الرد'), findsNothing);
    await showMessage('debate-mode');
    expect(find.byTooltip('تعديل الرد'), findsNothing);
  });

  testWidgets('keeps the research chat compact and hides the source list', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {
              'role': 'ai',
              'modelId': 'research-mode',
              'text': '# خطة البحث\n1. الإطار النظري',
              'researchPackage': {
                'plan': {'title': 'خطة البحث'},
                'cards': [
                  {
                    'number': 1,
                    'title': 'عنوان المصدر الأول',
                    'uri':
                        'https://ar.wikipedia.org/wiki/%D8%A7%D9%84%D8%AA%D8%BA%D9%8A%D8%B1',
                    'kind': 'snippet',
                    'excerpt': 'مقتطف من المصدر',
                  },
                ],
                'gaps': <String>[],
                'conflicts': <String>[],
              },
              'researchSources': [
                {
                  'title': 'عنوان المصدر الأول',
                  'uri': 'https://ar.wikipedia.org/wiki/%D8%A7%D9%84%D8%AA%D8%BA%D9%8A%D8%B1',
                },
              ],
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

    expect(find.text('درج الأدلة البحثي (1)'), findsOneWidget);
    expect(find.text('عنوان المصدر الأول'), findsNothing);

    await tester.tap(find.text('درج الأدلة البحثي (1)'));
    await tester.pumpAndSettle();
    expect(find.text('عنوان المصدر الأول'), findsOneWidget);
  });

  testWidgets('renders Academic HIGH direct-to-PDF document card cleanly', (
    tester,
  ) async {
    String? triggeredAction;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {
              'role': 'ai',
              'modelId': 'research-mode',
              'researchPath': 'academic',
              'researchDepth': 'high',
              'researchDirectPdf': true,
              'researchDocumentTitle': 'Hierarchical Bayesian Forecasting',
              'researchPageCount': 24,
              'researchAbstract':
                  'This paper formulates a unified hierarchical Bayesian framework.',
              'text':
                  'This paper formulates a unified hierarchical Bayesian framework.',
              'researchSources': [
                {
                  'title': 'Bayesian Structural Time Series',
                  'uri': 'https://example.org/bsts',
                },
              ],
              'researchExport': {
                'path': '/tmp/sample.pdf',
                'name': 'sample.pdf',
                'format': 'pdf',
              },
            },
            isLastAi: true,
            isLoading: false,
            onEdit: () {},
            onRegenerate: () {},
            onResearchAction: (action) => triggeredAction = action,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Academic HIGH'), findsOneWidget);
    expect(find.text('24 صفحة'), findsOneWidget);
    expect(find.text('1 مصدر موثق'), findsOneWidget);
    expect(find.text('Hierarchical Bayesian Forecasting'), findsOneWidget);
    expect(find.text('PDF قياسي'), findsOneWidget);
    expect(find.text('PDF فاخر'), findsOneWidget);
    expect(find.text('تحميل Word (.doc)'), findsOneWidget);
    expect(find.text('عرض المصادر'), findsOneWidget);
    // The old PDF sheet trigger and the "open saved file" shortcut are gone.
    expect(find.text('تحميل / فتح ملف PDF'), findsNothing);
    expect(find.text('فتح الملف المحفوظ'), findsNothing);

    // Both PDF buttons export their own template directly.
    await tester.tap(find.text('PDF قياسي'));
    expect(triggeredAction, 'export-pdf-standard');

    await tester.tap(find.text('PDF فاخر'));
    expect(triggeredAction, 'export-pdf-luxury');

    await tester.tap(find.text('تحميل Word (.doc)'));
    expect(triggeredAction, 'export-word');
  });

  testWidgets('never stops the academic deep path for a manual approval', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {
              'role': 'ai',
              'modelId': 'research-mode',
              'researchPath': 'academic',
              'researchDepth': 'high',
              'text': '# Research Plan',
              'researchPlanPending': true,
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

    // The three engines run back to back, so no approval button is offered.
    expect(find.text('اعتماد الخطة وبدء البحث'), findsNothing);
    expect(find.text('ابدأ تنفيذ البحث'), findsNothing);
    expect(find.text('اعتماد الخطة والمصادر (بدء الكتابة)'), findsNothing);
  });

  testWidgets('keeps the approval gate on the school path', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {
              'role': 'ai',
              'modelId': 'research-mode',
              'researchPath': 'school',
              'researchDepth': 'medium',
              'text': '# خطة البحث',
              'researchPlanPending': true,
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

    expect(find.text('ابدأ تنفيذ البحث'), findsOneWidget);
  });
}
