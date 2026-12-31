import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/research_mission.dart';

/// The single unified live mission card for every research mode
/// (`School` + `Academic LOW/MID/HIGH`).
///
/// Everything the run produces — the five pipeline stations, the eleven
/// sections, the timestamped behind-the-scenes trace and the stop control —
/// lives inside this one card. There is no separate live-log box below it.
class ResearchProgressTracker extends StatefulWidget {
  final bool isRunning;
  final String status;
  final List<String> log;
  final List<Map> chapters;
  final int? startedAtMs;
  final int? finishedAtMs;
  final ColorScheme colorScheme;
  final bool isAcademicHigh;
  final String phase;
  final List<Map<String, dynamic>> trace;
  final VoidCallback? onRetryRemaining;
  final VoidCallback? onStop;
  final List<int> missingChapters;

  const ResearchProgressTracker({
    super.key,
    required this.isRunning,
    required this.status,
    required this.log,
    required this.chapters,
    required this.startedAtMs,
    required this.colorScheme,
    this.finishedAtMs,
    this.isAcademicHigh = false,
    this.phase = '',
    this.trace = const [],
    this.onRetryRemaining,
    this.onStop,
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
  final Set<int> _expandedStations = {};
  final Set<int> _expandedEngines = {};
  final Set<int> _expandedFiveEngines = {};
  final Set<int> _expandedChapters = {};
  final Set<int> _autoOpenedChapters = {};
  Timer? _elapsedTimer;
  int _lastActiveStation = -1;
  int _lastActiveEngine = -1;
  int _lastActiveChapter = -1;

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
    _syncAutoExpansion();
    if (widget.isRunning) _startLiveAnimations();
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
      _expanded =
          widget.phase == 'partial' && widget.missingChapters.isNotEmpty;
    } else if (!oldWidget.isRunning && widget.isRunning) {
      _expanded = true;
      _startLiveAnimations();
    }
    _syncAutoExpansion();
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _pulseController.dispose();
    _spinController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Derived state
  // ---------------------------------------------------------------------------

  int get _activeStation {
    if (!widget.isRunning) return ResearchStation.delivery;
    if (widget.trace.isNotEmpty) {
      final last = widget.trace.last['s'];
      return last is num
          ? last.toInt().clamp(0, ResearchStation.count - 1)
          : researchStationForStatus(widget.status);
    }
    if (widget.chapters.any((chapter) => chapter['status'] == 'writing')) {
      return ResearchStation.writing;
    }
    return researchStationForStatus(widget.status);
  }

  /// The engine of the three-engine academic pipeline that owns the station
  /// running right now.
  int get _activeEngine => ResearchEngine.forStation(_activeStation);

  int get _activeChapter {
    for (var index = widget.chapters.length - 1; index >= 0; index--) {
      if (widget.chapters[index]['status'] == 'writing') return index + 1;
    }
    return -1;
  }

  /// Opens the station/chapter that is running right now without ever closing a
  /// list the user opened by hand.
  void _syncAutoExpansion() {
    if (!widget.isRunning) return;
    final station = _activeStation;
    if (station != _lastActiveStation) {
      _lastActiveStation = station;
      if (widget.isAcademicHigh) {
        _expandedEngines.add(ResearchEngine.forStation(station));
      } else {
        _expandedStations.add(station);
      }
    }
    final engine = ResearchEngine.forStation(station);
    if (widget.isAcademicHigh && engine != _lastActiveEngine) {
      _lastActiveEngine = engine;
      _expandedEngines.add(engine);
    }
    final chapter = _activeChapter;
    if (chapter != _lastActiveChapter) {
      _lastActiveChapter = chapter;
      if (chapter > 0 && _autoOpenedChapters.add(chapter)) {
        _expandedChapters.add(chapter);
      }
    }
  }

  String _formatElapsed() {
    final start = widget.startedAtMs;
    if (start == null) return '';
    final stop = widget.finishedAtMs;
    final end = widget.isRunning
        ? DateTime.now().millisecondsSinceEpoch
        : (stop ?? DateTime.now().millisecondsSinceEpoch);
    final seconds = ((end - start) ~/ 1000).clamp(0, 35999);
    final mins = (seconds ~/ 60).toString().padLeft(2, '0');
    return '$mins:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  int get _total {
    if (widget.chapters.isNotEmpty) return widget.chapters.length;
    if (widget.missingChapters.isEmpty) return 0;
    return widget.missingChapters.reduce(math.max);
  }

  int get _doneCount => widget.chapters
      .where(
        (chapter) =>
            chapter['status'] == 'done' || chapter['status'] == 'review',
      )
      .length;

  int get _failedCount =>
      widget.chapters.where((chapter) => chapter['status'] == 'failed').length;

  int get _unresolvedCount {
    final total = _total;
    if (total == 0) return _failedCount;
    final missing = math.max(_failedCount, widget.missingChapters.length);
    return math.max(missing, total - _doneCount);
  }

  double get _progressValue {
    if (!widget.isRunning) {
      if (widget.phase == 'completed' ||
          (_total > 0 && _unresolvedCount == 0)) {
        return 1.0;
      }
      if (_total == 0) {
        return widget.phase == 'stopped' || widget.phase == 'failed'
            ? 0.0
            : 0.99;
      }
      return (_doneCount / _total).clamp(0.0, 1.0);
    }
    final total = _total;
    return switch (_activeStation) {
      ResearchStation.discovery => 0.12,
      ResearchStation.contract => 0.26,
      ResearchStation.writing =>
        total > 0 ? 0.32 + (_doneCount / total) * 0.48 : 0.55,
      ResearchStation.audit => 0.90,
      _ => 0.97,
    };
  }

  int get _percent => (_progressValue * 100).round().clamp(0, 100);

  /// Station grouped trace lines. Runs persisted before structured trace events
  /// existed fall back to the legacy progress log.
  Map<int, List<Map<String, dynamic>>> get _stationTrace {
    final grouped = <int, List<Map<String, dynamic>>>{};
    if (widget.trace.isNotEmpty) {
      for (final event in widget.trace) {
        if (event['c'] is num && (event['c'] as num).toInt() > 0) continue;
        final raw = event['s'];
        final station = raw is num
            ? raw.toInt().clamp(0, ResearchStation.count - 1)
            : researchStationForStatus(event['x']?.toString() ?? '');
        grouped.putIfAbsent(station, () => []).add(event);
      }
      return grouped;
    }
    for (final entry in widget.log) {
      final station = researchStationForStatus(entry);
      grouped.putIfAbsent(station, () => []).add({
        't': 0,
        's': station,
        'c': 0,
        'x': entry,
      });
    }
    return grouped;
  }

  List<Map<String, dynamic>> _chapterTrace(int chapter) {
    if (widget.trace.isEmpty) return const [];
    return [
      for (final event in widget.trace)
        if (event['c'] is num && (event['c'] as num).toInt() == chapter) event,
    ];
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final cs = widget.colorScheme;
    final collapsed = !widget.isRunning && !_expanded;
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero)
          .animate(
            CurvedAnimation(
              parent: _entranceController,
              curve: Curves.easeOutCubic,
            ),
          ),
      child: FadeTransition(
        opacity: _entranceController,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: collapsed ? _buildCollapsedSummary(cs) : _buildMissionCard(cs),
        ),
      ),
    );
  }

  bool get _stopped => widget.phase == 'stopped' || widget.phase == 'partial';

  Widget _buildCollapsedSummary(ColorScheme cs) {
    final failed = _unresolvedCount;
    final stoppedOnly = _stopped && _total == 0;
    final elapsed = _formatElapsed();
    return Container(
      key: const ValueKey('mission-collapsed'),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: failed > 0
            ? cs.errorContainer.withValues(alpha: 0.35)
            : cs.primaryContainer.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: failed > 0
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
                    failed > 0
                        ? Icons.warning_amber_rounded
                        : stoppedOnly
                        ? Icons.pause_circle_filled_rounded
                        : Icons.check_circle_rounded,
                    size: 17,
                    color: failed > 0
                        ? cs.error
                        : stoppedOnly
                        ? cs.tertiary
                        : Colors.green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      failed > 0 && _total > 0
                          ? 'تمت كتابة $_doneCount من $_total فصول ($failed غير مكتمل)'
                          : stoppedOnly
                          ? 'تم إيقاف البحث بأمان — تم الاحتفاظ بالمكتمل'
                          : widget.isAcademicHigh
                          ? 'اكتملت المحركات الثلاثة وتوليد وثيقة الـ PDF'
                          : _total > 0
                          ? 'تمت كتابة $_total فصول بنجاح'
                          : 'تمت كتابة $_doneCount فصول بنجاح',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  if (elapsed.isNotEmpty)
                    Text(
                      elapsed,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(width: 6),
                  Text(
                    '$_percent%',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: failed > 0 ? cs.error : cs.primary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (failed > 0 && widget.onRetryRemaining != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: FilledButton.tonalIcon(
                onPressed: widget.onRetryRemaining,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text(
                  'إعادة محاولة الفصول المتبقية',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static final List<({String label, String description, RegExp match})>
  _fiveEngines = [
    (
      label: 'البحث والتوثيق',
      description: 'OpenAlex + CrossRef + Semantic Scholar + arXiv',
      match: RegExp(
        r'المحرك الأول|البحث والتوثيق|OpenAlex|CrossRef|Semantic Scholar|arXiv',
        caseSensitive: false,
      ),
    ),
    (
      label: 'التأسيس وعقد الرموز',
      description: 'PRISMA 2020 + ModelContract + القسمان 1–2',
      match: RegExp(
        r'المحرك الثاني|التأسيس|عقد النموذج|Contract|Notation|PRISMA',
        caseSensitive: false,
      ),
    ),
    (
      label: 'الرياضيات والخوارزميات',
      description: 'LaTeX validator + البراهين والخوارزميات',
      match: RegExp(
        r'المحرك الثالث|الرياضيات|LaTeX|المعادلات|الخوارزميات',
        caseSensitive: false,
      ),
    ),
    (
      label: 'التجارب والتنفيذ',
      description: 'Pyodide headless + Matplotlib + stdout',
      match: RegExp(
        r'المحرك الرابع|التجارب|Pyodide|Python|Matplotlib|stdout',
        caseSensitive: false,
      ),
    ),
    (
      label: 'التدقيق والإخراج',
      description: 'Citation / Symbol / Semantic guards + PDF',
      match: RegExp(
        r'المحرك الخامس|التدقيق|الإخراج|PDF|quality gates|الملخص التنفيذي',
        caseSensitive: false,
      ),
    ),
  ];

  List<String> get _traceLines => [
    for (final entry in widget.trace)
      if (entry['text'] != null) entry['text'].toString(),
  ];

  int get _activeFiveEngine {
    if (!widget.isRunning) return _fiveEngines.length - 1;
    for (final line in _traceLines.reversed) {
      for (var index = 0; index < _fiveEngines.length; index++) {
        if (_fiveEngines[index].match.hasMatch(line)) return index;
      }
    }
    return _activeStation <= 1
        ? 0
        : _activeStation == ResearchStation.writing
        ? 1
        : _fiveEngines.length - 1;
  }

  String? get _activeProviderBadge {
    final pattern = RegExp(
      r'\b(openrouter|openRouter|groq|google|gemini)\b',
      caseSensitive: false,
    );
    for (final line in _traceLines.reversed) {
      final match = pattern.firstMatch(line);
      if (match != null) return match.group(1)!.toLowerCase();
    }
    return null;
  }

  Widget _buildFiveEngineStrip(ColorScheme cs) {
    final active = _activeFiveEngine;
    final provider = _activeProviderBadge;
    final selected = _expandedFiveEngines.isEmpty
        ? null
        : _expandedFiveEngines.last;
    final selectedLogs = selected == null
        ? const <String>[]
        : [
            for (final line in _traceLines)
              if (_fiveEngines[selected].match.hasMatch(line)) line,
          ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'المحركات الخمسة',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              const Spacer(),
              if (provider != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    provider,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var index = 0; index < _fiveEngines.length; index++)
                _buildFiveEngineChip(
                  cs,
                  index: index,
                  active: index == active,
                  done: index < active || !widget.isRunning,
                ),
            ],
          ),
          if (selectedLogs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in selectedLogs.reversed.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '• $line',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 10.5,
                          height: 1.45,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFiveEngineChip(
    ColorScheme cs, {
    required int index,
    required bool active,
    required bool done,
  }) {
    final engine = _fiveEngines[index];
    final color = done
        ? cs.primary
        : active
        ? cs.tertiary
        : cs.onSurfaceVariant.withValues(alpha: 0.5);
    final expanded = _expandedFiveEngines.contains(index);
    return InkWell(
      onTap: () => setState(() {
        if (!_expandedFiveEngines.remove(index)) {
          _expandedFiveEngines.add(index);
        }
      }),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: active ? 0.2 : 0.09),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: color.withValues(alpha: expanded || active ? 1 : 0.5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              done ? Icons.check_rounded : Icons.circle_outlined,
              size: 11,
              color: color,
            ),
            const SizedBox(width: 4),
            Text(
              engine.label,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMissionCard(ColorScheme cs) {
    final station = _activeStation;
    final stages = widget.isAcademicHigh
        ? [for (final engine in _fiveEngines) engine.label]
        : <String>[
            for (var index = 0; index < ResearchStation.count; index++)
              ResearchStation.label(index, isAcademicHigh: false),
          ];
    return AnimatedContainer(
      key: const ValueKey('mission-expanded'),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            cs.surfaceContainerLow,
            cs.primaryContainer.withValues(
              alpha: widget.isRunning ? 0.16 : 0.08,
            ),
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
          _buildHeader(cs, station: station, stages: stages),
          const SizedBox(height: 10),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: _progressValue),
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
          if (widget.isAcademicHigh) _buildFiveEngineStrip(cs),
          if (widget.isAcademicHigh)
            for (var engine = 0; engine < ResearchEngine.count; engine++)
              _buildEngineBlock(
                cs,
                engine: engine,
                isLast: engine == ResearchEngine.count - 1,
              )
          else
            for (var index = 0; index < ResearchStation.count; index++)
              _buildStationBlock(
                cs,
                index: index,
                station: station,
                isLast: index == ResearchStation.count - 1,
              ),
          if (widget.missingChapters.isNotEmpty &&
              widget.onRetryRemaining != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton.tonalIcon(
                onPressed: widget.onRetryRemaining,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(
                  'إعادة محاولة الفصول المتبقية (${widget.missingChapters.join('، ')})',
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    ColorScheme cs, {
    required int station,
    required List<String> stages,
  }) {
    final elapsed = _formatElapsed();
    return Row(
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
                    : (widget.phase == 'partial'
                          ? 'البحث متوقف — يمكنك استكمال الفصول الناقصة'
                          : 'ملخص تنفيذ البحث'),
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
                      : stages[widget.isAcademicHigh
                            ? _activeFiveEngine.clamp(0, stages.length - 1)
                            : station.clamp(0, stages.length - 1)],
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
        if (elapsed.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              elapsed,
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
          '$_percent%',
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: cs.primary,
          ),
        ),
        if (widget.isRunning && widget.onStop != null)
          IconButton(
            tooltip: 'إيقاف البحث بأمان',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.stop_circle_outlined, size: 20, color: cs.error),
            onPressed: widget.onStop,
          )
        else if (!widget.isRunning)
          IconButton(
            tooltip: 'طي البطاقة',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
            onPressed: () => setState(() => _expanded = false),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Station + chapter accordions
  // ---------------------------------------------------------------------------

  /// Trace lines of one engine, merged from the stations it owns.
  List<Map<String, dynamic>> _engineTrace(int engine) {
    final grouped = _stationTrace;
    final events = <Map<String, dynamic>>[];
    for (final station in ResearchEngine.stationsOf(engine)) {
      events.addAll(grouped[station] ?? const <Map<String, dynamic>>[]);
    }
    return events;
  }

  /// One collapsible block per engine of the automatic academic pipeline:
  /// `البحث والتوثيق`, `الصياغة والتحليل` (which carries the eleven chapters)
  /// and `التدقيق والإخراج`.
  Widget _buildEngineBlock(
    ColorScheme cs, {
    required int engine,
    required bool isLast,
  }) {
    final isActive = widget.isRunning && engine == _activeEngine;
    final isDone = !widget.isRunning || engine < _activeEngine;
    final isOpen = _expandedEngines.contains(engine);
    final events = _engineTrace(engine);
    final chapters = ResearchEngine.ownsChapters(engine)
        ? widget.chapters
        : const <Map>[];
    final lastStamp = events.isEmpty
        ? ''
        : _stamp(
            events.lastWhere(
              (event) => _stamp(event).isNotEmpty,
              orElse: () => const <String, dynamic>{},
            ),
          );
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            decoration: BoxDecoration(
              color: isActive
                  ? cs.primary.withValues(alpha: 0.09)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: isActive
                  ? Border.all(color: cs.primary.withValues(alpha: 0.35))
                  : null,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                if (!_expandedEngines.remove(engine)) {
                  _expandedEngines.add(engine);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    _buildStatusDot(cs, isDone: isDone, isActive: isActive),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'المحرك ${_engineOrdinal(engine)} — '
                            '${ResearchEngine.label(engine)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              fontWeight: isActive
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isActive ? cs.primary : cs.onSurface,
                            ),
                          ),
                          if (isActive)
                            Text(
                              ResearchEngine.description(engine),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (lastStamp.isNotEmpty)
                      Text(
                        lastStamp,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9.5,
                          color: cs.primary.withValues(alpha: 0.75),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Text(
                      '${events.length}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Icon(
                      isOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 17,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isOpen)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 26, top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (events.isEmpty)
                    _traceLine(
                      cs,
                      stamp: '',
                      text: isDone
                          ? 'اكتمل هذا المحرك.'
                          : 'بانتظار بدء هذا المحرك...',
                    ),
                  for (final event in events)
                    _traceLine(
                      cs,
                      stamp: _stamp(event),
                      text: event['x']?.toString() ?? '',
                    ),
                  if (chapters.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    for (
                      var chapterIndex = 0;
                      chapterIndex < chapters.length;
                      chapterIndex++
                    )
                      _buildChapterRow(
                        chapters[chapterIndex],
                        cs,
                        chapterIndex + 1,
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _engineOrdinal(int engine) {
    switch (engine) {
      case ResearchEngine.literature:
        return 'الأول';
      case ResearchEngine.synthesis:
        return 'الثاني';
      default:
        return 'الثالث';
    }
  }

  Widget _buildStationBlock(
    ColorScheme cs, {
    required int index,
    required int station,
    required bool isLast,
  }) {
    final isActive = widget.isRunning && index == station;
    final isDone = !widget.isRunning || index < station;
    final isOpen = _expandedStations.contains(index);
    final events = _stationTrace[index] ?? const <Map<String, dynamic>>[];
    final hasChapters = index == ResearchStation.writing;
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            decoration: BoxDecoration(
              color: isActive
                  ? cs.primary.withValues(alpha: 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                if (!_expandedStations.remove(index)) {
                  _expandedStations.add(index);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  children: [
                    _buildStatusDot(cs, isDone: isDone, isActive: isActive),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${index + 1}. ${ResearchStation.label(index, isAcademicHigh: widget.isAcademicHigh)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              fontWeight: isActive
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isDone
                                  ? cs.onSurface
                                  : isActive
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                          if (isActive)
                            Text(
                              ResearchStation.description(
                                index,
                                isAcademicHigh: widget.isAcademicHigh,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      '${events.length}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Icon(
                      isOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 17,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isOpen)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 26, top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (events.isEmpty)
                    _traceLine(
                      cs,
                      stamp: '',
                      text: isDone
                          ? 'اكتملت هذه المرحلة.'
                          : 'بانتظار بدء هذه المرحلة...',
                    ),
                  for (final event in events)
                    _traceLine(
                      cs,
                      stamp: _stamp(event),
                      text: event['x']?.toString() ?? '',
                    ),
                  if (hasChapters && widget.chapters.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    for (
                      var chapterIndex = 0;
                      chapterIndex < widget.chapters.length;
                      chapterIndex++
                    )
                      _buildChapterRow(
                        widget.chapters[chapterIndex],
                        cs,
                        chapterIndex + 1,
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChapterRow(Map chapter, ColorScheme cs, int number) {
    final status = chapter['status'] as String? ?? 'queued';
    final title = chapter['title'] as String? ?? '';
    final words = chapter['words'] is num
        ? (chapter['words'] as num).toInt()
        : 0;
    final provider = chapter['provider'] as String? ?? '';
    final events = _chapterTrace(number);
    final isOpen = _expandedChapters.contains(number);
    final icon = switch (status) {
      'done' => const Icon(
        Icons.check_circle_rounded,
        size: 14,
        color: Colors.green,
      ),
      'writing' => SizedBox(
        width: 12,
        height: 12,
        child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
      ),
      'failed' => Icon(Icons.error_outline_rounded, size: 14, color: cs.error),
      'review' => const Icon(
        Icons.warning_amber_rounded,
        size: 14,
        color: Colors.orange,
      ),
      _ => Icon(
        Icons.hourglass_empty_rounded,
        size: 13,
        color: cs.onSurfaceVariant.withValues(alpha: 0.55),
      ),
    };
    final isEnTitle = _isEnglishText(title);
    final badgeColor = status == 'done'
        ? Colors.green
        : status == 'review'
        ? Colors.orange
        : cs.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() {
            if (!_expandedChapters.remove(number)) {
              _expandedChapters.add(number);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5, horizontal: 2),
            child: Row(
              children: [
                SizedBox(width: 16, child: Center(child: icon)),
                const SizedBox(width: 6),
                Expanded(
                  child: Directionality(
                    textDirection: isEnTitle
                        ? TextDirection.ltr
                        : TextDirection.rtl,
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
                  ),
                ),
                if (words > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$words كلمة',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10,
                        color: badgeColor,
                      ),
                    ),
                  )
                else if (status == 'writing' && provider.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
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
                Icon(
                  isOpen
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (isOpen)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 22, bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (events.isEmpty)
                  _traceLine(
                    cs,
                    stamp: '',
                    text: switch (status) {
                      'done' => 'اكتمل الفصل ($words كلمة).',
                      'review' => 'كُتب الفصل لكنه يحتاج مراجعة يدوية.',
                      'writing' => 'جاري كتابة الفصل الآن...',
                      'failed' => 'تعذر إكمال هذا الفصل.',
                      _ => 'بانتظار بدء الكتابة...',
                    },
                  ),
                for (final event in events)
                  _traceLine(
                    cs,
                    stamp: _stamp(event),
                    text: event['x']?.toString() ?? '',
                  ),
                if (chapter['error'] is String &&
                    (chapter['error'] as String).isNotEmpty)
                  _traceLine(
                    cs,
                    stamp: '',
                    text: chapter['error'] as String,
                    isError: true,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _traceLine(
    ColorScheme cs, {
    required String stamp,
    required String text,
    bool isError = false,
  }) {
    final isEnglish = _isEnglishText(text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Directionality(
        textDirection: isEnglish ? TextDirection.ltr : TextDirection.rtl,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stamp.isNotEmpty) ...[
              Text(
                stamp,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  color: cs.primary.withValues(alpha: 0.75),
                ),
              ),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 10.5,
                  height: 1.45,
                  color: isError ? cs.error : cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _stamp(Map<String, dynamic> event) {
    final at = event['t'];
    if (at is! num || at.toInt() <= 0) return '';
    return ResearchTraceEvent.formatStamp(at.toInt());
  }

  Widget _buildStatusDot(
    ColorScheme cs, {
    required bool isDone,
    required bool isActive,
  }) {
    return SizedBox(
      width: 16,
      height: 16,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        child: isDone && !isActive
            ? const Icon(
                Icons.check_circle_rounded,
                key: ValueKey('done'),
                size: 15,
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
                        width: 9,
                        height: 9,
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
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.35),
                  ),
                ),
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

  static bool _isEnglishText(String text) {
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    if (latin == 0 && arabic == 0) return false;
    return latin > arabic;
  }
}
