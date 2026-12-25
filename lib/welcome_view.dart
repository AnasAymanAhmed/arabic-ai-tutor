import 'package:flutter/material.dart';

class WelcomeView extends StatelessWidget {
  final ValueChanged<String> onQuestionSelected;

  const WelcomeView({super.key, required this.onQuestionSelected});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.85, end: 1.0),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutBack,
        builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [colorScheme.primary, colorScheme.tertiary]),
              ),
              child: Icon(Icons.auto_awesome, size: 42, color: colorScheme.onPrimary),
            ),
            const SizedBox(height: 16),
            Text(
              'أهلاً بك يا بطل أولى ثانوي',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text('اختر النموذج من الأعلى وابدأ المذاكرة',
                style: TextStyle(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                'اشرح لي كان وأخواتها باختصار',
                'اختبرني في الأدب الجاهلي',
                'لخص درس الاستعارة',
              ].map((question) {
                return ActionChip(
                  backgroundColor: colorScheme.secondaryContainer,
                  labelStyle: TextStyle(color: colorScheme.onSecondaryContainer),
                  label: Text(question),
                  onPressed: () => onQuestionSelected(question),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
