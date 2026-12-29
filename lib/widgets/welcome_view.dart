import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/curriculum_subject.dart';
import '../models/curriculum_questions.dart';
import '../storage/app_storage.dart';

class WelcomeView extends StatefulWidget {
  final ValueChanged<String> onQuestionSelected;

  /// Optional: fills the input box instead of sending immediately.
  final ValueChanged<String>? onSuggestionFill;
  final String modelType;
  final CurriculumSubject subject;

  const WelcomeView({
    super.key,
    required this.onQuestionSelected,
    this.onSuggestionFill,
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
  bool _isLoadingCourseQuestions = false;
  bool _hasNoCourse = false;
  String? _courseLoadError;
  int _courseLoadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _initializeContent();
  }

  @override
  void didUpdateWidget(covariant WelcomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.modelType != widget.modelType ||
        oldWidget.subject.id != widget.subject.id) {
      _initializeContent();
    }
  }

  void _initializeContent() {
    _courseLoadGeneration++;
    if (widget.modelType == 'research-mode') {
      _greeting = 'مساحة بحثك تبدأ من هنا';
      _subtitle = 'اختر اتجاهًا سريعًا أو اكتب موضوعًا لاستكشاف مصادره وبناء بحثك خطوة بخطوة';
      _questions = const [
        'ابنِ خطة بحث محكّمة حول أثر التغير المناخي على الأمن الغذائي',
        'قارن بين نماذج السلاسل الزمنية البايزية في التنبؤ بالطلب',
        'ما الفجوات البحثية في تطبيقات الذكاء الاصطناعي في التعليم؟',
        'لخّص أحدث الأدلة حول جودة النوم وتأثيرها على التحصيل الدراسي',
      ];
      _isLoadingCourseQuestions = false;
      _hasNoCourse = false;
      _courseLoadError = null;
      return;
    }
    final hour = DateTime.now().hour;
    final timeGreeting = hour < 12
        ? 'صباح الخير، جاهز نبدأ؟ ✨'
        : hour < 18
            ? 'نبدأ منين النهارده؟ ✨'
            : 'مساء الخير يا بطل، هنذاكر إيه؟ ✨';
    final greetings = [timeGreeting, 'نبدأ منين؟ ✨', 'جاهز تتفوق النهارده؟ ✨']
      ..shuffle();
    final subtitles = [
      'اسألني في المنهج أو صوّر أي مسألة وهنحلها سوا',
      'اختار سؤال سريع من تحت أو اكتب سؤالك هنا',
      'خلينا ننجز دروس النهارده خطوة بخطوة',
    ]..shuffle();
    _greeting = greetings.first;
    _subtitle = subtitles.first;
    _questions = switch (widget.modelType) {
      'debate-mode' => const [
        'ما معنى كلمة Serendipity ومتى نستخدمها؟',
        'اشرح الفرق بين Affect و Effect بأمثلة قصيرة',
        'أعطني مرادفات عربية دقيقة لكلمة Resilience',
        'ما أصل كلمة Algorithm وكيف تطور معناها؟',
      ],
      'curriculum-mode' => const [],
      'offline-model' => const [
          'اشرح لي مفهومًا مهمًا في المادة باختصار',
          'What is one key idea I should understand in this subject?',
          'حل المسألة في الصورة خطوة بخطوة',
          'اختبرني بسؤال قصير في المادة',
        ],
      _ => const [
        'كيف تتنبأ تطبيقات الخرائط بحالة الازدحام لحظة بلحظة؟',
        'لماذا يختلف مذاق القهوة باختلاف طريقة تحضيرها؟',
        'ما العادات اليومية التي تساعد على بناء تركيز مستمر؟',
        'كيف تقلل الهواتف استهلاك البطارية عند تجميع الإشعارات؟',
        ],
    };
    _isLoadingCourseQuestions = widget.modelType == 'curriculum-mode';
    _hasNoCourse = false;
    _courseLoadError = null;
    if (widget.modelType == 'curriculum-mode') {
      unawaited(_loadCourseQuestions(widget.subject));
  }
    }

  Future<void> _loadCourseQuestions(CurriculumSubject subject) async {
    final generation = _courseLoadGeneration;
    try {
      final content = await AppStorage.getCourseContentForSubject(subject.id);
      if (!mounted || generation != _courseLoadGeneration) return;
      final questions = CurriculumQuestions.fromContent(content);
      setState(() {
        _questions = questions;
        _isLoadingCourseQuestions = false;
        _hasNoCourse = content.trim().isEmpty || questions.isEmpty;
      });
    } catch (error) {
      if (!mounted || generation != _courseLoadGeneration) return;
      setState(() {
        _isLoadingCourseQuestions = false;
        _courseLoadError = 'تعذر تحميل محتوى المنهج: $error';
      });
    }
  }

  void _retryCourseQuestions() {
    setState(() {
      _isLoadingCourseQuestions = true;
      _hasNoCourse = false;
      _courseLoadError = null;
    });
    unawaited(_loadCourseQuestions(widget.subject));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isResearch = widget.modelType == 'research-mode';
    final gradient = LinearGradient(
      colors: isDark
          ? isResearch
                ? const [Color(0xFF5EEAD4), Color(0xFF60A5FA), Color(0xFF818CF8)]
                : const [Color(0xFF67E8F9), Color(0xFF60A5FA), Color(0xFFA78BFA)]
          : isResearch
              ? const [Color(0xFF0F766E), Color(0xFF2563EB), Color(0xFF4F46E5)]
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
                child: Transform.scale(
                  scale: 0.96 + 0.04 * value,
                  child: child,
                ),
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
                        color: const Color(0xFF60A5FA)
                            .withValues(alpha: isDark ? 0.14 : 0.08),
                        blurRadius: 18,
                        spreadRadius: 0,
                      ),
                    ],
                  ),
                  child: ShaderMask(
                    shaderCallback: (bounds) => gradient.createShader(bounds),
                    child: Icon(
                      isResearch
                          ? Icons.science_outlined
                          : Icons.auto_awesome_rounded,
                      size: 36,
                      color: Colors.white,
                    ),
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
                if (_isLoadingCourseQuestions)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  )
                else if (_courseLoadError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Column(
                      children: [
                        Text(
                          _courseLoadError!,
                          textDirection: TextDirection.rtl,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colorScheme.error),
                        ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: _retryCourseQuestions,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  )
                else if (_hasNoCourse)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'لم يتم رفع منهج لهذه المادة بعد',
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (questions.isNotEmpty)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = questions.take(4).toList(growable: false);
                      const gap = 10.0;
                      final cardWidth = (constraints.maxWidth - gap) / 2;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (var index = 0; index < cards.length; index++)
                            TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: Duration(
                                milliseconds: 360 + index * 90,
                              ),
                              curve: Curves.easeOutCubic,
                              builder: (_, value, child) => Opacity(
                                opacity: value,
                                child: Transform.translate(
                                  offset: Offset(0, 10 * (1 - value)),
                                  child: child,
                                ),
                              ),
                              child: SizedBox(
                                width: cardWidth,
                                child: _SuggestionCard(
                                  label: cards[index],
                                  icon: icons[index % icons.length],
                                  isDark: isDark,
                                  gradient: gradient,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    widget.onQuestionSelected(cards[index]);
                                  },
                                  onLongPress: widget.onSuggestionFill == null
                                      ? null
                                      : () {
                                          HapticFeedback.selectionClick();
                                          widget.onSuggestionFill!(cards[index]);
                                        },
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact Gemini-style suggestion card. Tap sends the prompt, long-press
/// fills the composer so the learner can edit before sending.
class _SuggestionCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isDark;
  final LinearGradient gradient;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _SuggestionCard({
    required this.label,
    required this.icon,
    required this.isDark,
    required this.gradient,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final direction = RegExp(r'[\u0600-\u06FF]').hasMatch(label)
        ? TextDirection.rtl
        : TextDirection.ltr;
    return Material(
      color: isDark ? const Color(0xFF1E1F20) : const Color(0xFFF0F4F9),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          constraints: const BoxConstraints(minHeight: 108),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.32 : 0.5,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  gradient: gradient,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: Colors.white),
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: direction,
                child: Text(
                  label,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                  locale: direction == TextDirection.ltr
                      ? const Locale('en')
                      : const Locale('ar'),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontFamily: 'Cairo',
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                    height: 1.5,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
