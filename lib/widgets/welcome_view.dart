import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/curriculum.dart';
import '../models/curriculum_subject.dart';

class WelcomeView extends StatefulWidget {
  final ValueChanged<String> onQuestionSelected;
  final String modelType;
  final CurriculumSubject subject;

  const WelcomeView({
    super.key,
    required this.onQuestionSelected,
    required this.modelType,
    required this.subject,
  });

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView> {
  late String _greeting;
  late String _subtitle;
  late List<String> _questions;

  @override
  void initState() {
    super.initState();
    _initializeContent();
  }

  @override
  void didUpdateWidget(covariant WelcomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.modelType != widget.modelType || oldWidget.subject.id != widget.subject.id) {
      _initializeContent();
    }
  }

  void _initializeContent() {
    final hour = DateTime.now().hour;
    final timeGreeting = hour < 12
        ? 'صباح الخير، جاهز نبدأ؟ ✨'
        : hour < 18
            ? 'نبدأ منين النهارده؟ ✨'
            : 'مساء الخير يا بطل، هنذاكر إيه؟ ✨';
    final greetings = [
      timeGreeting,
      'نبدأ منين؟ ✨',
      'جاهز تتفوق النهارده؟ ✨',
    ]..shuffle();
    final subtitles = [
      'اسألني في المنهج أو صوّر أي مسألة وهنحلها سوا',
      'اختار سؤال سريع من تحت أو اكتب سؤالك هنا',
      'خلينا ننجز دروس النهارده خطوة بخطوة',
    ]..shuffle();
    _greeting = greetings.first;
    _subtitle = subtitles.first;
    _questions = switch (widget.modelType) {
      'debate-mode' => const ['heritage', 'achieve', 'ancient', 'improve'],
      'curriculum-mode' => _curriculumQuestions(),
      'offline-model' => const [
          'اشرح لي مفهومًا مهمًا في المادة باختصار',
          'What is one key idea I should understand in this subject?',
          'حل المسألة في الصورة خطوة بخطوة',
          'اختبرني بسؤال قصير في المادة',
        ],
      _ => const [
          'اشرح لي فكرة صعبة بطريقة بسيطة',
          'What is the difference between a fact and an opinion?',
          'ساعدني أراجع أهم نقاط الدرس',
          'اختبرني بسؤال قصير في أي مادة',
        ],
    };
  }

  List<String> _curriculumQuestions() {
    final subject = widget.subject;
    if (subject.id == 'english') {
      return const [
        'What is the difference between Past Simple and Past Continuous?',
        'What does the word heritage mean?',
        'اشرح لي قاعدة لغوية من المنهج',
        'اختبرني في كلمات الوحدة',
      ];
    }
    if (subject.id == 'math') {
      return const [
        'How do I solve a linear equation?',
        'اشرح لي فكرة الدوال في الرياضيات',
        'حل مسألة رياضيات خطوة بخطوة',
        'اختبرني في درس من المنهج',
      ];
    }
    if (subject.id == 'science') {
      return const [
        'Explain one important idea from this science subject.',
        'ما الفرق بين المخلوط والمركب؟',
        'اشرح لي درسًا من العلوم ببساطة',
        'اختبرني في معلومة علمية',
      ];
    }
    return [
      'اشرح لي أهم فكرة في مادة ${subject.arabicName}',
      'ساعدني أفهم درسًا صعبًا في ${subject.arabicName}',
      'لخّص لي أهم نقاط مادة ${subject.arabicName}',
      'اختبرني بسؤال قصير في ${subject.arabicName}',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gradient = LinearGradient(
      colors: isDark
          ? const [Color(0xFF67E8F9), Color(0xFF60A5FA), Color(0xFFA78BFA)]
          : const [Color(0xFF0284C7), Color(0xFF2563EB), Color(0xFF7C3AED)],
    );
    final questions = _questions;
    final icons = const [
      Icons.lightbulb_outline_rounded,
      Icons.menu_book_outlined,
      Icons.psychology_alt_outlined,
      Icons.public_outlined,
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutCubic,
            builder: (_, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, 14 * (1 - value)),
                child: Transform.scale(scale: 0.96 + 0.04 * value, child: child),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isDark ? const Color(0xFF172033) : Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF60A5FA).withValues(alpha: isDark ? 0.14 : 0.08),
                        blurRadius: 18,
                        spreadRadius: 0,
                      ),
                    ],
                  ),
                  child: ShaderMask(
                    shaderCallback: (bounds) => gradient.createShader(bounds),
                    child: const Icon(Icons.auto_awesome_rounded, size: 36, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 22),
                ShaderMask(
                  shaderCallback: (bounds) => gradient.createShader(bounds),
                  child: Text(
                    _greeting,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontFamily: 'Cairo',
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
                  textDirection: TextDirection.rtl,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontFamily: 'Cairo',
                        color: colorScheme.onSurfaceVariant,
                        height: 1.7,
                      ),
                ),
                const SizedBox(height: 28),
                for (var index = 0; index < questions.length; index++) ...[
                  if (index > 0) const SizedBox(height: 8),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 360 + index * 90),
                    curve: Curves.easeOutCubic,
                    builder: (_, value, child) => Opacity(
                      opacity: value,
                      child: Transform.translate(offset: Offset(0, 10 * (1 - value)), child: child),
                    ),
                    child: Material(
                      color: isDark
                          ? const Color(0xFF1E1F20)
                          : const Color(0xFFF0F4F9),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          widget.onQuestionSelected(questions[index]);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: colorScheme.primary.withValues(alpha: isDark ? 0.14 : 0.10),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  icons[index],
                                  size: 18,
                                  color: colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  questions[index],
                                  textDirection: TextDirection.rtl,
                                  textAlign: TextAlign.start,
                                  locale: const Locale('ar'),
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        fontFamily: 'Cairo',
                                        color: colorScheme.onSurface,
                                        fontWeight: FontWeight.w500,
                                        height: 1.55,
                                      ),
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                              ),
                            ],
                          ),
                        ),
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
