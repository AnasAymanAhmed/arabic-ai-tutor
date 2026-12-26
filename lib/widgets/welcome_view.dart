import 'package:flutter/material.dart';
import '../models/curriculum.dart';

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
        ? 'صباح الخير، جاهز نبدأ؟ ✨'
        : hour < 18
            ? 'نبدأ منين؟ ✨'
            : 'مساء الخير يا بطل، هنذاكر إيه؟ ✨';
    final greetings = [
      timeGreeting,
      'نبدأ منين؟ ✨',
      'مساء الخير يا بطل، هنذاكر إيه؟ ✨',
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
    final gradient = LinearGradient(
      colors: [
        const Color(0xFF67E8F9),
        const Color(0xFF60A5FA),
        const Color(0xFFA78BFA),
      ],
    );
    final questions = _questions.take(3).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.92, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutCubic,
            builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(17),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.surface,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF60A5FA).withValues(alpha: 0.30),
                        blurRadius: 32,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: ShaderMask(
                    shaderCallback: (bounds) => gradient.createShader(bounds),
                    child: const Icon(Icons.auto_awesome_rounded, size: 36, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 24),
                ShaderMask(
                  shaderCallback: (bounds) => gradient.createShader(bounds),
                  child: Text(
                    _greeting,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                        ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _subtitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.7,
                      ),
                ),
                const SizedBox(height: 28),
                for (var index = 0; index < questions.length; index++) ...[
                  if (index > 0) const Divider(height: 1),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => widget.onQuestionSelected(questions[index]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                      child: Row(
                        children: [
                          Icon(
                            [
                              Icons.lightbulb_outline_rounded,
                              Icons.menu_book_outlined,
                              Icons.psychology_alt_outlined,
                            ][index],
                            size: 20,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              questions[index],
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurface,
                                  ),
                            ),
                          ),
                          Icon(Icons.arrow_forward_rounded, size: 18, color: colorScheme.onSurfaceVariant),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
