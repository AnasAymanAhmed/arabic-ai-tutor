import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/widgets/integrity_warning_dialog.dart';

void main() {
  testWidgets('lists every failure and requires an explicit decision', (
    tester,
  ) async {
    bool? decision;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  decision = await IntegrityWarningDialog.confirm(
                    context,
                    failures: const [
                      'القسم 6 — لا توجد كتلة شفرة PyMC.',
                      'الإحالات — متعارض=1، غير موثق=0.',
                    ],
                    warnings: const ['أُعيد تصنيف سطرين رقميين كمعايير قبول.'],
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('تحذير: البحث لم يجتز تدقيق النزاهة'), findsOneWidget);
    expect(find.text('القسم 6 — لا توجد كتلة شفرة PyMC.'), findsOneWidget);
    expect(find.text('الإحالات — متعارض=1، غير موثق=0.'), findsOneWidget);
    expect(find.text('أُعيد تصنيف سطرين رقميين كمعايير قبول.'), findsOneWidget);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(decision, isFalse, reason: 'cancel must not export');

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تصدير على أي حال'));
    await tester.pumpAndSettle();
    expect(decision, isTrue);
  });
}
