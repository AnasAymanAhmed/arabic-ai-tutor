import 'package:flutter/material.dart';

/// Mandatory pre-export warning for an Academic HIGH report that failed the
/// deterministic integrity gates. Export is never blocked, but the author has
/// to read and acknowledge every blocking reason first.
class IntegrityWarningDialog extends StatelessWidget {
  final List<String> failures;
  final List<String> warnings;
  final bool isEnglish;

  const IntegrityWarningDialog({
    super.key,
    required this.failures,
    this.warnings = const [],
    this.isEnglish = false,
  });

  static Future<bool> confirm(
    BuildContext context, {
    required List<String> failures,
    List<String> warnings = const [],
    bool isEnglish = false,
  }) async {
    final approved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => IntegrityWarningDialog(
        failures: failures,
        warnings: warnings,
        isEnglish: isEnglish,
      ),
    );
    return approved ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final errorColor = colorScheme.error;
    return Directionality(
      textDirection: isEnglish ? TextDirection.ltr : TextDirection.rtl,
      child: AlertDialog(
        icon: Icon(Icons.gpp_bad_rounded, color: errorColor, size: 40),
        backgroundColor: colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: errorColor.withValues(alpha: 0.6), width: 2),
        ),
        title: Text(
          isEnglish
              ? 'Integrity check failed'
              : 'تحذير: البحث لم يجتز تدقيق النزاهة',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: errorColor,
            fontWeight: FontWeight.w700,
            fontFamily: 'Cairo',
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isEnglish
                    ? 'The report is not publication-ready as-is. Exporting will '
                          'produce a PDF that still contains these defects:'
                    : 'التقرير غير جاهز للنشر بالشكل الحالي. التصدير الآن سينتج '
                          'ملف PDF يحتوي على هذه الأخطاء:',
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Cairo',
                ),
              ),
              const SizedBox(height: 12),
              for (final failure in failures)
                _Bullet(text: failure, color: errorColor),
              if (warnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  isEnglish ? 'Warnings:' : 'تحذيرات غير مانعة:',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Cairo',
                  ),
                ),
                const SizedBox(height: 6),
                for (final warning in warnings)
                  _Bullet(text: warning, color: colorScheme.onSurfaceVariant),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(isEnglish ? 'Cancel' : 'إلغاء'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: errorColor,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
            label: Text(
              isEnglish ? 'Export anyway' : 'تصدير على أي حال',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  final String text;
  final Color color;

  const _Bullet({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2, right: 6),
            child: Icon(Icons.circle, size: 6, color: color),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                height: 1.5,
                fontSize: 13,
                fontFamily: 'Cairo',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
