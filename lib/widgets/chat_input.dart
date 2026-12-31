import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

import '../models/chat_attachment.dart';
import '../utils/responsive_layout.dart';
import '../models/curriculum.dart';
import '../models/skill.dart';
import '../services/pdf_attachment_service.dart';

class ChatInput extends StatefulWidget {
  final TextEditingController controller;
  final bool isLoading;
  final bool isPreparingMessage;
  final ValueChanged<List<ChatAttachment>> onSend;
  final VoidCallback onStop;
  final bool isDebateMode;
  final bool isOfflineMode;
  final bool isOnlineModel;
  final bool isGeneralMode;
  final bool isResearchMode;
  final String subjectId;
  final List<Skill> skills;
  final ValueChanged<String> onSuggestionSelected;

  const ChatInput({
    super.key,
    required this.controller,
    required this.isLoading,
    required this.isPreparingMessage,
    required this.onSend,
    required this.onStop,
    required this.isDebateMode,
    required this.isOfflineMode,
    required this.isOnlineModel,
    required this.isGeneralMode,
    required this.isResearchMode,
    required this.subjectId,
    required this.skills,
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
  bool _isPreparingAttachment = false;

  bool get _isPreparing =>
      widget.isPreparingMessage || _isPreparingAttachment;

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

  Future<void> addSharedImagePath(String path) =>
      _withAttachmentPreparation(() => _addImageWithoutCropping(path));

  Future<void> _withAttachmentPreparation(
    Future<void> Function() action,
  ) async {
    if (_isPreparing) return;
    setState(() => _isPreparingAttachment = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _isPreparingAttachment = false);
    }
  }

  int get _photoCount => _attachments
      .where((attachment) => attachment.isImage && !attachment.isPdfPage)
      .length;

  bool get _hasPdf => _attachments.any(
    (attachment) => attachment.isPdfPage || attachment.isPdfText,
  );

  Match? _mentionMatch() {
    final text = widget.controller.text;
    final cursor = widget.controller.selection.isValid
        ? widget.controller.selection.extentOffset.clamp(0, text.length).toInt()
        : text.length;
    return RegExp(r'(^|[^A-Za-z0-9_])@([A-Za-z0-9_]*)$')
        .firstMatch(text.substring(0, cursor));
  }

  List<Skill> _mentionSuggestions() {
    if (widget.isDebateMode) return const [];
    final match = _mentionMatch();
    if (match == null) return const [];
    final query = (match.group(2) ?? '').toLowerCase();
    return widget.skills
        .where(
          (skill) =>
              (widget.isGeneralMode || skill.subjectId == widget.subjectId) &&
              skill.code.toLowerCase().startsWith(query),
        )
        .take(5)
        .toList(growable: false);
  }

  void _insertSkillMention(Skill skill) {
    final match = _mentionMatch();
    if (match == null) return;
    final text = widget.controller.text;
    final cursor = widget.controller.selection.isValid
        ? widget.controller.selection.extentOffset.clamp(0, text.length).toInt()
        : text.length;
    final tokenStart =
        cursor - match.group(0)!.length + (match.group(1)?.length ?? 0);
    final insertion = '@${skill.code} ';
    final updated = text.replaceRange(tokenStart, cursor, insertion);
    widget.controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: tokenStart + insertion.length),
    );
    _focusNode.requestFocus();
  }

  Future<void> _pickImages(ImageSource source) async {
    await _withAttachmentPreparation(() async {
      try {
        final remaining = 4 - _photoCount;
        if (remaining <= 0) {
          _showAttachmentLimit();
          return;
        }
        if (source == ImageSource.gallery) {
          final files = await _picker.pickMultiImage();
          for (final file in files.take(remaining)) {
            await _addImageWithoutCropping(file.path);
          }
          if (files.length > remaining) _showAttachmentLimit();
        } else {
          final file = await _picker.pickImage(source: source);
          if (file != null) {
            await _addImageWithoutCropping(file.path);
          }
        }
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر إرفاق الصورة: $error')));
      }
    });
  }

  Future<void> _addImageWithoutCropping(String sourcePath) async {
    if (_photoCount >= 4) {
      _showAttachmentLimit();
      return;
    }
    final compressedBytes = await FlutterImageCompress.compressWithFile(
      sourcePath,
      minWidth: 1440,
      minHeight: 1440,
      quality: 88,
      autoCorrectionAngle: true,
      format: CompressFormat.jpeg,
    );
    if (compressedBytes == null || compressedBytes.isEmpty) {
      throw StateError('تعذر تجهيز الصورة المرفقة.');
    }
    if (!mounted) return;
    setState(() {
      _attachments.add(
        ChatAttachment(
          bytes: compressedBytes,
          mimeType: 'image/jpeg',
          sourcePath: sourcePath,
        ),
      );
    });
  }

  Future<void> _cropAndAddImage(String sourcePath, {int? replaceIndex}) async {
    if (replaceIndex == null && _photoCount >= 4) {
      _showAttachmentLimit();
      return;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark
        ? const Color(0xFF0F172A)
        : const Color(0xFFF8FAFC);
    final foreground = isDark ? Colors.white : const Color(0xFF0F172A);
    final cropped = await _cropper.cropImage(
      sourcePath: sourcePath,
      maxWidth: 1440,
      maxHeight: 1440,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 88,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'تعديل الصورة',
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
    final compressedBytes = await File(cropped.path).readAsBytes();
    if (compressedBytes.isEmpty) throw StateError('تعذر تجهيز الصورة المرفقة.');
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
    await _withAttachmentPreparation(() async {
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
    });
  }

  void _showAttachmentLimit() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('يمكن إرفاق 4 صور، أو ملف PDF واحد حتى 15 صفحة مصوّرة.'),
      ),
    );
  }

  Future<void> _showImageSourceMenu() async {
    if (_isPreparing || widget.isLoading) return;
    HapticFeedback.selectionClick();
    final source = await showModalBottomSheet<_AttachmentSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('التقاط صورة'),
              onTap: () => Navigator.pop(context, _AttachmentSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('اختيار من المعرض'),
              onTap: () => Navigator.pop(context, _AttachmentSource.gallery),
            ),
            if (!widget.isDebateMode)
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: const Text('إرفاق ملف PDF'),
                onTap: () => Navigator.pop(context, _AttachmentSource.pdf),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (source == _AttachmentSource.camera) {
      await _pickImages(ImageSource.camera);
    } else if (source == _AttachmentSource.gallery) {
      await _pickImages(ImageSource.gallery);
    } else if (source == _AttachmentSource.pdf) {
      await _pickPdf();
    }
  }

  Future<void> _pickPdf() async {
    if (widget.isOfflineMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا يمكن إرفاق ملفات PDF في وضع الأوفلاين.'),
        ),
      );
      return;
    }
    if (!widget.isOnlineModel) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('إرفاق PDF متاح في نماذج الأونلاين فقط.')),
      );
      return;
    }
    if (_hasPdf) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يمكن إرفاق ملف PDF واحد في الرسالة.')),
      );
      return;
    }

    await _withAttachmentPreparation(() async {
      try {
        final selection = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          allowMultiple: false,
          withData: true,
        );
        final file = selection?.files.single;
        if (file == null) return;
        final bytes =
            file.bytes ??
            (file.path == null ? null : await File(file.path!).readAsBytes());
        if (bytes == null) {
          throw StateError('تعذر قراءة ملف PDF المحدد.');
        }
        final fileName = file.name;
        final attachments = <ChatAttachment>[];
        final result = await PdfAttachmentService.process(
          bytes,
          onScannedPage: (pageImage, pageNumber) async {
            final compressed = await FlutterImageCompress.compressWithList(
              pageImage,
              minWidth: 1200,
              minHeight: 1200,
              quality: 84,
              format: CompressFormat.jpeg,
            );
            if (compressed.isEmpty) {
              throw StateError('تعذر تجهيز صفحة PDF رقم $pageNumber كصورة.');
            }
            attachments.add(
              ChatAttachment(
                bytes: compressed,
                mimeType: 'image/jpeg',
                fileName: '$fileName - $pageNumber',
                pdfName: fileName,
              ),
            );
          },
        );
        attachments.insert(
          0,
          ChatAttachment(
            bytes: Uint8List(0),
            mimeType: 'application/pdf',
            fileName: fileName,
            textContent: result.extractedText,
            pageTexts: [
              for (final page in result.pages) page.text.trim(),
            ],
          ),
        );
        if (!mounted) return;
        setState(() => _attachments.addAll(attachments));
        if (result.pageCount > PdfAttachmentService.maxImagePages &&
            result.isScanned) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم إرفاق أول 15 صفحة فقط من الملف.')),
          );
        }
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر قراءة ملف PDF: $error')));
      }
    });
  }

  void _send() {
    if (_isPreparing || widget.isLoading) return;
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
    final mentionMatch = !widget.isDebateMode ? _mentionMatch() : null;
    final mentionSuggestions = _mentionSuggestions();
    final containerColor = isDark
        ? const Color(0xFF1E1F20)
        : const Color(0xFFF0F4F9);
    final borderColor = _hasFocus
        ? colorScheme.primary.withValues(alpha: isDark ? 0.65 : 0.7)
        : colorScheme.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.65);
    final isPreparing = _isPreparing;

    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = ResponsiveLayout.isCompact(constraints.maxWidth);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              ResponsiveLayout.composerPadding(constraints.maxWidth),
              compact ? 4 : 6,
              ResponsiveLayout.composerPadding(constraints.maxWidth),
              compact ? 6 : 10,
            ),
            child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isPreparing)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'جارٍ تجهيز المرفق...',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: mentionMatch != null
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(16),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 220),
                          child: mentionSuggestions.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: Text(
                                    'لا توجد مهارات متاحة لهذه المادة.',
                                    textDirection: TextDirection.rtl,
                                  ),
                                )
                              : ListView(
                                  shrinkWrap: true,
                                  children: [
                                    for (final skill in mentionSuggestions)
                                      ListTile(
                                        dense: true,
                                        leading: Text(skill.subject.emoji),
                                        title: Text(skill.name),
                                        subtitle: Text('@${skill.code}'),
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          _insertSkillMention(skill);
                                        },
                                      ),
                                  ],
                                ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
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
                                  RegExp(r'[\u0600-\u06FF]')
                                      .hasMatch(suggestions[index])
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
                          itemCount:
                              _attachments.length +
                              (_photoCount < 4 && _attachments.length < 20
                                  ? 1
                                  : 0),
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            if (index == _attachments.length) {
                              return IconButton.filledTonal(
                                tooltip: 'إضافة مرفق',
                                onPressed: _showImageSourceMenu,
                                icon: const Icon(Icons.add),
                                style: IconButton.styleFrom(
                                  fixedSize: const Size(64, 64),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              );
                            }
                            final attachment = _attachments[index];
                            if (attachment.isPdfText) {
                              return _PdfAttachmentPreview(
                                fileName: attachment.fileName ?? 'ملف PDF',
                                onRemove: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _attachments.removeAt(index));
                                },
                              );
                            }
                            return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: Image.memory(
                                    attachment.bytes,
                                      width: 64,
                                      height: 64,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                if (!attachment.isPdfPage)
                                  PositionedDirectional(
                                    bottom: -4,
                                    start: -4,
                                    child: IconButton.filledTonal(
                                      tooltip: 'تعديل الصورة',
                                      visualDensity: VisualDensity.compact,
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 26,
                                            height: 26,
                                          ),
                                      padding: EdgeInsets.zero,
                                      onPressed: () => _recropAttachment(index),
                                      icon: const Icon(Icons.edit, size: 14),
                                    ),
                                  ),
                                  PositionedDirectional(
                                    top: -5,
                                    end: -5,
                                    child: IconButton.filled(
                                    tooltip: 'إزالة المرفق',
                                      visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints.tightFor(
                                      width: 24,
                                      height: 24,
                                    ),
                                      padding: EdgeInsets.zero,
                                      onPressed: () {
                                        HapticFeedback.selectionClick();
                                      setState(
                                        () => _attachments.removeAt(index),
                                      );
                                      },
                                      icon: const Icon(Icons.close, size: 14),
                                    ),
                                  ),
                                ],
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
                        ? colorScheme.primary.withValues(
                            alpha: isDark ? 0.14 : 0.08,
                          )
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
                    onPressed: widget.isLoading || isPreparing
                        ? null
                        : _showImageSourceMenu,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    color: colorScheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: TextField(
                      focusNode: _focusNode,
                      controller: widget.controller,
                      enabled: !isPreparing,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      decoration: InputDecoration(
                        hintText: widget.isResearchMode
                            ? 'اكتب موضوع البحث أو أرفق مراجعك...'
                            : 'اكتب سؤالك هنا...',
                        hintMaxLines: 2,
                        hintStyle: TextStyle(fontFamily: 'Cairo'),
                        filled: false,
                        // RTL hint needs a generous start (right) inset so the
                        // leading «ا» of «اكتب موضوع البحث...» is never clipped
                        // on narrow screens.
                        contentPadding: const EdgeInsetsDirectional.only(
                          start: 16,
                          end: 12,
                          top: 12,
                          bottom: 12,
                        ),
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
                        if (!widget.isLoading && !isPreparing) _send();
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  _ActionButton(
                    isLoading: widget.isLoading,
                    isPreparing: isPreparing,
                    enabled:
                        widget.controller.text.trim().isNotEmpty ||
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
          );
        },
      ),
    );
  }
}

enum _AttachmentSource { camera, gallery, pdf }

class _PdfAttachmentPreview extends StatelessWidget {
  final String fileName;
  final VoidCallback onRemove;

  const _PdfAttachmentPreview({required this.fileName, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 132,
      height: 64,
      padding: const EdgeInsetsDirectional.only(start: 8, end: 2),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.picture_as_pdf_outlined, color: colorScheme.error),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              fileName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
          ),
          IconButton(
            tooltip: 'إزالة الملف',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 24, height: 24),
            padding: EdgeInsets.zero,
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 14),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final bool isLoading;
  final bool isPreparing;
  final bool enabled;
  final VoidCallback onPressed;
  final ColorScheme colorScheme;

  const _ActionButton({
    required this.isLoading,
    required this.isPreparing,
    required this.enabled,
    required this.onPressed,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    final active = isLoading || isPreparing || enabled;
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
          tooltip: isLoading
              ? 'إيقاف'
              : isPreparing
                  ? 'جارٍ التجهيز'
                  : 'إرسال',
          onPressed: isLoading
              ? onPressed
              : isPreparing || !enabled
                  ? null
                  : onPressed,
          color: active ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: animation,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: isPreparing
                ? const SizedBox(
                    key: ValueKey('preparing'),
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    isLoading ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                    key: ValueKey(isLoading),
                  ),
          ),
        ),
      ),
    );
  }
}
