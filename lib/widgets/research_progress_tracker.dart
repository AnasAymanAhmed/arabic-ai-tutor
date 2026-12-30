import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Upgraded Google Deep Research-style live progress tracker used across ALL
/// research modes (`School` + `Academic LOW/MID/HIGH`).
class ResearchProgressTracker extends StatefulWidget {
  final bool isRunning;
  final String status;
  final List<String> log;
  final List<Map> chapters;
  final int? startedAtMs;
  final ColorScheme colorScheme;
  final bool isAcademicHigh;
  final VoidCallback? onRetryRemaining;
  final List<int> missingChapters;

  const ResearchProgressTracker({
    super.key,
    required this.isRunning,
    required this.status,
    required this.log,
    required this.chapters,
    required this.startedAtMs,
    required this.colorScheme,
    this.isAcademicHigh = false,
    this.onRetryRemaining,
    this.missingChapters = const [],
  });

  @override
  State<ResearchProgressTracker> createState() =>
      _ResearchProgressTrackerState();
}

class _ResearchProgressTrackerState extends State<ResearchProgressTracker>
    with TickerProviderStateMixin {
  late bool _expanded;
  late final AnimationController _pulseController;
  late final AnimationController _spinController;
  late final AnimationController _entranceController;
  Timer? _elapsedTimer;

  @override
  void initState() {
    super.initState();
    _expanded = widget.isRunning;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    )..forward();

    if (widget.isRunning) {
      _startLiveAnimations();
    }
  }

  void _startLiveAnimations() {
    _pulseController.repeat(reverse: true);
    _spinController.repeat();
    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.isRunning) setState(() {});
    });
  }

  void _stopLiveAnimations() {
    _pulseController.stop();
    _spinController.stop();
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
  }

  @override
  void didUpdateWidget(covariant ResearchProgressTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isRunning && !widget.isRunning) {
      _stopLiveAnimations();
      _expanded = false;
    } else if (!oldWidget.isRunning && widget.isRunning) {
      _expanded = true;
      _startLiveAnimations();
    }
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _pulseController.dispose();
    _spinController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  String _formatElapsed() {
    final start = widget.startedAtMs;
    if (start == null) return '00:00';
    final elapsed = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(start),
    );
    final totalSecs = elapsed.inSeconds.clamp(0, 35999);
    final mins = (totalSecs ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSecs % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  int _activeStageIndex() {
    if (!widget.isRunning) return 4;
    final s = widget.status.toLowerCase();
    if (s.contains('pdf') ||
        s.contains('وثيقة') ||
        s.contains('تنسيق') ||
        s.contains('توليد وتنسيق')) {
      return 4;
    }
    if (s.contains('التحكيم') ||
        s.contains('تدقيق النزاهة') ||
        s.contains('المصادر والمراجع') ||
        s.contains('peer-review') ||
        s.contains('integrity audit') ||
        s.contains('audit')) {
      return 3;
    }
    if (widget.chapters.isNotEmpty ||
        s.contains('صياغة المحور') ||
        s.contains('كتابة') ||
        s.contains('ميثاق الرموز') ||
        s.contains('مصفوفة الأدلة') ||
        s.contains('evidence & verification matrix')) {
      return 2;
    }
    if (s.contains('خطة') || s.contains('فجوات') || s.contains('plan')) {
      return 1;
    }
    return 0;
  }

  double _computeProgressValue(int activeStage, int doneCount, int total) {
    if (!widget.isRunning) return 1.0;
    return switch (activeStage) {
      0 => 0.12,
      1 => 0.26,
      2 => total > 0 ? 0.32 + (doneCount / total) * 0.48 : 0.55,
      3 => 0.90,
      4 => 0.96,
      _ => 1.0,
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.colorScheme;
    // `review` chapters were written but still fail an integrity gate, so they
    // count as written while keeping their warning icon.
    final doneCount = widget.chapters
        .where((c) => c['status'] == 'done' || c['status'] == 'review')
        .length;
    final failedInStates = widget.chapters
        .where((c) => c['status'] == 'failed')
        .length;
    final total = widget.chapters.isNotEmpty
        ? widget.chapters.length
        : widget.missingChapters.isEmpty
        ? 0
        : widget.missingChapters.reduce(math.max);
    final missingCount = math.max(
      failedInStates,
      widget.missingChapters.length,
    );
    final failedCount = total > 0
        ? math.max(missingCount, total - doneCount)
        : missingCount;
    final activeStage = _activeStageIndex();
    final progressValue = _computeProgressValue(activeStage, doneCount, total);
    final percent = (progressValue * 100).round().clamp(0, 100);

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.06),
        end: Offset.zero,
      ).animate(
        CurvedAnimation(parent: _entranceController, curve: Curves.easeOutCubic),
      ),
      child: FadeTransition(
        opacity: _entranceController,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: (!widget.isRunning && !_expanded)
              ? _buildCollapsedSummary(cs, doneCount, total, failedCount)
              : _buildExpandedTracker(
                  cs,
                  activeStage: activeStage,
                  progressValue: progressValue,
                  percent: percent,
                  doneCount: doneCount,
                  total: total,
                ),
        ),
      ),
    );
  }

  Widget _buildCollapsedSummary(
    ColorScheme cs,
    int doneCount,
    int total,
    int failedCount,
  ) {
    return Container(
      key: const ValueKey('tracker-collapsed'),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: failedCount > 0
            ? cs.errorContainer.withValues(alpha: 0.35)
            : cs.primaryContainer.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: failedCount > 0
              ? cs.error.withValues(alpha: 0.3)
              : cs.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _expanded = true),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                children: [
                  Icon(
                    failedCount > 0
                        ? Icons.warning_amber_rounded
                        : Icons.check_circle_rounded,
                    size: 17,
                    color: failedCount > 0 ? cs.error : Colors.green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      failedCount > 0
                          ? 'تمت كتابة $doneCount من $total فصول ($failedCount غير مكتمل)'
                          : widget.isAcademicHigh
                          ? 'اكتملت مراحل البحث وتوليد وثيقة PDF الأكاديمية'
                          : 'تمت كتابة $doneCount فصول بنجاح',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (failedCount > 0 && widget.onRetryRemaining != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: FilledButton.tonalIcon(
                onPressed: widget.onRetryRemaining,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('إعادة محاولة الفصول المتبقية'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildExpandedTracker(
    ColorScheme cs, {
    required int activeStage,
    required double progressValue,
    required int percent,
    required int doneCount,
    required int total,
  }) {
    final isEnglishStatus = _isEnglishText(widget.status);
    final stages = <String>[
      'تحليل الإشكالية والبحث في قواعد البيانات',
      'بناء الخطة البحثية',
      total > 0 ? 'صياغة الفصول ($doneCount/$total)...' : 'صياغة الفصول...',
      widget.isAcademicHigh
          ? (isEnglishStatus
                ? 'Peer-Review & Integrity Audit...'
                : 'التحكيم العلمي وتدقيق النزاهة والمراجع...')
          : 'تنسيق المراجع',
      widget.isAcademicHigh
          ? 'توليد وتنسيق وثيقة الـ PDF الأكاديمية'
          : 'تنسيق الـ PDF',
    ];
    final elapsedText = widget.isRunning ? _formatElapsed() : '';

    return AnimatedContainer(
      key: const ValueKey('tracker-expanded'),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            cs.surfaceContainerLow,
            cs.primaryContainer.withValues(alpha: widget.isRunning ? 0.16 : 0.08),
          ],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: cs.primary.withValues(alpha: widget.isRunning ? 0.35 : 0.2),
        ),
        boxShadow: widget.isRunning
            ? [
                BoxShadow(
                  color: cs.primary.withValues(alpha: 0.08),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ]
            : const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: Glowing pulsing sparkle + title + elapsed timer + %
          Row(
            children: [
              _buildSparkleBadge(cs),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.isRunning
                          ? (widget.isAcademicHigh
                                ? 'البحث الأكاديمي العميق قيد التنفيذ...'
                                : 'جاري تنفيذ البحث العميق...')
                          : 'ملخص تنفيذ البحث',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: Text(
                        widget.status.isNotEmpty
                            ? widget.status
                            : stages[activeStage.clamp(0, stages.length - 1)],
                        key: ValueKey(widget.status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (elapsedText.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    elapsedText,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              Text(
                '$percent%',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
              if (!widget.isRunning)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
                  onPressed: () => setState(() => _expanded = false),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Smooth animated progress bar
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: progressValue),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: value,
                minHeight: 6,
                backgroundColor: cs.primary.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Animated Step Timeline
          for (var i = 0; i < stages.length; i++)
            _buildTimelineStep(
              cs,
              label: stages[i],
              isDone: i < activeStage || !widget.isRunning,
              isActive: widget.isRunning && i == activeStage,
              isLast: i == stages.length - 1,
            ),
          // Live Chapter rows when writing
          if (widget.chapters.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Divider(height: 12),
            for (final chapter in widget.chapters)
              _buildChapterRow(chapter, cs),
          ],
          // Animated Real-Time Live Activity Box (replaces duplicate bottom lines)
          if (widget.isRunning) ...[
            const SizedBox(height: 10),
            _buildLiveActivityBox(cs),
          ],
        ],
      ),
    );
  }

  static bool _isEnglishText(String text) {
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    if (latin == 0 && arabic == 0) return false;
    return latin > arabic;
  }

  static bool _isRetryNotice(String text) {
    final lower = text.toLowerCase();
    return text.contains('تذبذب في الشبكة') ||
        lower.contains('retrying') ||
        lower.contains('network');
  }

  String _liveHeadline() {
    final activeIndices = <int>[];
    for (var i = 0; i < widget.chapters.length; i++) {
      if (widget.chapters[i]['status'] == 'writing') {
        activeIndices.add(i + 1);
      }
    }
    final chaptersAreEnglish = widget.chapters.any(
      (c) => _isEnglishText(c['title'] as String? ?? ''),
    );
    if (activeIndices.length > 1) {
      final first = activeIndices.first;
      final last = activeIndices.last;
      final label = last - first == activeIndices.length - 1
          ? '$first–$last'
          : activeIndices.join(', ');
      return chaptersAreEnglish
          ? 'Drafting Sections $label in parallel...'
          : 'صياغة المحاور $label بالتوازي...';
    }
    if (activeIndices.length == 1) {
      final idx = activeIndices.first;
      return chaptersAreEnglish
          ? 'Drafting Section $idx...'
          : 'جاري صياغة المحور $idx...';
    }
    if (widget.status.isNotEmpty && !_isRetryNotice(widget.status)) {
      return widget.status;
    }
    return chaptersAreEnglish
        ? 'Preparing next step...'
        : 'جاري تجهيز الخطوة التالية...';
  }

  String _livePreviewSnippet() {
    // Prefer the latest non-empty preview from completed/active chapters.
    for (var i = widget.chapters.length - 1; i >= 0; i--) {
      final preview = (widget.chapters[i]['preview'] as String? ?? '').trim();
      if (preview.isNotEmpty) return preview;
    }
    // Otherwise show the latest non-retry, non-chapter-duplicating log entry.
    for (var i = widget.log.length - 1; i >= 0; i--) {
      final entry = widget.log[i].trim();
      if (entry.isEmpty) continue;
      if (_isRetryNotice(entry) && !_isRetryNotice(widget.status)) continue;
      if (RegExp(r'^صياغة المحور\s+\d+').hasMatch(entry)) continue;
      if (RegExp(r'^Drafting Section\s+\d+:').hasMatch(entry)) continue;
      return entry;
    }
    return '';
  }

  Widget _buildLiveActivityBox(ColorScheme cs) {
    final headline = _liveHeadline();
    final preview = _livePreviewSnippet();
    final isEnHeadline = _isEnglishText(headline);
    final isEnPreview = _isEnglishText(preview);
    final showRetryBanner = _isRetryNotice(widget.status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: showRetryBanner
            ? Colors.amber.withValues(alpha: 0.12)
            : cs.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: showRetryBanner
              ? Colors.amber.withValues(alpha: 0.35)
              : cs.primary.withValues(alpha: 0.18),
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: Column(
          key: ValueKey('$headline|$preview|$showRetryBanner'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  showRetryBanner
                      ? Icons.wifi_tethering_error_rounded
                      : Icons.auto_awesome_motion_rounded,
                  size: 14,
                  color: showRetryBanner ? Colors.amber.shade800 : cs.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Directionality(
                    textDirection:
                        isEnHeadline ? TextDirection.ltr : TextDirection.rtl,
                    child: Text(
                      showRetryBanner ? widget.status : headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: showRetryBanner
                            ? Colors.amber.shade900
                            : cs.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (preview.isNotEmpty) ...[
              const SizedBox(height: 4),
              Directionality(
                textDirection:
                    isEnPreview ? TextDirection.ltr : TextDirection.rtl,
                child: Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10.5,
                    height: 1.4,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSparkleBadge(ColorScheme cs) {
    return AnimatedBuilder(
      animation: Listenable.merge([_pulseController, _spinController]),
      builder: (context, child) {
        final pulse = widget.isRunning ? _pulseController.value : 0.0;
        final angle = widget.isRunning
            ? _spinController.value * 2 * math.pi
            : 0.0;
        return Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                cs.primary.withValues(alpha: 0.25 + pulse * 0.25),
                cs.primary.withValues(alpha: 0.04),
              ],
            ),
          ),
          child: Center(
            child: Transform.rotate(
              angle: angle,
              child: Icon(
                Icons.auto_awesome,
                size: 18 + pulse * 2,
                color: cs.primary,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTimelineStep(
    ColorScheme cs, {
    required String label,
    required bool isDone,
    required bool isActive,
    required bool isLast,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isActive
              ? cs.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                child: isDone
                    ? const Icon(
                        Icons.check_circle_rounded,
                        key: ValueKey('done'),
                        size: 16,
                        color: Colors.green,
                      )
                    : isActive
                    ? AnimatedBuilder(
                        key: const ValueKey('active'),
                        animation: _pulseController,
                        builder: (context, _) {
                          final scale = 0.8 + (_pulseController.value * 0.35);
                          return Center(
                            child: Transform.scale(
                              scale: scale,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: cs.primary,
                                  boxShadow: [
                                    BoxShadow(
                                      color: cs.primary.withValues(alpha: 0.5),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      )
                    : Center(
                        key: const ValueKey('pending'),
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.5,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isDone
                      ? cs.onSurface
                      : isActive
                      ? cs.primary
                      : cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChapterRow(Map chapter, ColorScheme cs) {
    final status = chapter['status'] as String? ?? 'queued';
    final title = chapter['title'] as String? ?? '';
    final words = chapter['words'] as int? ?? 0;
    final provider = chapter['provider'] as String? ?? '';
    final Widget icon = switch (status) {
      'done' => const Icon(
        Icons.check_circle_rounded,
        size: 15,
        color: Colors.green,
      ),
      'writing' => SizedBox(
        width: 13,
        height: 13,
        child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
      ),
      'failed' => Icon(Icons.error_outline_rounded, size: 15, color: cs.error),
      'review' => Icon(
        Icons.warning_amber_rounded,
        size: 15,
        color: Colors.orange,
      ),
      _ => Icon(
        Icons.hourglass_empty_rounded,
        size: 14,
        color: cs.onSurfaceVariant.withValues(alpha: 0.55),
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          SizedBox(width: 18, child: Center(child: icon)),
          const SizedBox(width: 8),
          Expanded(
            child: Builder(
              builder: (_) {
                final isEnTitle = _isEnglishText(title);
                return Directionality(
                  textDirection:
                      isEnTitle ? TextDirection.ltr : TextDirection.rtl,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: isEnTitle ? TextAlign.left : TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: status == 'writing'
                          ? FontWeight.w700
                          : FontWeight.w400,
                      color: status == 'queued'
                          ? cs.onSurfaceVariant
                          : cs.onSurface,
                    ),
                  ),
                );
              },
            ),
          ),
          if (status == 'done' && words > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$words كلمة',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10,
                  color: Colors.green,
                ),
              ),
            )
          else if (status == 'writing' && provider.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                provider,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10,
                  color: cs.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
