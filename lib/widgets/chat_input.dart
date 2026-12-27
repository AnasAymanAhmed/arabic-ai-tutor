import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import '../models/chat_attachment.dart';
import '../models/curriculum.dart';

class ChatInput extends StatefulWidget {
  final TextEditingController controller;
  final bool isLoading;
  final ValueChanged<List<ChatAttachment>> onSend;
  final VoidCallback onStop;
  final bool isDebateMode;
  final ValueChanged<String> onSuggestionSelected;

  const ChatInput({
    super.key,
    required this.controller,
    required this.isLoading,
    required this.onSend,
    required this.onStop,
    required this.isDebateMode,
    required this.onSuggestionSelected,
  });

  @override
  ChatInputState createState() => ChatInputState();
}

class ChatInputState extends State<ChatInput> {
  final ImagePicker _picker = ImagePicker();
  final ImageCropper _cropper = ImageCropper();
  final List<ChatAttachment> _attachments = [];
  final FocusNode _focusNode = FocusNode();
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant ChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  void _onFocusChanged() {
    if (mounted && _hasFocus != _focusNode.hasFocus) {
      setState(() => _hasFocus = _focusNode.hasFocus);
    }
  }

  Future<void> addSharedImagePath(String path) => _cropAndAddImage(path);

  Future<void> _pickImages(ImageSource source) async {
    try {
      final remaining = 4 - _attachments.length;
      if (remaining <= 0) {
        _showAttachmentLimit();
        return;
      }
      if (source == ImageSource.gallery) {
        final files = await _picker.pickMultiImage(
          imageQuality: 85,
          maxWidth: 1440,
          maxHeight: 1440,
        );
        for (final file in files.take(remaining)) {
          await _cropAndAddImage(file.path);
        }
        if (files.length > remaining) _showAttachmentLimit();
      } else {
        final file = await _picker.pickImage(
          source: source,
          imageQuality: 85,
          maxWidth: 1440,
          maxHeight: 1440,
        );
        if (file != null) {
          await _cropAndAddImage(file.path);
        }
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إرفاق الصورة: $error')),
      );
    }
  }

  Future<void> _cropAndAddImage(
    String sourcePath, {
    int? replaceIndex,
  }) async {
    if (replaceIndex == null && _attachments.length >= 4) {
      _showAttachmentLimit();
      return;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final foreground = isDark ? Colors.white : const Color(0xFF0F172A);
    final cropped = await _cropper.cropImage(
      sourcePath: sourcePath,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 88,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'عدّل اتجاه الصورة واقصّ من سؤالين إلى 4 أسئلة فقط',
          toolbarColor: background,
          toolbarWidgetColor: foreground,
          backgroundColor: background,
          activeControlsWidgetColor: Theme.of(context).colorScheme.primary,
          dimmedLayerColor: Colors.black.withValues(alpha: 0.65),
          cropFrameColor: Theme.of(context).colorScheme.primary,
          cropGridColor: Colors.white70,
          freeStyleCropEnabled: true,
          lockAspectRatio: false,
        ),
        IOSUiSettings(title: 'عدّل الاتجاه واقصّ 2 إلى 4 أسئلة'),
      ],
    );
    if (cropped == null || !mounted) return;
    final compressedBytes = await FlutterImageCompress.compressWithFile(
      cropped.path,
      minWidth: 1440,
      minHeight: 1440,
      quality: 88,
      autoCorrectionAngle: true,
      format: CompressFormat.jpeg,
    );
    if (compressedBytes == null || compressedBytes.isEmpty) {
      throw StateError('تعذر ضغط الصورة المرفقة.');
    }
    final attachment = ChatAttachment(
      bytes: compressedBytes,
      mimeType: 'image/jpeg',
      sourcePath: cropped.path,
    );
    if (!mounted) return;
    setState(() {
      if (replaceIndex == null) {
        _attachments.add(attachment);
      } else if (replaceIndex < _attachments.length) {
        _attachments[replaceIndex] = attachment;
      }
    });
  }

  Future<void> _recropAttachment(int index) async {
    try {
      var sourcePath = _attachments[index].sourcePath;
      if (sourcePath == null || !await File(sourcePath).exists()) {
        final directory = await getTemporaryDirectory();
        sourcePath =
            '${directory.path}/chat-crop-${DateTime.now().microsecondsSinceEpoch}.jpg';
        await File(sourcePath)
            .writeAsBytes(_attachments[index].bytes, flush: true);
      }
      await _cropAndAddImage(sourcePath, replaceIndex: index);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر قص الصورة من جديد: $error')),
        );
      }
    }
  }

  void _showAttachmentLimit() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('يمكن إرفاق 4 صور كحد أقصى.')),
    );
  }

  Future<void> _showImageSourceMenu() async {
    HapticFeedback.selectionClick();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('التقاط صورة'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('اختيار من المعرض'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (source != null) await _pickImages(source);
  }

  void _send() {
    HapticFeedback.lightImpact();
    widget.onSend(List.unmodifiable(_attachments));
    setState(() {
      _attachments.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final suggestions = widget.isDebateMode
        ? AppCurriculum.dictionarySuggestions(widget.controller.text)
        : const <String>[];
    final containerColor = isDark ? const Color(0xFF1E1F20) : const Color(0xFFF0F4F9);
    final borderColor = _hasFocus
        ? colorScheme.primary.withValues(alpha: isDark ? 0.65 : 0.7)
        : colorScheme.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.65);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: suggestions.isNotEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SizedBox(
                        height: 40,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: suggestions.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, index) => ActionChip(
                            label: Text(
                              suggestions[index],
                              textDirection:
                                  RegExp(r'[\u0600-\u06FF]').hasMatch(suggestions[index])
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                            ),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              widget.onSuggestionSelected(suggestions[index]);
                            },
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: _attachments.isNotEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SizedBox(
                        height: 70,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _attachments.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            if (index == _attachments.length) {
                              return IconButton.filledTonal(
                                tooltip: 'إضافة صورة',
                                onPressed:
                                    _attachments.length < 4 ? _showImageSourceMenu : null,
                                icon: const Icon(Icons.add),
                                style: IconButton.styleFrom(
                                  fixedSize: const Size(64, 64),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              );
                            }
                            return GestureDetector(
                              onTap: () => _recropAttachment(index),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: Image.memory(
                                      _attachments[index].bytes,
                                      width: 64,
                                      height: 64,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  PositionedDirectional(
                                    top: -5,
                                    end: -5,
                                    child: IconButton.filled(
                                      tooltip: 'إزالة الصورة',
                                      visualDensity: VisualDensity.compact,
                                      constraints:
                                          const BoxConstraints.tightFor(width: 24, height: 24),
                                      padding: EdgeInsets.zero,
                                      onPressed: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _attachments.removeAt(index));
                                      },
                                      icon: const Icon(Icons.close, size: 14),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsetsDirectional.fromSTEB(6, 5, 6, 5),
              decoration: BoxDecoration(
                color: containerColor,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: borderColor,
                  width: _hasFocus ? 1.4 : 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _hasFocus
                        ? colorScheme.primary.withValues(alpha: isDark ? 0.14 : 0.08)
                        : Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                    blurRadius: _hasFocus ? 26 : 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'إرفاق صورة أو استخدام الكاميرا',
                    onPressed: widget.isLoading ? null : _showImageSourceMenu,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    color: colorScheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: TextField(
                      focusNode: _focusNode,
                      controller: widget.controller,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(
                        hintText: 'اكتب سؤالك هنا...',
                        hintStyle: TextStyle(fontFamily: 'Cairo'),
                        filled: false,
                        contentPadding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: colorScheme.onSurface,
                        fontSize: 16,
                        height: 1.65,
                      ),
                      onSubmitted: (_) {
                        if (!widget.isLoading) _send();
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  _ActionButton(
                    isLoading: widget.isLoading,
                    enabled: widget.controller.text.trim().isNotEmpty ||
                        _attachments.isNotEmpty,
                    onPressed: widget.isLoading
                        ? () {
                            HapticFeedback.lightImpact();
                            widget.onStop();
                          }
                        : _send,
                    colorScheme: colorScheme,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final bool isLoading;
  final bool enabled;
  final VoidCallback onPressed;
  final ColorScheme colorScheme;

  const _ActionButton({
    required this.isLoading,
    required this.enabled,
    required this.onPressed,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    final active = isLoading || enabled;
    final color = isLoading ? colorScheme.error : colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? color : colorScheme.surfaceContainerHighest,
          boxShadow: active
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.34),
                    blurRadius: 14,
                    spreadRadius: 0.5,
                  ),
                ]
              : null,
        ),
        child: IconButton(
          tooltip: isLoading ? 'إيقاف' : 'إرسال',
          onPressed: active ? onPressed : null,
          color: active ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: animation,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: Icon(
              isLoading ? Icons.stop_rounded : Icons.arrow_upward_rounded,
              key: ValueKey(isLoading),
            ),
          ),
        ),
      ),
    );
  }
}
