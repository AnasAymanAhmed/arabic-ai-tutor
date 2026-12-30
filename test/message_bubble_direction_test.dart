import 'package:arabic_ai_tutor/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

const _englishReply = '''
# Solving the equation

1. Subtract 5 from both sides: 2x = 12.
2. Divide both sides by 2.

Therefore x = 6.
''';

const _arabicReply = '''
## حل المعادلة

٢س + ٥ = ١٧

اطرح ٥ من الطرفين ثم اقسم على ٢.
''';

Widget _app(String reply) {
  return MaterialApp(
    theme: ThemeData(brightness: Brightness.dark),
    home: Scaffold(
      body: MessageBubble(
        msg: {'role': 'assistant', 'text': reply, 'modelId': 'gemini'},
        isLastAi: true,
        isLoading: false,
        onEdit: () {},
        onRegenerate: () {},
      ),
    ),
    builder: (context, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
  );
}

void main() {
  testWidgets('English reply paragraphs stay LTR and fill the bubble', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_englishReply));
    await tester.pumpAndSettle();

    final bodies = find.byType(MarkdownBody);
    expect(bodies, findsWidgets);
    for (final element in bodies.evaluate()) {
      expect(Directionality.of(element), TextDirection.ltr);
    }

    final widths = <double>{
      for (var index = 0; index < bodies.evaluate().length; index++)
        tester.getSize(bodies.at(index)).width,
    };
    expect(
      widths,
      hasLength(1),
      reason: 'shrink-wrapped paragraphs would float to the right edge',
    );
  });

  testWidgets('Arabic reply paragraphs stay RTL', (tester) async {
    await tester.pumpWidget(_app(_arabicReply));
    await tester.pumpAndSettle();

    final bodies = find.byType(MarkdownBody);
    expect(bodies, findsWidgets);
    for (final element in bodies.evaluate()) {
      expect(Directionality.of(element), TextDirection.rtl);
    }
  });
}
