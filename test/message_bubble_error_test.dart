import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';

void main() {
  testWidgets('shows the retry action for an explicitly marked error', (
    tester,
  ) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            msg: {'role': 'ai', 'text': 'تعذر الاتصال', 'isError': true},
            isLastAi: true,
            isLoading: false,
            onEdit: () {},
            onRegenerate: () => retried = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تعذر إتمام الطلب'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    expect(retried, isTrue);
  });
}
