import 'package:flutter/material.dart';

import '../models/research_mission.dart';

/// The always-on five-engine stage bar of the academic deep path:
/// `البحث والتوثيق ➔ التأسيس وعقد الرموز ➔ الرياضيات والخوارزميات ➔ التجارب
/// والتنفيذ ➔ التدقيق والإخراج`.
///
/// The engine that is executing right now lights up by itself — there is no
/// button to press — so the whole pipeline can be followed visually.
class ResearchPipelineStageBar extends StatelessWidget {
  /// Engine currently executing (`0..4`), or `-1` when nothing is running.
  final int activeEngine;
  final bool isRunning;
  final ColorScheme colorScheme;

  const ResearchPipelineStageBar({
    super.key,
    this.activeEngine = -1,
    this.isRunning = false,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (
            var engine = 0;
            engine < ResearchEngineStage.count;
            engine++
          ) ...[
            if (engine > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  ResearchEngineStage.arrow,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                  ),
                ),
              ),
            _stagePill(engine),
          ],
        ],
      ),
    );
  }

  Widget _stagePill(int engine) {
    final isActive = isRunning && engine == activeEngine;
    final isDone = activeEngine >= 0 && engine < activeEngine;
    final color = isActive
        ? colorScheme.primary
        : isDone
        ? Colors.green
        : colorScheme.onSurfaceVariant;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: isActive
            ? colorScheme.primary.withValues(alpha: 0.16)
            : isDone
            ? Colors.green.withValues(alpha: 0.12)
            : colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: isActive
              ? colorScheme.primary.withValues(alpha: 0.65)
              : isDone
              ? Colors.green.withValues(alpha: 0.45)
              : colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
        boxShadow: isActive
            ? [
                BoxShadow(
                  color: colorScheme.primary.withValues(alpha: 0.22),
                  blurRadius: 10,
                ),
              ]
            : const [],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isDone
                ? Icons.check_circle_rounded
                : isActive
                ? Icons.bolt_rounded
                : Icons.circle_outlined,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            ResearchEngineStage.labelOf(engine),
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              color: isActive ? colorScheme.onSurface : color,
            ),
          ),
        ],
      ),
    );
  }
}
