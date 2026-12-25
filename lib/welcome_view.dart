import 'package:flutter/material.dart';
import 'curriculum.dart';

class WelcomeView extends StatefulWidget {
  final ValueChanged<String> onQuestionSelected;

  const WelcomeView({super.key, required this.onQuestionSelected});

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView> {
  late final String _greeting;
  late final String _subtitle;
  late final List<String> _questions;

  @override
  void initState() {
    super.initState();
    final hour = DateTime.now().hour;
    final timeGreeting = hour < 12
        ? 'صباح الخير، جاهز نبدأ؟'
        : hour < 18
            ? 'يوم دراسي موفق! إيه خطتنا دلوقتي؟'
            : 'مساء الخير يا بطل، هنذاكر إيه النهارده؟';
    final greetings = [
      timeGreeting,
      'أهلاً بك، نبدأ منين؟',
      'أهلاً يا بطل، مستعد نكتشف حاجة جديدة؟',
    ]..shuffle();
    final subtitles = [
      'اسألني في المنهج أو صوّر أي مسألة وهنحلها سوا',
      'اختار سؤال سريع من تحت أو اكتب سؤالك هنا',
      'خلينا ننجز دروس النهارده خطوة بخطوة',
    ]..shuffle();
    _greeting = greetings.first;
    _subtitle = subtitles.first;
    _questions = AppCurriculum.randomStarterQuestions();
  }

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
              _greeting,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(_subtitle,
                style: TextStyle(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: _questions.map((question) {
                return ActionChip(
                  backgroundColor: colorScheme.secondaryContainer,
                  labelStyle: TextStyle(color: colorScheme.onSecondaryContainer),
                  label: Text(question),
                  onPressed: () => widget.onQuestionSelected(question),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
