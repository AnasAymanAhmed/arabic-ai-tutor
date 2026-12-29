import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:share_plus/share_plus.dart';
import '../models/curriculum.dart';
import '../utils/assistant_text.dart';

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
    final accent = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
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
            if (isResearchResponse && msg['researchStatus'] is String)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.18),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        msg['researchStatus'] as String,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: colorScheme.onSurface,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (isResearchResponse && msg['researchPlanPending'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => onResearchAction?.call('execute-plan'),
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: const Text('ابدأ تنفيذ البحث'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => onResearchAction?.call('edit-plan'),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('تعديل الخطة'),
                    ),
                  ],
                ),
              ),
            if (isResearchResponse && msg['researchSources'] is List)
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
            if (isResearchResponse && msg['researchSources'] is List)
              _buildResearchSources(
                context,
                msg['researchSources'] as List,
                colorScheme,
              ),
            if (isResearchResponse && msg['researchExport'] is Map)
              _buildResearchFileCard(
                context,
                msg['researchExport'] as Map,
                colorScheme,
              ),
            if (isResearchResponse &&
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
                      onPressed: () => onResearchAction?.call('export-pdf'),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => onResearchAction?.call('export-word'),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('Word'),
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
    final extensionSet = md.ExtensionSet(
      [_LatexBlockSyntax(), ...md.ExtensionSet.gitHubFlavored.blockSyntaxes],
      [_LatexInlineSyntax(), ...md.ExtensionSet.gitHubFlavored.inlineSyntaxes],
    );
    final builders = <String, MarkdownElementBuilder>{
      'latex': _LatexElementBuilder(
        textStyle: TextStyle(
          fontSize: fontSize,
          color: colorScheme.onSurface,
        ),
      ),
      'blockquote': _CalloutQuoteElementBuilder(
        colorScheme: colorScheme,
        isDark: isDark,
        textStyle: styleSheet.blockquote,
      ),
      'table': _ScrollableTableElementBuilder(
        colorScheme: colorScheme,
        textStyle: styleSheet.tableBody,
        headerStyle: styleSheet.tableHead,
      ),
      if (isResearchResponse)
        'pre': _ResearchCodeElementBuilder(
          colorScheme: colorScheme,
          isDark: isDark,
          onCopy: (code) => _copyWithFeedback(context, code),
        ),
    };

    final paragraphs = _splitParagraphsPreservingBlocks(normalizedLatex)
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
              child: isOfflineResponse
                  ? _buildOfflineParagraph(
                      paragraphs[i].trim(),
                      styleSheet,
                      extensionSet,
                      builders,
                    )
                  : Directionality(
                      textDirection: _directionFor(paragraphs[i].trim()),
                      child: MarkdownBody(
                        data: paragraphs[i].trim(),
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

  bool _canModifyResponse() {
    if (msg['isError'] == true) return false;
    final modelId = msg['modelId'];
    if (modelId == 'research-mode') {
      return msg['researchPlanPending'] != true &&
          msg['researchStatus'] == null;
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

  Widget _buildResearchSources(
    BuildContext context,
    List sources,
    ColorScheme colorScheme,
  ) {
    final validSources = sources.whereType<Map>().toList(growable: false);
    if (validSources.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'المصادر',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
            ),
            for (var index = 0; index < validSources.length; index++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '[${index + 1}] ',
                      style: TextStyle(color: colorScheme.primary),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            validSources[index]['title']?.toString() ?? 'مصدر',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          if (validSources[index]['authors'] is List ||
                              validSources[index]['year'] is int)
                            Text(
                              [
                                if (validSources[index]['authors'] is List)
                                  (validSources[index]['authors'] as List)
                                      .whereType<String>()
                                      .join('، '),
                                if (validSources[index]['year'] is int)
                                  validSources[index]['year'].toString(),
                              ].where((part) => part.isNotEmpty).join(' • '),
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          if (validSources[index]['snippet'] is String &&
                              (validSources[index]['snippet'] as String)
                                  .isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                (validSources[index]['snippet'] as String)
                                            .length >
                                        320
                                    ? '${(validSources[index]['snippet'] as String).substring(0, 320)}…'
                                    : validSources[index]['snippet'] as String,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          if (validSources[index]['uri'] is String)
                            SelectableText(
                              validSources[index]['uri'] as String,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                color: colorScheme.primary,
                                fontSize: 12,
                              ),
                            )
                          else if (validSources[index]['fileName'] is String)
                            Text(
                              'ملف المستخدم: ${validSources[index]['fileName']}'
                              '${validSources[index]['page'] is int ? ' • صفحة ${validSources[index]['page']}' : ''}',
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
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
              onPressed: () => onResearchAction?.call('share-file'),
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
      sourceLines.add(
        '[${index + 1}] ${source['title'] ?? source['fileName'] ?? 'مصدر'}'
        '${source['uri'] is String ? ' — ${source['uri']}' : ''}',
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

class _LatexBlockSyntax extends md.BlockSyntax {
  @override
  RegExp get pattern => RegExp(r'^\s*\$\$(.*)\$\$\s*$');

  static final RegExp _openPattern = RegExp(r'^\s*\$\$\s*$');

  @override
  bool canParse(md.BlockParser parser) {
    final line = parser.current.content;
    return pattern.hasMatch(line) || _openPattern.hasMatch(line);
  }

  @override
  md.Node? parse(md.BlockParser parser) {
    final firstLine = parser.current.content;
    final singleLineMatch = pattern.firstMatch(firstLine);
    if (singleLineMatch != null) {
      parser.advance();
      final formula = singleLineMatch.group(1)?.trim() ?? '';
      return md.Element.text('latex', formula)
        ..attributes['style'] = 'block';
    }

    // Multi-line $$ ... $$ block
    parser.advance();
    final buffer = StringBuffer();
    while (!parser.isDone) {
      final line = parser.current.content;
      parser.advance();
      if (_openPattern.hasMatch(line)) break;
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.write(line);
    }
    return md.Element.text('latex', buffer.toString().trim())
      ..attributes['style'] = 'block';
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

class _ResearchCodeElementBuilder extends MarkdownElementBuilder {
  final ColorScheme colorScheme;
  final bool isDark;
  final ValueChanged<String> onCopy;

  _ResearchCodeElementBuilder({
    required this.colorScheme,
    required this.isDark,
    required this.onCopy,
  });

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final code = element.textContent.replaceFirst(RegExp(r'\n$'), '');
    if (code.isEmpty) return const SizedBox.shrink();
    var language = 'code';
    for (final child in element.children ?? const <md.Node>[]) {
      if (child is md.Element && child.attributes['class'] is String) {
        language = (child.attributes['class'] as String)
            .replaceFirst('language-', '')
            .trim();
        break;
      }
    }
    final background =
        isDark ? const Color(0xFF111827) : const Color(0xFF172033);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.6)),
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
                    onPressed: () => onCopy(code),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('نسخ الكود'),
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
}

class _CalloutQuoteElementBuilder extends MarkdownElementBuilder {
  final ColorScheme colorScheme;
  final bool isDark;
  final TextStyle? textStyle;

  _CalloutQuoteElementBuilder({
    required this.colorScheme,
    required this.isDark,
    required this.textStyle,
  });

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final quoteColor =
        isDark ? const Color(0xFF17263A) : const Color(0xFFEFF6FC);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: quoteColor,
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
            child: SelectableText(
              element.textContent.trim(),
              style: (preferredStyle ?? textStyle)?.copyWith(height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScrollableTableElementBuilder extends MarkdownElementBuilder {
  final ColorScheme colorScheme;
  final TextStyle? textStyle;
  final TextStyle? headerStyle;

  _ScrollableTableElementBuilder({
    required this.colorScheme,
    required this.textStyle,
    required this.headerStyle,
  });

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    md.Element? sectionFor(String tag) {
      for (final child in element.children?.whereType<md.Element>() ??
          const <md.Element>[]) {
        if (child.tag == tag) return child;
      }
      return null;
    }

    final head = sectionFor('thead');
    final body = sectionFor('tbody');
    final rows = <TableRow>[];
    for (final section in [head, body]) {
      for (final row in section?.children?.whereType<md.Element>() ??
          const <md.Element>[]) {
        if (row.tag != 'tr') continue;
        final isHeader = identical(section, head);
        final cells = row.children
                ?.whereType<md.Element>()
                .where((cell) => cell.tag == 'th' || cell.tag == 'td') ??
            const <md.Element>[];
        rows.add(
          TableRow(
            decoration: isHeader
                ? BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                  )
                : null,
            children: [
              for (final cell in cells)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: SelectableText(
                    cell.textContent.trim(),
                    style: isHeader
                        ? (headerStyle ?? textStyle)
                        : (textStyle ?? preferredStyle),
                  ),
                ),
            ],
          ),
        );
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.65),
        ),
        children: rows,
      ),
    );
  }
}

