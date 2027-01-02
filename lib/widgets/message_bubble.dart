import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:share_plus/share_plus.dart';
import '../features/math_sheet/math_sheet.dart';
import '../models/curriculum.dart';
import '../models/research_export_action.dart';
import '../utils/assistant_text.dart';
import '../utils/research_text.dart';
import 'research_progress_tracker.dart';

class MessageBubble extends StatelessWidget {
  final Map<String, dynamic> msg;
  final bool isLastAi;
  final bool isLoading;
  final VoidCallback onEdit;
  final VoidCallback onRegenerate;
  final ValueChanged<String>? onResearchAction;
  final ValueChanged<String>? onModifyResponse;
  final double fontSize;

  const MessageBubble({
    super.key,
    required this.msg,
    required this.isLastAi,
    required this.isLoading,
    required this.onEdit,
    required this.onRegenerate,
    this.onResearchAction,
    this.onModifyResponse,
    this.fontSize = 15.5,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = msg['role'] == 'user';
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rawText = msg['text'] as String? ?? '';
    final text = isUser ? rawText : AppCurriculum.normalizeEscapedNewlines(rawText);
    final imageData = _imageData();
    final pdfNames = _pdfNames();
    final isStreamingThis = isLastAi && isLoading;
    final isOfflineResponse = !isUser && msg['modelId'] == 'offline-model';
    final isResearchResponse = !isUser && msg['modelId'] == 'research-mode';

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - value)),
          child: child,
        ),
      ),
      child: isUser
          ? _buildUserBubble(
              context,
              text,
              imageData,
              pdfNames,
              colorScheme,
              isDark,
            )
          : _buildAiResponseContainer(
              context,
              text,
              colorScheme,
              isDark,
              isStreamingThis,
              isOfflineResponse,
              isResearchResponse,
            ),
    );
  }

  Widget _buildUserBubble(
    BuildContext context,
    String text,
    List<String> imageData,
    List<String> pdfNames,
    ColorScheme colorScheme,
    bool isDark,
  ) {
    final bubbleColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFE8EEF5);
    final messageKey = ValueKey(
      'user-msg-${text.hashCode}-${imageData.length}-${imageData.isEmpty ? 0 : imageData.first.hashCode}',
    );

    final textDir = _directionFor(text);

    return RepaintBoundary(
      key: messageKey,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.78,
            ),
            child: GestureDetector(
              onLongPressStart: (details) {
                HapticFeedback.lightImpact();
                _showUserOptionsMenu(context, text, details.globalPosition);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (imageData.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(bottom: text.isNotEmpty ? 8 : 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (var i = 0; i < imageData.length; i++)
                            RepaintBoundary(
                              key: ValueKey('user-img-$i-${imageData[i].hashCode}'),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: GestureDetector(
                                  onTap: () => _showImageViewer(context, imageData[i]),
                                  child: _imageWidget(
                                    imageData[i],
                                    width: imageData.length == 1 ? 200 : 92,
                                    height: imageData.length == 1 ? 200 : 92,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (pdfNames.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(bottom: text.isNotEmpty ? 8 : 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final name in pdfNames)
                            Container(
                              constraints: const BoxConstraints(maxWidth: 220),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: bubbleColor,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.picture_as_pdf_outlined,
                                    size: 17,
                                    color: colorScheme.error,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        color: colorScheme.onSurface,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (text.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      decoration: BoxDecoration(
                        color: bubbleColor,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(22),
                          topRight: Radius.circular(22),
                          bottomLeft: Radius.circular(6),
                          bottomRight: Radius.circular(22),
                        ),
                      ),
                      child: Directionality(
                        textDirection: textDir,
                        child: Text(
                          text,
                          textDirection: textDir,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontFamilyFallback: const ['Roboto'],
                            fontSize: fontSize,
                            height: 1.7,
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAiResponseContainer(
    BuildContext context,
    String text,
    ColorScheme colorScheme,
    bool isDark,
    bool isStreamingThis,
    bool isOfflineResponse,
    bool isResearchResponse,
  ) {
    final muted = colorScheme.onSurfaceVariant.withValues(alpha: 0.78);
    final isError = msg['isError'] == true ||
        msg['error'] == true ||
        msg['status'] == 'error' ||
        msg['role'] == 'error' ||
        text.startsWith('عذراً، حدث خطأ') ||
        text.startsWith('Error:');

    if (isError) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.errorContainer.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.error.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.error_outline_rounded, color: colorScheme.error, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'تعذر إتمام الطلب',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w700,
                      color: colorScheme.error,
                      fontSize: fontSize,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Directionality(
                textDirection: _directionFor(text),
                child: Text(
                  text.isEmpty ? 'حدث خطأ غير متوقع أثناء توليد الرد.' : text,
                  textDirection: _directionFor(text),
                  textAlign: TextAlign.start,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: fontSize,
                    height: 1.6,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton.icon(
                  onPressed: onRegenerate,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('إعادة المحاولة', style: TextStyle(fontFamily: 'Cairo')),
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (text.isEmpty && isStreamingThis)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ThinkingDots(color: colorScheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      'جاري التفكير...',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              )
            else if (isResearchResponse &&
                _researchRunning &&
                msg['researchPlanPending'] != true &&
                msg['researchPhase'] == 'writing')
              const SizedBox.shrink()
            else if (isResearchResponse &&
                msg['researchDirectPdf'] == true &&
                msg['researchStatus'] == null &&
                msg['researchPlanPending'] != true)
              _buildAcademicDocumentCard(context, msg, colorScheme, isDark)
            else
              () {
                Offset? doubleTapPos;
                return GestureDetector(
                  onLongPress: text.isNotEmpty && !isStreamingThis
                      ? () => _copyWithFeedback(
                            context,
                            _copyText(text, isOfflineResponse, isResearchResponse),
                          )
                      : null,
                  onDoubleTapDown: text.isNotEmpty && !isStreamingThis
                      ? (details) => doubleTapPos = details.globalPosition
                      : null,
                  onDoubleTap: text.isNotEmpty && !isStreamingThis
                      ? () {
                          HapticFeedback.selectionClick();
                          _showAiOptionsMenu(
                            context,
                            _copyText(text, isOfflineResponse, isResearchResponse),
                            doubleTapPos ??
                                Offset(
                                  MediaQuery.of(context).size.width / 2,
                                  MediaQuery.of(context).size.height / 2,
                                ),
                          );
                        }
                      : null,
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 140),
                    alignment: Alignment.topRight,
                    curve: Curves.easeOut,
                    child: _buildAiResponse(
                      context,
                      text.isEmpty ? '...' : text,
                      colorScheme,
                      isDark,
                      isOfflineResponse: isOfflineResponse,
                      isResearchResponse: isResearchResponse,
                    ),
                  ),
                );
              }(),
            if (isResearchResponse &&
                (_researchRunning ||
                    (msg['researchChapters'] is List &&
                        (msg['researchChapters'] as List).isNotEmpty) ||
                    _recoveryMissingChapters().isNotEmpty))
              _buildResearchLiveCanvas(msg, colorScheme),
            // The academic deep path never stops for a manual approval: its
            // three engines are chained automatically from the first query to
            // the final PDF.
            if (isResearchResponse &&
                msg['researchPlanPending'] == true &&
                msg['researchStatus'] == null &&
                msg['researchPath'] != 'academic')
              _buildResearchApprovalGate(context, msg, colorScheme),
            if (isResearchResponse &&
                msg['researchPackage'] is Map &&
                !(_researchRunning &&
                    msg['researchPlanPending'] != true &&
                    msg['researchPhase'] == 'writing'))
              _buildResearchPackage(context, msg, colorScheme),
            if (isResearchResponse &&
                msg['researchDirectPdf'] != true &&
                msg['researchSources'] is List)
              if (msg['researchStatus'] == null &&
                  (msg['researchSources'] as List)
                      .whereType<Map>()
                      .where((source) => source['uri'] is String)
                      .isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Chip(
                      avatar: Icon(
                        Icons.verified_outlined,
                        size: 17,
                        color: colorScheme.primary,
                      ),
                      label: Text(
                        '${(msg['researchSources'] as List).whereType<Map>().where((source) => source['uri'] is String).length} مصادر موثقة',
                        style: const TextStyle(fontSize: 12),
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
            if (isResearchResponse &&
                msg['researchDirectPdf'] != true &&
                msg['researchExport'] is Map)
              _buildResearchFileCard(
                context,
                msg['researchExport'] as Map,
                colorScheme,
              ),
            if (isResearchResponse &&
                msg['researchDirectPdf'] != true &&
                !isStreamingThis &&
                msg['researchPlanPending'] != true &&
                text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _copyWithFeedback(
                        context,
                        _researchCopyText(text, msg['researchSources']),
                      ),
                      icon: const Icon(Icons.copy_all_rounded, size: 18),
                      label: const Text('نسخ البحث كاملاً نظيفاً'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => onResearchAction?.call(ResearchExportAction.exportPdf),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => onResearchAction?.call(ResearchExportAction.exportWord),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('Word'),
                    ),
                    if (RegExp(
                      r'(?:^|\n)#{1,3}\s*(?:slide|الشريحة)\s*\d',
                      caseSensitive: false,
                    ).hasMatch(text))
                      OutlinedButton.icon(
                        onPressed: () =>
                            onResearchAction?.call('export-slides'),
                        icon: const Icon(
                          Icons.slideshow_outlined,
                          size: 18,
                        ),
                        label: const Text('شرائح'),
                      ),
                  ],
                ),
              ),
            if (isLastAi && !isLoading && text.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!isResearchResponse)
                    IconButton(
                      tooltip: 'نسخ',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      color:
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                      onPressed: () => _copyWithFeedback(
                        context,
                        _copyText(text, isOfflineResponse, isResearchResponse),
                      ),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'المزيد',
                    padding: EdgeInsets.zero,
                    color: colorScheme.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                    ),
                    onSelected: (value) {
                      if (value == 'sheet') {
                        HapticFeedback.selectionClick();
                        MathSheetLauncher.openReplySheet(context, text);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem<String>(
                        value: 'sheet',
                        child: Directionality(
                          textDirection: TextDirection.rtl,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.description_outlined, size: 19),
                              SizedBox(width: 10),
                              Text(
                                'ورقة ماث',
                                style: TextStyle(fontFamily: 'Cairo'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_canModifyResponse() && onModifyResponse != null)
                    IconButton(
                      tooltip: 'تعديل الرد',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                      color:
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                      onPressed: () => _showModifyResponseMenu(context),
                    ),
                  IconButton(
                    tooltip: 'إعادة توليد',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                    onPressed: onRegenerate,
                  ),
                  IconButton(
                    tooltip: 'مشاركة',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.share_outlined, size: 18),
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                    onPressed: () => Share.share(text),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<String> _imageData() {
    final images = msg['images'];
    if (images is List) {
      return images.whereType<Map>().take(4).map((image) {
        if (image['imagePath'] is String) return 'file:${image['imagePath']}';
        return image['imageBase64'] as String? ?? '';
      }).where((value) => value.isNotEmpty).toList();
    }

    if (msg['imagePath'] is String) return ['file:${msg['imagePath']}'];
    return msg['imageBase64'] is String
        ? [msg['imageBase64'] as String]
        : const [];
  }

  List<String> _pdfNames() {
    final pdfs = msg['pdfs'];
    if (pdfs is! List) return const [];
    return pdfs
        .whereType<Map>()
        .map((pdf) => pdf['name'] as String? ?? '')
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
  }

  Widget _imageWidget(
    String value, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
  }) {
    if (value.startsWith('file:')) {
      return Image.file(
        File(value.substring(5)),
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
      );
    }
    return Image.memory(
      base64Decode(value),
      width: width,
      height: height,
      fit: fit,
      gaplessPlayback: true,
    );
  }

  void _showImageViewer(BuildContext context, String image) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(
          minScale: 0.8,
          maxScale: 5,
          child: _imageWidget(image),
        ),
      ),
    );
  }

  Widget _buildAiResponse(
    BuildContext context,
    String text,
    ColorScheme colorScheme,
    bool isDark, {
    bool isOfflineResponse = false,
    bool isResearchResponse = false,
  }) {
    final accent = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    if (text.contains('**الكلمة / Word:**')) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF151F32) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: text.split('\n\n').map((line) {
            final match =
                RegExp(r'^\*\*(.+?):\*\*\s*(.*)$').firstMatch(line.trim());
            if (match == null) {
              return Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  line.replaceAll('*', ''),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontFamilyFallback: const ['Roboto'],
                    fontSize: fontSize,
                    height: 1.7,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              );
            }
            final label = match.group(1)!;
            final value = match.group(2)!;
            final isEnglish = RegExp(r'[A-Za-z]').hasMatch(value);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Directionality(
                textDirection: _directionFor(value),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$label: ',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontFamilyFallback: const ['Roboto'],
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      TextSpan(
                        text: value.replaceAll('**', ''),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontFamilyFallback: const ['Roboto'],
                          color: isEnglish ? accent : colorScheme.onSurface,
                          fontWeight: label.startsWith('الكلمة')
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontFamilyFallback: const ['Roboto'],
                    fontSize: fontSize,
                    height: 1.7,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      );
    }

    final codeBg = isDark ? const Color(0xFF151F32) : const Color(0xFFF1F5F9);
    final quoteBg = isDark
        ? const Color(0xFF151F32).withValues(alpha: 0.9)
        : const Color(0xFFF1F5F9);
    final borderColor = colorScheme.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.65);

    final styleSheet = MarkdownStyleSheet(
      p: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: colorScheme.onSurface.withValues(alpha: isDark ? 0.93 : 0.95),
      ),
      strong: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        color: colorScheme.onSurface,
      ),
      em: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize,
        fontStyle: FontStyle.normal,
        fontWeight: FontWeight.w600,
        color: colorScheme.onSurface.withValues(alpha: 0.92),
      ),
      h1: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize + 4,
        height: 1.45,
        fontWeight: FontWeight.w700,
        color: colorScheme.onSurface,
      ),
      h1Padding: const EdgeInsets.only(top: 10, bottom: 4),
      h2: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize + 2,
        height: 1.5,
        fontWeight: FontWeight.w700,
        color: colorScheme.onSurface,
      ),
      h2Padding: const EdgeInsets.only(top: 8, bottom: 3),
      h3: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize + 0.5,
        height: 1.55,
        fontWeight: FontWeight.w700,
        color: accent,
      ),
      h3Padding: const EdgeInsets.only(top: 6, bottom: 2),
      listBullet: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize,
        height: 1.6,
        color: colorScheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
      listIndent: 20,
      blockSpacing: 12,
      blockquote: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontSize: fontSize - 0.5,
        height: 1.6,
        color: colorScheme.onSurfaceVariant,
      ),
      blockquotePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      blockquoteDecoration: BoxDecoration(
        color: quoteBg,
        borderRadius: BorderRadius.circular(12),
        border: BorderDirectional(
          start: BorderSide(color: accent, width: 3.5),
        ),
      ),
      code: TextStyle(
        fontSize: fontSize - 1,
        fontFamily: 'monospace',
        color: accent,
        backgroundColor: codeBg,
      ),
      codeblockPadding: const EdgeInsets.all(14),
      codeblockDecoration: BoxDecoration(
        color: codeBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: borderColor, width: 1),
        ),
      ),
      tableBorder: TableBorder.all(color: borderColor, width: 1),
      tableHead: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        fontWeight: FontWeight.w700,
        color: colorScheme.onSurface,
        fontSize: 14,
      ),
      tableBody: TextStyle(
        fontFamily: 'Cairo',
        fontFamilyFallback: const ['Roboto'],
        color: colorScheme.onSurface,
        fontSize: 14,
        height: 1.6,
      ),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    );

    final normalizedLatex = _normalizeLatexDelimiters(text);
    // Display math is rendered through the inline syntax on purpose: a custom
    // block syntax makes flutter_markdown build a block node with a null tag,
    // which crashes the builder (and shows an empty grey box in release).
    final extensionSet = md.ExtensionSet(
      md.ExtensionSet.gitHubFlavored.blockSyntaxes,
      [_LatexInlineSyntax(), ...md.ExtensionSet.gitHubFlavored.inlineSyntaxes],
    );
    final builders = <String, MarkdownElementBuilder>{
      'latex': _LatexElementBuilder(
        textStyle: TextStyle(
          fontSize: fontSize,
          color: colorScheme.onSurface,
        ),
      ),
      if (isResearchResponse)
        'a': _ResearchLinkBuilder(colorScheme: colorScheme),
    };

    final paragraphs = _splitParagraphsPreservingBlocks(normalizedLatex)
        .map(_collapseDisplayMath)
        .expand(
          (paragraph) => isOfflineResponse
              ? _splitOfflineParagraphsByDirection(paragraph)
              : _splitParagraphsByDirection(paragraph),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < paragraphs.length; i++)
          if (paragraphs[i].trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: i == paragraphs.length - 1 ? 0 : 12),
              // Full width keeps English paragraphs aligned at the bubble's
              // start edge instead of shrinking to the right side.
              child: SizedBox(
                width: double.infinity,
                child: isOfflineResponse
                    ? _buildOfflineParagraph(
                        paragraphs[i].trim(),
                        styleSheet,
                        extensionSet,
                        builders,
                      )
                    : _buildResearchBlock(
                          context,
                          paragraphs[i].trim(),
                          colorScheme,
                          isDark,
                          includeCode: isResearchResponse,
                        ) ??
                        _buildInlineMathParagraph(
                          paragraphs[i].trim(),
                          colorScheme,
                        ) ??
                        Directionality(
                          textDirection: isResearchResponse
                              ? _researchDirectionFor(paragraphs[i].trim())
                              : _directionFor(paragraphs[i].trim()),
                          child: MarkdownBody(
                            data: paragraphs[i].trim(),
                            selectable: true,
                            styleSheet: styleSheet,
                            extensionSet: extensionSet,
                            builders: builders,
                          ),
                        ),
              ),
            ),
      ],
    );
  }

  static final RegExp _inlineMathPattern = RegExp(r'\$\$([\s\S]+?)\$\$|\$([^$\n]+?)\$');

  static final RegExp _markdownOnlyPattern = RegExp(
    r'(\[.*?\]\(.*?\)|^\s*[#>|]|```|\||^\s*[-*+]\s)',
  );

  /// Renders a paragraph as a word-wrap of Arabic text and LTR math runs.
  ///
  /// A single `Text.rich` cannot interleave RTL text with inline widget spans
  /// without breaking bidi order, so mixed paragraphs are laid out manually.
  Widget? _buildInlineMathParagraph(String paragraph, ColorScheme colorScheme) {
    if (paragraph.startsWith(r'$$')) return null;
    if (!_inlineMathPattern.hasMatch(paragraph)) return null;
    if (_markdownOnlyPattern.hasMatch(paragraph)) return null;

    final direction = _directionFor(paragraph);
    final baseStyle = TextStyle(
      fontFamily: 'Cairo',
      fontFamilyFallback: const ['Roboto'],
      fontSize: fontSize,
      height: 1.6,
      color: colorScheme.onSurface,
    );
    final runs = <Widget>[];
    var cursor = 0;

    void addText(String raw) {
      final cleaned = raw
          .replaceAll(RegExp(r'\*\*|__|`'), '')
          .replaceAll(RegExp(r'(^|\s)[*_](\S[^*_]*)[*_](?=\s|$)'), r'$1$2');
      for (final word in cleaned.split(RegExp(r'\s+'))) {
        if (word.isEmpty) continue;
        runs.add(Text(word, style: baseStyle));
      }
    }

    for (final match in _inlineMathPattern.allMatches(paragraph)) {
      addText(paragraph.substring(cursor, match.start));
      final formula = (match.group(1) ?? match.group(2) ?? '').trim();
      if (formula.isNotEmpty) {
        runs.add(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Math.tex(
              formula,
              textStyle: baseStyle.copyWith(fontSize: fontSize - 0.5),
              onErrorFallback: (_) => Text(
                formula,
                textDirection: TextDirection.ltr,
                style: baseStyle.copyWith(fontFamily: 'monospace'),
              ),
            ),
          ),
        );
      }
      cursor = match.end;
    }
    addText(paragraph.substring(cursor));
    if (runs.isEmpty) return null;

    return Align(
      alignment: direction == TextDirection.rtl
          ? Alignment.centerRight
          : Alignment.centerLeft,
      child: Wrap(
        textDirection: direction,
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        runSpacing: 6,
        children: runs,
      ),
    );
  }

  Widget? _buildResearchBlock(
    BuildContext context,
    String text,
    ColorScheme colorScheme,
    bool isDark, {
    bool includeCode = true,
  }) {
    final trimmed = text.trim();
    final fence = RegExp(
      r'^```([^\n`]*)\n?([\s\S]*?)\n?```$',
    ).firstMatch(trimmed);
    if (includeCode && fence != null) {
      return _buildResearchCodeCard(
        context,
        (fence.group(1) ?? '').trim(),
        (fence.group(2) ?? '').trimRight(),
        colorScheme,
        isDark,
      );
    }
    final nonEmpty = trimmed
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .toList(growable: false);
    if (nonEmpty.isNotEmpty &&
        nonEmpty.every((line) => line.trimLeft().startsWith('>'))) {
      final content = nonEmpty
          .map((line) => line.trimLeft().replaceFirst(RegExp(r'^>\s?'), ''))
          .join('\n')
          .trim();
      if (content.isNotEmpty) {
        return _buildResearchQuoteCard(content, colorScheme, isDark);
      }
    }
    if (nonEmpty.length >= 2 &&
        nonEmpty.every((line) => line.trimLeft().startsWith('|'))) {
      final table = _buildResearchTable(nonEmpty, colorScheme);
      if (table != null) return table;
    }
    return null;
  }

  Widget _buildResearchCodeCard(
    BuildContext context,
    String language,
    String code,
    ColorScheme colorScheme,
    bool isDark,
  ) {
    final background =
        isDark ? const Color(0xFF111827) : const Color(0xFF172033);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 8, 6),
              child: Row(
                children: [
                  Text(
                    language.isEmpty ? 'code' : language,
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _copyWithFeedback(context, code),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: Text(
                      language.toLowerCase() == 'python'
                          ? 'نسخ كود Python'
                          : 'نسخ الكود',
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF93C5FD),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFF334155)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              code,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                color: Color(0xFFE2E8F0),
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResearchQuoteCard(
    String content,
    ColorScheme colorScheme,
    bool isDark,
  ) {
    final background =
        isDark ? const Color(0xFF17263A) : const Color(0xFFEFF6FC);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
        border: BorderDirectional(
          start: BorderSide(color: colorScheme.primary, width: 4),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.format_quote_rounded,
            size: 19,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              content,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15.5,
                height: 1.6,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget? _buildResearchTable(
    List<String> lines,
    ColorScheme colorScheme,
  ) {
    final rows = <List<String>>[];
    for (final line in lines) {
      final trimmed = line.trim();
      if (RegExp(r'^\|?[\s:|-]+\|?$').hasMatch(trimmed) &&
          trimmed.contains('-')) {
        continue;
      }
      final cells = trimmed
          .replaceFirst(RegExp(r'^\|'), '')
          .replaceFirst(RegExp(r'\|$'), '')
          .split('|')
          .map(_cleanResearchCell)
          .toList(growable: false);
      if (cells.isNotEmpty) rows.add(cells);
    }
    if (rows.isEmpty) return null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
        children: [
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
            TableRow(
              decoration: rowIndex == 0
                  ? BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(
                        alpha: 0.55,
                      ),
                    )
                  : null,
              children: [
                for (final cell in rows[rowIndex])
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Text(
                      cell,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 14,
                        height: 1.6,
                        fontWeight: rowIndex == 0
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static String _cleanResearchCell(String value) => value
      .replaceAll(RegExp(r'\*\*|__|`'), '')
      .replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\([^)]*\)'),
        (match) => match.group(1) ?? '',
      )
      .trim();

  bool _canModifyResponse() {
    if (msg['isError'] == true) return false;
    final modelId = msg['modelId'];
    if (modelId == 'research-mode') {
      return msg['researchPlanPending'] != true && !_researchRunning;
    }
    return modelId == 'general-mode' ||
        modelId == 'curriculum-mode' ||
        modelId == 'gemini-curriculum';
  }

  String _copyText(String text, bool isOfflineResponse, bool isResearchResponse) {
    if (isResearchResponse) {
      return AssistantText.cleanResearchForCopy(
        text,
        sources: msg['researchSources'] is List
            ? (msg['researchSources'] as List).whereType<Map>().toList()
            : null,
      );
    }
    if (!isOfflineResponse && msg['modelId'] != 'debate-mode') {
      return AssistantText.cleanMarkdownForCopy(text);
    }
    return text;
  }

  Future<void> _showModifyResponseMenu(BuildContext context) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromLTRB(
      overlay.size.width - 210,
      overlay.size.height - 190,
      12,
      12,
    );
    final selection = await showMenu<String>(
      context: context,
      position: position,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: const [
        PopupMenuItem(
          value: 'summarize',
          child: Text('لخّصه في نقاط', style: TextStyle(fontFamily: 'Cairo')),
        ),
        PopupMenuItem(
          value: 'expand',
          child: Text('اشرحه بتفصيل أكتر', style: TextStyle(fontFamily: 'Cairo')),
        ),
        PopupMenuItem(
          value: 'simplify',
          child: Text('بسّطه أكتر', style: TextStyle(fontFamily: 'Cairo')),
        ),
      ],
    );
    if (context.mounted && selection != null) {
      onModifyResponse?.call(selection);
    }
  }

  Widget _buildOfflineParagraph(
    String text,
    MarkdownStyleSheet styleSheet,
    md.ExtensionSet extensionSet,
    Map<String, MarkdownElementBuilder> builders,
  ) {
    final direction = AssistantText.offlineDirectionFor(text);
    return Row(
      textDirection: direction,
      children: [
        Expanded(
          child: Directionality(
            textDirection: direction,
            child: MarkdownBody(
              data: text,
              selectable: true,
              styleSheet: styleSheet,
              extensionSet: extensionSet,
              builders: builders,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAcademicDocumentCard(
    BuildContext context,
    Map msg,
    ColorScheme colorScheme,
    bool isDark,
  ) {
    final title = (msg['researchDocumentTitle'] as String?)?.trim().isNotEmpty == true
        ? (msg['researchDocumentTitle'] as String).trim()
        : 'Academic Research Paper';
    final abstractText = (msg['researchAbstract'] as String?)?.trim().isNotEmpty == true
        ? (msg['researchAbstract'] as String).trim()
        : (msg['text'] as String? ?? '').trim();
    final pageCount = msg['researchPageCount'] as int? ?? 1;
    final rawSources = msg['researchSources'];
    final sources = rawSources is List
        ? rawSources.whereType<Map>().toList(growable: false)
        : const <Map>[];
    final verifiedCount = sources
        .where((s) => s['uri'] is String && (s['uri'] as String).isNotEmpty)
        .length;
    final isEn = RegExp(r'[A-Za-z]').allMatches(title).length >
        RegExp(r'[\u0600-\u06FF]').allMatches(title).length;

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [
                  colorScheme.surfaceContainerHigh,
                  colorScheme.primaryContainer.withValues(alpha: 0.25),
                ]
              : [
                  Colors.white,
                  colorScheme.primaryContainer.withValues(alpha: 0.18),
                ],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.3),
        ),
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Badges Row
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _docBadge(
                colorScheme,
                icon: Icons.workspace_premium_rounded,
                label: 'Academic HIGH',
                color: colorScheme.primary,
              ),
              _docBadge(
                colorScheme,
                icon: Icons.menu_book_rounded,
                label: '$pageCount صفحة',
                color: Colors.indigo,
              ),
              _docBadge(
                colorScheme,
                icon: Icons.verified_rounded,
                label: '$verifiedCount مصدر موثق',
                color: Colors.green,
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Document Title
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.picture_as_pdf_rounded,
                  color: colorScheme.primary,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Directionality(
                  textDirection: isEn ? TextDirection.ltr : TextDirection.rtl,
                  child: Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (abstractText.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLowest.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isEn ? 'Executive Abstract' : 'الملخص التنفيذي',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Directionality(
                    textDirection: isEn ? TextDirection.ltr : TextDirection.rtl,
                    child: Text(
                      ResearchText.stripExecutionDisclaimers(
                        ResearchText.stripRawLatexEnvironments(abstractText),
                      ),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12.5,
                        height: 1.55,
                        color: colorScheme.onSurface.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          // Direct export grid: two primary PDF templates, then Word and the
          // source list. Every PDF button builds its document and opens the
          // native share/save sheet immediately - no second sheet in between.
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () =>
                      onResearchAction?.call(ResearchExportAction.exportPdfStandard),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text(
                    'PDF قياسي',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () =>
                      onResearchAction?.call(ResearchExportAction.exportPdfLuxury),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text(
                    'PDF فاخر',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => onResearchAction?.call(ResearchExportAction.exportWord),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text(
                    'تحميل Word (.doc)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: sources.isEmpty
                      ? null
                      : () => _showSourcesSheet(context, sources, colorScheme),
                  icon: const Icon(Icons.library_books_outlined, size: 18),
                  label: const Text(
                    'عرض المصادر',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _docBadge(
    ColorScheme cs, {
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  void _showSourcesSheet(
    BuildContext context,
    List<Map> sources,
    ColorScheme cs,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        maxChildSize: 0.85,
        builder: (_, controller) => ListView.separated(
          controller: controller,
          padding: const EdgeInsets.all(16),
          itemCount: sources.length,
          separatorBuilder: (_, __) => const Divider(height: 16),
          itemBuilder: (_, index) {
            final source = sources[index];
            final sTitle = source['title']?.toString() ?? 'Source ${index + 1}';
            final sUri = source['uri']?.toString() ?? '';
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 13,
                backgroundColor: cs.primary.withValues(alpha: 0.12),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
              ),
              title: Text(
                sTitle,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: sUri.isNotEmpty
                  ? Text(
                      ResearchText.decodeUrl(sUri),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: cs.primary),
                    )
                  : null,
            );
          },
        ),
      ),
    );
  }

  /// `researchIsRunning` is the only live-run signal; `researchStatus` is a
  /// label and may be stale after a restart. A message without the flag counts
  /// as stopped.
  bool get _researchRunning => msg['researchIsRunning'] == true;

  Widget _buildResearchLiveCanvas(Map msg, ColorScheme colorScheme) {
    final isRunning = _researchRunning;
    final status = msg['researchStatus'] as String? ?? '';
    final rawLog = msg['researchLog'];
    final log = rawLog is List
        ? rawLog.whereType<String>().toList(growable: false)
        : const <String>[];
    final rawChapters = msg['researchChapters'];
    final chapters = rawChapters is List
        ? rawChapters.whereType<Map>().toList(growable: false)
        : const <Map>[];
    final startedAtMs = msg['researchStartedAt'] is num
        ? (msg['researchStartedAt'] as num).toInt()
        : null;
    final finishedAtMs = msg['researchFinishedAt'] is num
        ? (msg['researchFinishedAt'] as num).toInt()
        : null;
    final rawTrace = msg['researchTrace'];
    final trace = rawTrace is List
        ? rawTrace
              .whereType<Map>()
              .map((entry) => Map<String, dynamic>.from(entry))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    final isAcademicHigh =
        msg['researchPath'] == 'academic' && msg['researchDepth'] == 'high';
    final missingChapters = _recoveryMissingChapters();
    return ResearchProgressTracker(
      isRunning: isRunning,
      status: status,
      log: log,
      chapters: chapters,
      startedAtMs: startedAtMs,
      finishedAtMs: finishedAtMs,
      colorScheme: colorScheme,
      isAcademicHigh: isAcademicHigh,
      phase: msg['researchPhase'] as String? ?? '',
      trace: trace,
      missingChapters: missingChapters,
      onStop: isRunning && onResearchAction != null
          ? () => onResearchAction?.call(ResearchExportAction.stopResearch)
          : null,
      onRetryRemaining: missingChapters.isNotEmpty && !isRunning
          // The controller resumes from the persisted recovery state or the
          // engine checkpoint, and only re-runs the locked plan when neither
          // holds a finished chapter — a retry never restarts from Chapter 1.
          ? () => onResearchAction?.call(ResearchExportAction.resumeMissing)
          : null,
      onRetryChapter: onResearchAction == null
          ? null
          : (number) => onResearchAction?.call(
              ResearchExportAction.retryChapter(number),
            ),
    );
  }

  /// Chapter numbers still missing for a partially written research run,
  /// persisted with the message so the recovery card survives app restarts.
  List<int> _recoveryMissingChapters() {
    final rawRecovery = msg['researchRecovery'];
    if (rawRecovery is Map) {
      final rawMissing = rawRecovery['missingChapters'];
      if (rawMissing is List) {
        final missing = rawMissing
            .whereType<num>()
            .map((number) => number.toInt())
            .where((number) => number > 0)
            .toList(growable: false);
        if (missing.isNotEmpty) return missing;
      }
    }
    // Runs persisted before the recovery state existed only know which chapter
    // states are unfinished; the controller rebuilds their recovery state from
    // the engine checkpoint before it decides how to continue.
    final rawChapters = msg['researchChapters'];
    if (rawChapters is! List) return const [];
    return [
      for (final chapter in rawChapters.whereType<Map>())
        if (chapter['status'] != 'done' &&
            chapter['status'] != 'review' &&
            chapter['index'] is num)
          (chapter['index'] as num).toInt() + 1,
    ];
  }

  Widget _buildResearchApprovalGate(
    BuildContext context,
    Map msg,
    ColorScheme colorScheme,
  ) {
    final busy = _researchRunning;
    final package = msg['researchPackage'] is Map
        ? msg['researchPackage'] as Map
        : null;
    final academic = msg['researchPath'] == 'academic';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: colorScheme.tertiaryContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colorScheme.tertiary.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 20,
                  color: colorScheme.tertiary,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'بوابة اعتماد الخطة والأدلة',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        'راجع الخطة والمصادر المستخلصة، ثم اعتمد البدء أو اطلب استكمال النواقص.',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () => onResearchAction?.call(ResearchExportAction.executePlan),
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(
                  academic
                      ? 'اعتماد الخطة والمصادر (بدء الكتابة)'
                      : 'ابدأ تنفيذ البحث',
                ),
              ),
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => onResearchAction?.call(ResearchExportAction.editPlan),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('تعديل الخطة'),
              ),
              if (package != null)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => onResearchAction?.call(ResearchExportAction.extendEvidence),
                  icon: const Icon(Icons.travel_explore_rounded),
                  label: const Text('استكمال البحث لسد النواقص'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResearchPackage(
    BuildContext context,
    Map msg,
    ColorScheme colorScheme,
  ) {
    final package = msg['researchPackage'] as Map;
    final cards = package['cards'] is List
        ? (package['cards'] as List).whereType<Map>().toList(growable: false)
        : const <Map>[];
    final gaps = package['gaps'] is List
        ? (package['gaps'] as List).whereType<String>().toList(growable: false)
        : const <String>[];
    final conflicts = package['conflicts'] is List
        ? (package['conflicts'] as List)
              .whereType<String>()
              .toList(growable: false)
        : const <String>[];
    final plan = package['plan'] is Map ? package['plan'] as Map : const {};
    final fullText = cards
        .where((card) => (card['fullText']?.toString() ?? '').isNotEmpty)
        .length;
    final abstracts = cards
        .where((card) => (card['abstractText']?.toString() ?? '').isNotEmpty)
        .length;
    final round = package['round'];
    final curriculum = package['curriculum'] is Map
        ? package['curriculum'] as Map
        : null;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.science_outlined,
                  size: 19,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'حزمة الخطة والأدلة',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                if (round is int)
                  Chip(
                    label: Text(
                      'الجولة $round',
                      style: const TextStyle(fontSize: 11),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
              ],
            ),
            if (plan['title'] is String &&
                (plan['title'] as String).trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  plan['title'] as String,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ),
            if (curriculum != null && msg['researchPath'] == 'school')
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '📚 مرتبط بالمنهج: ${curriculum['subject'] ?? ''} — '
                  '${curriculum['title'] ?? ''}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    color: colorScheme.primary,
                    fontSize: 12,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _researchBadge(
                    colorScheme,
                    '${cards.length} بطاقة دليل',
                    Icons.library_books_outlined,
                  ),
                  _researchBadge(
                    colorScheme,
                    '$fullText نص كامل',
                    Icons.description_outlined,
                  ),
                  _researchBadge(
                    colorScheme,
                    '$abstracts ملخص دراسة',
                    Icons.article_outlined,
                  ),
                ],
              ),
            ),
            if (gaps.isNotEmpty)
              _researchNoticeList(
                colorScheme,
                'فجوات ونواقص',
                gaps,
                Icons.report_problem_outlined,
                colorScheme.error,
              ),
            if (conflicts.isNotEmpty)
              _researchNoticeList(
                colorScheme,
                'تعارضات محتملة',
                conflicts,
                Icons.balance_rounded,
                Colors.orange,
              ),
            if (cards.isNotEmpty)
              Theme(
                data: Theme.of(context).copyWith(
                  dividerColor: Colors.transparent,
                ),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.storage_rounded,
                    size: 19,
                    color: colorScheme.primary,
                  ),
                  title: Text(
                    'درج الأدلة البحثي (${cards.length})',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    for (var index = 0; index < cards.length; index++)
                      _buildEvidenceCardTile(
                        cards[index],
                        index + 1,
                        colorScheme,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _researchBadge(
    ColorScheme colorScheme,
    String label,
    IconData icon,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: colorScheme.primary.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: colorScheme.primary),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            color: colorScheme.onSurface,
          ),
        ),
      ],
    ),
  );

  Widget _researchNoticeList(
    ColorScheme colorScheme,
    String title,
    List<String> items,
    IconData icon,
    Color color,
  ) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 5),
            Text(
              title,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
        for (final item in items.take(6))
          Padding(
            padding: const EdgeInsets.only(top: 3, right: 2),
            child: Text(
              '• $item',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _buildEvidenceCardTile(
    Map card,
    int number,
    ColorScheme colorScheme,
  ) {
    final kind = card['kind']?.toString() ?? 'snippet';
    final kindLabel = switch (kind) {
      'fulltext' => 'نص كامل',
      'abstract' => 'ملخص دراسة',
      'pdf' => 'ملف مرفوع',
      _ => 'مقتطف',
    };
    final authors = card['authors'] is List
        ? (card['authors'] as List).whereType<String>().join('، ')
        : '';
    final year = card['year'];
    final uri = card['uri']?.toString();
    final credibility = card['credibility']?.toString();
    final excerpt = (card['excerpt'] ?? card['abstractText'] ?? card['fullText'])
        ?.toString();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '[$number] ',
                style: TextStyle(fontFamily: 'Cairo', color: colorScheme.primary),
              ),
              Expanded(
                child: Text(
                  card['title']?.toString() ?? 'مصدر',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                _researchBadge(colorScheme, kindLabel, Icons.notes_rounded),
                if (year != null)
                  _researchBadge(
                    colorScheme,
                    year.toString(),
                    Icons.event_outlined,
                  ),
                if (credibility != null)
                  _researchBadge(
                    colorScheme,
                    'موثوقية $credibility',
                    Icons.verified_outlined,
                  ),
              ],
            ),
          ),
          if (authors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                authors,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (excerpt != null && excerpt.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                excerpt.length > 220 ? '${excerpt.substring(0, 220)}…' : excerpt,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (uri != null && uri.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.link_rounded,
                    size: 13,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      ResearchText.shortUrl(uri),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: colorScheme.primary,
                        fontSize: 11,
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

  Widget _buildResearchFileCard(
    BuildContext context,
    Map export,
    ColorScheme colorScheme,
  ) {
    final name = export['name']?.toString() ?? 'بحث';
    final format = export['format']?.toString() ?? 'doc';
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              format == 'pdf'
                  ? Icons.picture_as_pdf_outlined
                  : Icons.description_outlined,
              color: colorScheme.primary,
              size: 30,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () => onResearchAction?.call(ResearchExportAction.shareFile),
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('حفظ / مشاركة الملف'),
            ),
          ],
        ),
      ),
    );
  }

  String _researchCopyText(String text, Object? rawSources) {
    final cleanText = AssistantText.cleanResearchForCopy(text);
    if (rawSources is! List) return cleanText;
    final sources = rawSources.whereType<Map>().toList(growable: false);
    if (sources.isEmpty) return cleanText;
    final sourceLines = <String>[];
    for (var index = 0; index < sources.length; index++) {
      final source = sources[index];
      final uri = source['uri'];
      sourceLines.add(
        '[${index + 1}] ${source['title'] ?? source['fileName'] ?? 'مصدر'}'
        '${uri is String ? ' — ${ResearchText.decodeUrl(uri)}' : ''}',
      );
    }
    return '$cleanText\n\nالمصادر:\n${sourceLines.join('\n')}';
  }

  String _normalizeLatexDelimiters(String input) {
    final codeBlocks = <String>[];
    final inlineCodes = <String>[];

    var processed = input.replaceAllMapped(RegExp(r'```[\s\S]*?```'), (match) {
      codeBlocks.add(match.group(0)!);
      return '___CODE_BLOCK_${codeBlocks.length - 1}___';
    });

    processed = processed.replaceAllMapped(RegExp(r'`[^`\n]+`'), (match) {
      inlineCodes.add(match.group(0)!);
      return '___INLINE_CODE_${inlineCodes.length - 1}___';
    });

    processed = processed
        .replaceAllMapped(
          RegExp(r'\\\[([\s\S]+?)\\\]'),
          (match) => '\n\n\$\$${match.group(1)!.trim()}\$\$\n\n',
        )
        .replaceAllMapped(
          RegExp(r'\\\(([\s\S]+?)\\\)'),
          (match) => '\$${match.group(1)!.trim()}\$',
        );

    for (var i = 0; i < inlineCodes.length; i++) {
      processed = processed.replaceFirst('___INLINE_CODE_${i}___', inlineCodes[i]);
    }
    for (var i = 0; i < codeBlocks.length; i++) {
      processed = processed.replaceFirst('___CODE_BLOCK_${i}___', codeBlocks[i]);
    }

    return processed;
  }

  /// Folds a multi-line `$$ ... $$` block onto one line so it is parsed as
  /// inline math inside a single paragraph.
  String _collapseDisplayMath(String paragraph) {
    if (paragraph.trimLeft().startsWith('```')) return paragraph;
    if (!paragraph.contains(r'$$')) return paragraph;
    return paragraph.replaceAllMapped(
      RegExp(r'\$\$([\s\S]*?)\$\$'),
      (match) => '\$\$${match.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim()}\$\$',
    );
  }

  List<String> _splitParagraphsPreservingBlocks(String input) {
    final result = <String>[];
    final buffer = StringBuffer();
    final lines = input.split('\n');
    var inCodeBlock = false;
    var inMathBlock = false;
    var consecutiveBlankLines = 0;

    void flush() {
      final content = buffer.toString().trim();
      if (content.isNotEmpty) result.add(content);
      buffer.clear();
    }

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        inCodeBlock = !inCodeBlock;
      } else if (!inCodeBlock && trimmed.startsWith(r'$$')) {
        final isSingleLineBlock = trimmed.length > 4 && trimmed.endsWith(r'$$');
        if (!isSingleLineBlock) {
          inMathBlock = !inMathBlock;
        }
      }

      if (!inCodeBlock && !inMathBlock && trimmed.isEmpty) {
        consecutiveBlankLines++;
        if (consecutiveBlankLines == 1) {
          flush();
        }
      } else {
        consecutiveBlankLines = 0;
        if (buffer.isNotEmpty) buffer.writeln();
        buffer.write(line);
      }
    }
    flush();
    return result;
  }

  List<String> _splitParagraphsByDirection(String paragraph) {
    if (paragraph.startsWith('```') || paragraph.startsWith(r'$$')) {
      return [paragraph];
    }

    final lines = paragraph.split('\n');
    final result = <String>[];
    final buffer = StringBuffer();
    TextDirection? direction;

    void flush() {
      final content = buffer.toString().trim();
      if (content.isNotEmpty) result.add(content);
      buffer.clear();
    }

    for (final line in lines) {
      final lineDirection = _directionFor(line);
      if (direction != null && direction != lineDirection) flush();
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.write(line);
      direction = lineDirection;
    }
    flush();
    return result;
  }

  List<String> _splitOfflineParagraphsByDirection(String paragraph) {
    if (paragraph.startsWith('```') || paragraph.startsWith(r'$$')) {
      return [paragraph];
    }
    final result = <String>[];
    final buffer = StringBuffer();
    TextDirection? direction;

    void flush() {
      final content = buffer.toString().trim();
      if (content.isNotEmpty) result.add(content);
      buffer.clear();
    }

    for (final line in paragraph.split('\n')) {
      final lineDirection = AssistantText.offlineDirectionFor(line);
      if (direction != null && direction != lineDirection) flush();
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.write(line);
      direction = lineDirection;
    }
    flush();
    return result;
  }

  TextDirection _directionFor(String text) {
    return AssistantText.directionFor(text);
  }

  /// Research documents are Arabic-first: keep slight Latin noise (URLs,
  /// acronyms) from flipping a whole block to LTR.
  TextDirection _researchDirectionFor(String text) {
    final direction = AssistantText.directionFor(text);
    if (direction == TextDirection.rtl) return TextDirection.rtl;
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latin = RegExp('[A-Za-z]').allMatches(text).length;
    return arabic > latin ? TextDirection.rtl : TextDirection.ltr;
  }

  void _copyWithFeedback(BuildContext context, String text) {
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('تم النسخ ✓'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Future<void> _showUserOptionsMenu(
    BuildContext context,
    String text,
    Offset globalPosition,
  ) async {
    final colorScheme = Theme.of(context).colorScheme;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(globalPosition, globalPosition),
      Offset.zero & overlay.size,
    );

    final selection = await showMenu<String>(
      context: context,
      position: position,
      color: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        if (text.isNotEmpty)
          const PopupMenuItem<String>(
            value: 'copy',
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.copy_rounded, size: 19),
                  SizedBox(width: 10),
                  Text('نسخ الرسالة', style: TextStyle(fontFamily: 'Cairo')),
                ],
              ),
            ),
          ),
        const PopupMenuItem<String>(
          value: 'edit',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.edit_outlined, size: 19),
                SizedBox(width: 10),
                Text('تعديل الرسالة', style: TextStyle(fontFamily: 'Cairo')),
              ],
            ),
          ),
        ),
      ],
    );

    if (!context.mounted || selection == null) return;
    if (selection == 'copy') {
      _copyWithFeedback(context, text);
    } else if (selection == 'edit') {
      HapticFeedback.selectionClick();
      onEdit();
    }
  }

  Future<void> _showAiOptionsMenu(
    BuildContext context,
    String text,
    Offset globalPosition,
  ) async {
    final colorScheme = Theme.of(context).colorScheme;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(globalPosition, globalPosition),
      Offset.zero & overlay.size,
    );

    final selection = await showMenu<String>(
      context: context,
      position: position,
      color: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        const PopupMenuItem<String>(
          value: 'copy',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.copy_rounded, size: 19),
                SizedBox(width: 10),
                Text('نسخ الرد', style: TextStyle(fontFamily: 'Cairo')),
              ],
            ),
          ),
        ),
        if (isLastAi && !isLoading)
          const PopupMenuItem<String>(
            value: 'regenerate',
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh_rounded, size: 19),
                  SizedBox(width: 10),
                  Text('إعادة التوليد', style: TextStyle(fontFamily: 'Cairo')),
                ],
              ),
            ),
          ),
        const PopupMenuItem<String>(
          value: 'share',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.share_outlined, size: 19),
                SizedBox(width: 10),
                Text('مشاركة', style: TextStyle(fontFamily: 'Cairo')),
              ],
            ),
          ),
        ),
      ],
    );

    if (!context.mounted || selection == null) return;
    if (selection == 'copy') {
      _copyWithFeedback(context, text);
    } else if (selection == 'regenerate') {
      HapticFeedback.lightImpact();
      onRegenerate();
    } else if (selection == 'share') {
      HapticFeedback.selectionClick();
      Share.share(text);
    }
  }
}

class _ThinkingDots extends StatefulWidget {
  final Color color;

  const _ThinkingDots({required this.color});

  @override
  State<_ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<_ThinkingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (index) {
          final phase = (_controller.value - index * 0.18) % 1.0;
          final bounce = (phase < 0.5 ? phase * 2 : (1.0 - phase) * 2).clamp(0.0, 1.0);
          return Container(
            margin: const EdgeInsetsDirectional.only(end: 5),
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withValues(alpha: 0.35 + bounce * 0.65),
            ),
            transform: Matrix4.translationValues(0, -3.5 * bounce, 0),
          );
        }),
      ),
    );
  }
}

class _LatexInlineSyntax extends md.InlineSyntax {
  _LatexInlineSyntax() : super(r'\$\$([\s\S]+?)\$\$|\$([^\$\n]+?)\$');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final blockContent = match.group(1);
    final inlineContent = match.group(2);
    final formula = (blockContent ?? inlineContent ?? '').trim();
    if (formula.isEmpty) return false;

    final element = md.Element.text('latex', formula);
    element.attributes['style'] = blockContent != null ? 'block' : 'inline';
    parser.addNode(element);
    return true;
  }
}

class _LatexElementBuilder extends MarkdownElementBuilder {
  final TextStyle textStyle;

  _LatexElementBuilder({required this.textStyle});

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final rawFormula = element.textContent.trim();
    if (rawFormula.isEmpty) return const SizedBox.shrink();
    final isBlock = element.attributes['style'] == 'block';
    final effectiveStyle = (preferredStyle ?? textStyle).copyWith(
      color: textStyle.color,
    );

    final mathWidget = Directionality(
      textDirection: TextDirection.ltr,
      child: Math.tex(
        rawFormula,
        textStyle: effectiveStyle,
        mathStyle: isBlock ? MathStyle.display : MathStyle.text,
        onErrorFallback: (_) => Text(
          rawFormula,
          textDirection: TextDirection.ltr,
          style: effectiveStyle.copyWith(fontFamily: 'monospace'),
        ),
      ),
    );

    if (isBlock) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Align(
          alignment: Alignment.center,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: mathWidget,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: mathWidget,
    );
  }
}


/// Renders research links as compact, single-line domain chips so long
/// percent-encoded URLs never wrap across the message body.
class _ResearchLinkBuilder extends MarkdownElementBuilder {
  _ResearchLinkBuilder({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final href = element.attributes['href'];
    if (href == null || href.trim().isEmpty) return null;
    final label = element.textContent.trim();
    final host = ResearchText.domainOf(href);
    final display = label.isEmpty || label == href || label == 'الرابط'
        ? host
        : '$label — $host';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      constraints: const BoxConstraints(maxWidth: 240),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        display,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11.5,
          color: colorScheme.primary,
        ),
      ),
    );
  }
}
