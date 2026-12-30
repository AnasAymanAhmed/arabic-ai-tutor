import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/chat_attachment.dart';
import '../../services/ai_service.dart';

/// ورقة حل الماث: الإعدادات + التوليد + شكل الكراسة + تصدير PDF.
/// كل ما يخص الورقة معزول في هذا الملف حتى لا تتأثر باقي شاشات التطبيق بأي تعديل.

// ---------------------------------------------------------------------------
// إعدادات الورقة
// ---------------------------------------------------------------------------

enum MathSheetLanguage {
  arabic('عربي بالكامل'),
  english('إنجليزي بالكامل'),
  dualSide('مزدوج — شرح جانبي'),
  englishThenArabic('إنجليزي ثم عربي'),
  followQuestion('حسب لغة السؤال');

  const MathSheetLanguage(this.label);
  final String label;
}

enum MathSheetDetail {
  brief('مختصر'),
  normal('عادي'),
  detailed('مفصّل');

  const MathSheetDetail(this.label);
  final String label;
}

enum MathSheetPaper {
  notebook('كراسة'),
  ruled('مسطّرة'),
  classic('كلاسيك'),
  plain('أبيض'),
  dark('دارك');

  const MathSheetPaper(this.label);
  final String label;

  bool get isDark => this == MathSheetPaper.dark;

  bool get hasLines =>
      this == MathSheetPaper.notebook ||
      this == MathSheetPaper.ruled ||
      this == MathSheetPaper.classic;

  Color get paperColor {
    switch (this) {
      case MathSheetPaper.dark:
        return const Color(0xFF161B26);
      case MathSheetPaper.classic:
        return const Color(0xFFFBF7EC);
      default:
        return const Color(0xFFFFFFFF);
    }
  }

  Color get lineColor {
    switch (this) {
      case MathSheetPaper.dark:
        return const Color(0xFF2A3242);
      case MathSheetPaper.classic:
        return const Color(0xFFE7DFC9);
      default:
        return const Color(0xFFDCE6F2);
    }
  }
}

enum MathSheetHand {
  auto('حسب نمط الورقة'),
  handwriting('خط يد'),
  printed('مطبوع واضح');

  const MathSheetHand(this.label);
  final String label;
}

enum MathSheetMargin {
  red('أحمر'),
  blue('أزرق'),
  none('بدون');

  const MathSheetMargin(this.label);
  final String label;
}

enum MathSheetInk {
  blue('أزرق'),
  black('أسود'),
  gray('رصاصي');

  const MathSheetInk(this.label);
  final String label;

  Color get color {
    switch (this) {
      case MathSheetInk.blue:
        return const Color(0xFF1E4FA3);
      case MathSheetInk.black:
        return const Color(0xFF111827);
      case MathSheetInk.gray:
        return const Color(0xFF4B5563);
    }
  }
}

@immutable
class MathSheetSettings {
  final MathSheetLanguage language;
  final MathSheetDetail detail;
  final MathSheetPaper paper;
  final MathSheetHand hand;
  final MathSheetMargin margin;
  final MathSheetInk ink;
  final bool showGiven;
  final bool showRequired;
  final bool showFormula;
  final bool showSteps;
  final bool showAnswer;
  final bool showNote;
  final bool explainEachStep;
  final bool showUnits;
  final bool highlightAnswer;
  final bool arabicNumerals;
  final bool showRings;
  final bool autoExportPdf;
  final String headerTitle;
  final double fontSize;
  final String? templatePath;
  final double templateOpacity;

  const MathSheetSettings({
    this.language = MathSheetLanguage.followQuestion,
    this.detail = MathSheetDetail.normal,
    this.paper = MathSheetPaper.notebook,
    this.hand = MathSheetHand.auto,
    this.margin = MathSheetMargin.red,
    this.ink = MathSheetInk.blue,
    this.showGiven = true,
    this.showRequired = true,
    this.showFormula = true,
    this.showSteps = true,
    this.showAnswer = true,
    this.showNote = true,
    this.explainEachStep = true,
    this.showUnits = true,
    this.highlightAnswer = true,
    this.arabicNumerals = false,
    this.showRings = true,
    this.autoExportPdf = false,
    this.headerTitle = 'خطوات الحل',
    this.fontSize = 15,
    this.templatePath,
    this.templateOpacity = 1,
  });

  MathSheetSettings copyWith({
    MathSheetLanguage? language,
    MathSheetDetail? detail,
    MathSheetPaper? paper,
    MathSheetHand? hand,
    MathSheetMargin? margin,
    MathSheetInk? ink,
    bool? showGiven,
    bool? showRequired,
    bool? showFormula,
    bool? showSteps,
    bool? showAnswer,
    bool? showNote,
    bool? explainEachStep,
    bool? showUnits,
    bool? highlightAnswer,
    bool? arabicNumerals,
    bool? showRings,
    bool? autoExportPdf,
    String? headerTitle,
    double? fontSize,
    String? templatePath,
    bool clearTemplate = false,
    double? templateOpacity,
  }) {
    return MathSheetSettings(
      language: language ?? this.language,
      detail: detail ?? this.detail,
      paper: paper ?? this.paper,
      hand: hand ?? this.hand,
      margin: margin ?? this.margin,
      ink: ink ?? this.ink,
      showGiven: showGiven ?? this.showGiven,
      showRequired: showRequired ?? this.showRequired,
      showFormula: showFormula ?? this.showFormula,
      showSteps: showSteps ?? this.showSteps,
      showAnswer: showAnswer ?? this.showAnswer,
      showNote: showNote ?? this.showNote,
      explainEachStep: explainEachStep ?? this.explainEachStep,
      showUnits: showUnits ?? this.showUnits,
      highlightAnswer: highlightAnswer ?? this.highlightAnswer,
      arabicNumerals: arabicNumerals ?? this.arabicNumerals,
      showRings: showRings ?? this.showRings,
      autoExportPdf: autoExportPdf ?? this.autoExportPdf,
      headerTitle: headerTitle ?? this.headerTitle,
      fontSize: fontSize ?? this.fontSize,
      templatePath: clearTemplate ? null : (templatePath ?? this.templatePath),
      templateOpacity: templateOpacity ?? this.templateOpacity,
    );
  }

  /// خط اليد يُحاكى بميل خفيف وتباعد أوسع حتى يُضاف ملف خط يد مخصص لاحقًا.
  bool get rendersHandwriting =>
      hand == MathSheetHand.handwriting ||
      (hand == MathSheetHand.auto && paper == MathSheetPaper.notebook);

  String get fontFamily => 'Cairo';

  FontStyle get fontStyle =>
      rendersHandwriting ? FontStyle.italic : FontStyle.normal;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'language': language.name,
        'detail': detail.name,
        'paper': paper.name,
        'hand': hand.name,
        'margin': margin.name,
        'ink': ink.name,
        'showGiven': showGiven,
        'showRequired': showRequired,
        'showFormula': showFormula,
        'showSteps': showSteps,
        'showAnswer': showAnswer,
        'showNote': showNote,
        'explainEachStep': explainEachStep,
        'showUnits': showUnits,
        'highlightAnswer': highlightAnswer,
        'arabicNumerals': arabicNumerals,
        'showRings': showRings,
        'autoExportPdf': autoExportPdf,
        'headerTitle': headerTitle,
        'fontSize': fontSize,
        'templatePath': templatePath,
        'templateOpacity': templateOpacity,
      };

  factory MathSheetSettings.fromJson(Map<String, dynamic> json) {
    return MathSheetSettings(
      language: _byName(
        MathSheetLanguage.values,
        json['language'],
        MathSheetLanguage.followQuestion,
      ),
      detail: _byName(MathSheetDetail.values, json['detail'], MathSheetDetail.normal),
      paper: _byName(MathSheetPaper.values, json['paper'], MathSheetPaper.notebook),
      hand: _byName(MathSheetHand.values, json['hand'], MathSheetHand.auto),
      margin: _byName(MathSheetMargin.values, json['margin'], MathSheetMargin.red),
      ink: _byName(MathSheetInk.values, json['ink'], MathSheetInk.blue),
      showGiven: json['showGiven'] as bool? ?? true,
      showRequired: json['showRequired'] as bool? ?? true,
      showFormula: json['showFormula'] as bool? ?? true,
      showSteps: json['showSteps'] as bool? ?? true,
      showAnswer: json['showAnswer'] as bool? ?? true,
      showNote: json['showNote'] as bool? ?? true,
      explainEachStep: json['explainEachStep'] as bool? ?? true,
      showUnits: json['showUnits'] as bool? ?? true,
      highlightAnswer: json['highlightAnswer'] as bool? ?? true,
      arabicNumerals: json['arabicNumerals'] as bool? ?? false,
      showRings: json['showRings'] as bool? ?? true,
      autoExportPdf: json['autoExportPdf'] as bool? ?? false,
      headerTitle: json['headerTitle'] as String? ?? 'خطوات الحل',
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 15,
      templatePath: json['templatePath'] as String?,
      templateOpacity: (json['templateOpacity'] as num?)?.toDouble() ?? 1,
    );
  }
}

T _byName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

class MathSheetSettingsStore {
  static const String _key = 'math_sheet_settings_v1';

  static Future<MathSheetSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.trim().isEmpty) return const MathSheetSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return MathSheetSettings.fromJson(
          decoded.map((key, value) => MapEntry('$key', value)),
        );
      }
    } catch (error) {
      debugPrint('تعذر قراءة إعدادات ورقة الماث: $error');
    }
    return const MathSheetSettings();
  }

  static Future<void> save(MathSheetSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(settings.toJson()));
  }
}

// ---------------------------------------------------------------------------
// نموذج الحل
// ---------------------------------------------------------------------------

@immutable
class MathStep {
  final String expression;
  final String note;

  const MathStep({required this.expression, this.note = ''});
}

enum _Section { body, given, required, formula, steps, answer, note }

@immutable
class MathSolution {
  final String topic;
  final List<String> given;
  final String required;
  final String formula;
  final List<MathStep> steps;
  final String answer;
  final String note;

  const MathSolution({
    this.topic = '',
    this.given = const <String>[],
    this.required = '',
    this.formula = '',
    this.steps = const <MathStep>[],
    this.answer = '',
    this.note = '',
  });

  bool get isEmpty => steps.isEmpty && answer.trim().isEmpty;

  static MathSolution parse(String raw) {
    final jsonText = _extractJsonObject(raw);
    if (jsonText != null) {
      try {
        final decoded = jsonDecode(jsonText);
        if (decoded is Map) {
          return MathSolution._fromMap(
            decoded.map((key, value) => MapEntry('$key', value)),
          );
        }
      } catch (error) {
        debugPrint('تعذر تحليل JSON ورقة الماث: $error');
      }
    }
    return MathSolution._fromPlainText(raw);
  }

  factory MathSolution._fromMap(Map<String, dynamic> map) {
    final steps = <MathStep>[];
    final rawSteps = map['steps'];
    if (rawSteps is List) {
      for (final entry in rawSteps) {
        if (entry is Map) {
          final expression = '${entry['en'] ?? entry['expression'] ?? ''}'.trim();
          final note = '${entry['ar'] ?? entry['note'] ?? ''}'.trim();
          if (expression.isNotEmpty) {
            steps.add(MathStep(expression: expression, note: note));
          }
        } else if (entry != null) {
          final text = '$entry'.trim();
          if (text.isNotEmpty) steps.add(MathStep(expression: text));
        }
      }
    }

    final given = <String>[];
    final rawGiven = map['given'];
    if (rawGiven is List) {
      for (final item in rawGiven) {
        final text = '$item'.trim();
        if (text.isNotEmpty) given.add(text);
      }
    } else if (rawGiven != null) {
      final text = '$rawGiven'.trim();
      if (text.isNotEmpty) given.add(text);
    }

    return MathSolution(
      topic: '${map['topic'] ?? ''}'.trim(),
      given: given,
      required: '${map['required'] ?? ''}'.trim(),
      formula: '${map['formula'] ?? ''}'.trim(),
      steps: steps,
      answer: '${map['answer'] ?? ''}'.trim(),
      note: '${map['note'] ?? ''}'.trim(),
    );
  }

  factory MathSolution._fromPlainText(String raw) {
    final cleaned = raw.replaceAll('```', '').trim();
    final lines = cleaned
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    return MathSolution(
      steps: [
        for (final line in lines)
          MathStep(
            expression: line.replaceFirst(RegExp(r'^\d+[\.\)-]\s*'), ''),
          ),
      ],
    );
  }

  /// يحوّل رد الشات العادي (Markdown) إلى ورقة مرتبة.
  static MathSolution fromReply(String reply) {
    final lines = reply
        .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (match) => match[1] ?? '')
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (match) => match[1] ?? '')
        .replaceAll('```', '')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final given = <String>[];
    final steps = <String>[];
    final body = <String>[];
    var required = '';
    var formula = '';
    var answer = '';
    var note = '';

    void assign(_Section target, String value) {
      switch (target) {
        case _Section.given:
          given.add(value);
        case _Section.required:
          if (required.isEmpty) required = value;
        case _Section.formula:
          if (formula.isEmpty) formula = value;
        case _Section.steps:
          steps.add(value);
        case _Section.answer:
          if (answer.isEmpty) answer = value;
        case _Section.note:
          if (note.isEmpty) note = value;
        case _Section.body:
          body.add(value);
      }
    }

    var section = _Section.body;
    for (final line in lines) {
      final inline = _inlineFor(line);
      if (inline != null) {
        assign(inline.$1, inline.$2);
        continue;
      }
      final header = _sectionFor(line);
      if (header != null) {
        section = header;
        continue;
      }
      final cleaned = _cleanItem(line);
      if (answer.isEmpty && _answerPrefix.hasMatch(cleaned)) {
        answer = _answerPrefix.firstMatch(cleaned)?.group(1)?.trim() ?? cleaned;
        continue;
      }
      assign(section, section == _Section.body ? line : cleaned);
    }

    if (steps.isEmpty) {
      steps.addAll(body.where(_looksLikeMath).map(_cleanItem));
    }
    if (answer.isEmpty) {
      final answerLine = body.reversed.firstWhere(
        (line) => _answerPrefix.hasMatch(_cleanItem(line)),
        orElse: () => '',
      );
      if (answerLine.isNotEmpty) {
        answer =
            _answerPrefix.firstMatch(_cleanItem(answerLine))?.group(1)?.trim() ??
            _cleanItem(answerLine);
      } else if (steps.isNotEmpty && _looksLikeMath(steps.last)) {
        answer = steps.last;
      }
    }
    if (steps.isEmpty && body.isNotEmpty) {
      steps.addAll(body.map(_cleanItem));
    }

    return MathSolution(
      topic: _topicOf(body),
      given: given,
      required: required,
      formula: formula,
      steps: [for (final step in steps) MathStep(expression: step)],
      answer: answer,
      note: note,
    );
  }

  static final RegExp _sectionLabel = RegExp(
    r'^(?:المعطيات|المعطى|المطلوب|القانون|القاعدة|الخطوات|خطوات الحل|الحل|'
    r'الإجابة النهائية|الإجابة|النتيجة|الملاحظة|ملاحظة|'
    r'given|required|find|formula|rule|steps|solution|answer|result|note)$',
    caseSensitive: false,
  );

  static final RegExp _inlineLine = RegExp(r'^([^:：]{1,25})\s*[:：]\s*(.+)$');

  static final RegExp _answerPrefix = RegExp(
    r'^(?:إذن|ومنه|النتيجة|الإجابة|answer|so|therefore|thus)\s*[:：]?\s*(.+)$',
    caseSensitive: false,
  );

  static final RegExp _mathSignal = RegExp(
    r'(=|≈|≤|≥|\$|\\frac|\\sqrt|\^|[0-9]\s*[+\-*/×÷])',
  );

  static final RegExp _bulletPrefix = RegExp(r'^[-*•]\s+|^\(?\d+[\.\)\-]\s*');

  static bool _looksLikeMath(String line) => _mathSignal.hasMatch(line);

  static String _cleanItem(String line) =>
      line.replaceFirst(_bulletPrefix, '').replaceAll(RegExp(r'^#+\s*'), '').trim();

  static _Section? _sectionFor(String rawLine) {
    final label = rawLine
        .replaceAll('*', '')
        .replaceAll('#', '')
        .replaceAll(RegExp(r'[:：]\s*$'), '')
        .trim()
        .toLowerCase();
    if (label.isEmpty || !_sectionLabel.hasMatch(label)) return null;
    if (label.contains('معطي') || label == 'given') return _Section.given;
    if (label.contains('مطلوب') || label == 'required' || label == 'find') {
      return _Section.required;
    }
    if (label.contains('قانون') ||
        label.contains('قاعدة') ||
        label == 'formula' ||
        label == 'rule') {
      return _Section.formula;
    }
    if (label.contains('خطوات') ||
        label == 'الحل' ||
        label == 'steps' ||
        label == 'solution') {
      return _Section.steps;
    }
    if (label.contains('إجابة') ||
        label.contains('نتيجة') ||
        label == 'answer' ||
        label == 'result') {
      return _Section.answer;
    }
    return _Section.note;
  }

  static (_Section, String)? _inlineFor(String line) {
    final match = _inlineLine.firstMatch(line.replaceAll('*', '').trim());
    if (match == null) return null;
    final target = _sectionFor(match[1] ?? '');
    final value = (match[2] ?? '').trim();
    if (target == null || value.isEmpty) return null;
    return (target, value);
  }

  static String _topicOf(List<String> body) {
    for (final line in body) {
      final candidate = _cleanItem(line);
      if (candidate.isEmpty || _looksLikeMath(candidate)) continue;
      return candidate.length > 70 ? '' : candidate;
    }
    return '';
  }

  static String? _extractJsonObject(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) return null;
    return raw.substring(start, end + 1);
  }
}

// ---------------------------------------------------------------------------
// توليد الحل
// ---------------------------------------------------------------------------

class MathSheetGenerator {
  static Future<MathSolution> generate({
    required String question,
    required MathSheetSettings settings,
    required Map<String, dynamic> appSettings,
    ChatAttachment? image,
    String? subjectId,
    String modelId = 'curriculum-mode',
  }) async {
    if (question.trim().isEmpty && image == null) {
      throw const FormatException('اكتب المسألة أو أرفق صورة لها أولاً.');
    }

    final buffer = StringBuffer();
    final stream = AiService.streamResponse(
      modelId: modelId,
      geminiGeneralKey: '${appSettings['geminiGeneralKey'] ?? ''}',
      geminiCurriculumKey1: '${appSettings['geminiCurriculumKey1'] ?? ''}',
      geminiCurriculumKey2: '${appSettings['geminiCurriculumKey2'] ?? ''}',
      customInstruction: '${appSettings['customInstruction'] ?? ''}',
      history: const <dynamic>[],
      userText: _buildPrompt(question, settings),
      subjectId: (subjectId == null || subjectId.isEmpty) ? 'math' : subjectId,
      attachments:
          image == null ? const <ChatAttachment>[] : <ChatAttachment>[image],
    );

    await for (final chunk in stream) {
      buffer.write(chunk);
    }

    final raw = buffer.toString().trim();
    if (raw.isEmpty) {
      throw StateError('لم يصل رد من الموديل. تحقق من الاتصال أو مفتاح API.');
    }

    final solution = MathSolution.parse(raw);
    if (solution.isEmpty) {
      throw StateError('تعذر استخراج خطوات الحل من الرد.');
    }
    return solution;
  }

  static String _buildPrompt(String question, MathSheetSettings settings) {
    final languageRule = switch (settings.language) {
      MathSheetLanguage.arabic =>
        'اكتب كل النصوص بالعربية، واترك الأرقام والقوانين كما هي.',
      MathSheetLanguage.english => 'اكتب كل النصوص بالإنجليزية.',
      MathSheetLanguage.dualSide =>
        'اكتب "en" للإنجليزية (الخطوة نفسها)، و"ar" شرح عربي قصير جدًا بجانبها.',
      MathSheetLanguage.englishThenArabic =>
        'اكتب "en" بالإنجليزية، و"ar" ترجمة عربية كاملة للخطوة.',
      MathSheetLanguage.followQuestion =>
        'اتبع لغة السؤال: عربي → النص عربي، إنجليزي → "en" إنجليزي و"ar" عربي.',
    };

    final detailRule = switch (settings.detail) {
      MathSheetDetail.brief => 'الشرح مختصر جدًا: سطر واحد قصير لكل خطوة.',
      MathSheetDetail.normal => 'الشرح متوسط: سطر واحد واضح لكل خطوة.',
      MathSheetDetail.detailed =>
        'الشرح مفصّل: اشرح سبب كل خطوة في سطرين عند الحاجة.',
    };

    final unitsRule = settings.showUnits
        ? 'اكتب الوحدات في كل خطوة تحتاج وحدة.'
        : 'لا تكرر الوحدات في كل خطوة، اكتبها في الإجابة النهائية فقط.';

    final explanationRule = settings.explainEachStep
        ? 'كل خطوة لازم يكون معاها شرح.'
        : 'اكتفِ بالخطوات الرياضية بدون شرح، واستخدم "ar" للترجمة عند الحاجة فقط.';

    return '''
أنت مدرّس رياضيات خبير. حل المسألة التالية حلاً صحيحاً تماماً، وتحقّق من كل حساب بصمت قبل الكتابة.

المسألة:
$question

قواعد إلزامية:
- ممنوع تخطي أي خطوة، وممنوع التراجع أو التصحيح الذاتي في النص.
- $unitsRule
- $explanationRule
- $detailRule
- $languageRule
- اكتب المعادلات بصيغة LaTeX داخل \$...\$.

أعد الناتج بصيغة JSON فقط بدون أي شرح خارجها وبدون أسوار كود، بهذا الشكل:
{"topic":"عنوان قصير للموضوع","given":["معطى 1","معطى 2"],"required":"المطلوب","formula":"القانون أو القاعدة إن وجد","steps":[{"en":"الخطوة","ar":"الشرح"}],"answer":"الإجابة النهائية مع الوحدة","note":"تحقق سريع أو الغلط الشائع"}
''';
  }
}

// ---------------------------------------------------------------------------
// شكل الورقة (كراسة)
// ---------------------------------------------------------------------------

class _SheetLabels {
  final String given;
  final String required;
  final String formula;
  final String steps;
  final String answer;
  final String note;
  final bool isEnglish;

  const _SheetLabels({
    required this.given,
    required this.required,
    required this.formula,
    required this.steps,
    required this.answer,
    required this.note,
    required this.isEnglish,
  });

  factory _SheetLabels.of(MathSheetSettings settings) {
    if (settings.language == MathSheetLanguage.english) {
      return const _SheetLabels(
        given: 'Given',
        required: 'Required',
        formula: 'Formula',
        steps: 'Steps',
        answer: 'Final answer',
        note: 'Note',
        isEnglish: true,
      );
    }
    return const _SheetLabels(
      given: 'المعطيات',
      required: 'المطلوب',
      formula: 'القانون',
      steps: 'الخطوات',
      answer: 'الإجابة النهائية',
      note: 'ملاحظة',
      isEnglish: false,
    );
  }
}

class MathNotebookSheet extends StatelessWidget {
  final MathSolution solution;
  final MathSheetSettings settings;

  const MathNotebookSheet({
    super.key,
    required this.solution,
    required this.settings,
  });

  static const double _pageRatio = 1 / 1.4142;

  @override
  Widget build(BuildContext context) {
    final template = _templateFile(settings.templatePath);
    final ink = settings.paper.isDark ? Colors.white : settings.ink.color;
    final secondary =
        settings.paper.isDark ? const Color(0xFFB9C4D8) : const Color(0xFF5F6B7F);

    return AspectRatio(
      aspectRatio: _pageRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: settings.paper.paperColor),
            if (template != null)
              Opacity(
                opacity: settings.templateOpacity.clamp(0.2, 1).toDouble(),
                child: Image.file(
                  template,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            if (settings.paper.hasLines)
              CustomPaint(
                painter: _RuledPaperPainter(
                  lineColor: settings.paper.lineColor,
                  marginColor: _marginColor(),
                ),
              ),
            if (settings.showRings && settings.paper == MathSheetPaper.notebook)
              CustomPaint(painter: _RingsPainter(dark: settings.paper.isDark)),
            Padding(
              padding: const EdgeInsets.fromLTRB(30, 22, 22, 22),
              child: Directionality(
                textDirection: _SheetLabels.of(settings).isEnglish
                    ? TextDirection.ltr
                    : TextDirection.rtl,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.topStart,
                      child: SizedBox(
                        width: constraints.maxWidth,
                        child: _buildContent(ink: ink, secondary: secondary),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent({required Color ink, required Color secondary}) {
    final labels = _SheetLabels.of(settings);
    final textDirection =
        labels.isEnglish ? TextDirection.ltr : TextDirection.rtl;
    final base = TextStyle(
      fontFamily: settings.fontFamily,
      fontSize: settings.fontSize,
      fontStyle: settings.fontStyle,
      letterSpacing: settings.rendersHandwriting ? .3 : 0,
      height: settings.rendersHandwriting ? 1.95 : 1.85,
      color: ink,
    );

    final children = <Widget>[_header(labels, ink, secondary)];

    if (settings.showGiven && solution.given.isNotEmpty) {
      children.add(_sectionTitle(labels.given, ink, textDirection));
      for (var i = 0; i < solution.given.length; i++) {
        children.add(
          _direction(
            textDirection,
            MathText(
              text: '${_numeral(i + 1)}) ${solution.given[i]}',
              style: base,
            ),
          ),
        );
      }
    }

    if (settings.showRequired && solution.required.isNotEmpty) {
      children.add(_sectionTitle(labels.required, ink, textDirection));
      children.add(
        _direction(
          textDirection,
          MathText(text: solution.required, style: base),
        ),
      );
    }

    if (settings.showFormula && solution.formula.isNotEmpty) {
      children.add(_sectionTitle(labels.formula, ink, textDirection));
      children.add(
        _direction(
          textDirection,
          MathText(text: solution.formula, style: base),
        ),
      );
    }

    if (settings.showSteps && solution.steps.isNotEmpty) {
      children.add(_sectionTitle(labels.steps, ink, textDirection));
      for (var i = 0; i < solution.steps.length; i++) {
        children.add(
          _stepRow(
            index: i + 1,
            step: solution.steps[i],
            base: base,
            ink: ink,
            secondary: secondary,
            textDirection: textDirection,
          ),
        );
      }
    }

    if (settings.showAnswer && solution.answer.isNotEmpty) {
      children.add(const SizedBox(height: 10));
      children.add(_answerBox(labels, ink, secondary, textDirection));
    }

    if (settings.showNote && solution.note.isNotEmpty) {
      children.add(const SizedBox(height: 8));
      children.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lightbulb_outline, size: 15, color: secondary),
            const SizedBox(width: 6),
            Expanded(
              child: _direction(
                textDirection,
                MathText(
                  text: solution.note,
                  style: base.copyWith(
                    fontSize: settings.fontSize - 1.5,
                    color: secondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _direction(TextDirection direction, Widget child) {
    return Directionality(textDirection: direction, child: child);
  }

  Widget _header(_SheetLabels labels, Color ink, Color secondary) {
    final title = settings.headerTitle.trim().isEmpty
        ? labels.steps
        : settings.headerTitle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.menu_book_rounded, size: 18, color: ink),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: settings.fontFamily,
                  fontSize: settings.fontSize + 4,
                  fontWeight: FontWeight.w800,
                  fontStyle: settings.fontStyle,
                  color: ink,
                ),
              ),
            ),
            if (solution.topic.isNotEmpty)
              Flexible(
                child: Text(
                  solution.topic,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: settings.fontFamily,
                    fontSize: settings.fontSize - 2,
                    fontStyle: settings.fontStyle,
                    color: secondary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Divider(height: 1, thickness: 1.2, color: ink.withValues(alpha: .25)),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _sectionTitle(String title, Color ink, TextDirection direction) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: _direction(
        direction,
        Text(
          title,
          style: TextStyle(
            fontFamily: settings.fontFamily,
            fontSize: settings.fontSize - 0.5,
            fontWeight: FontWeight.w800,
            fontStyle: settings.fontStyle,
            color: ink.withValues(alpha: .85),
          ),
        ),
      ),
    );
  }

  Widget _stepRow({
    required int index,
    required MathStep step,
    required TextStyle base,
    required Color ink,
    required Color secondary,
    required TextDirection textDirection,
  }) {
    final badge = Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ink.withValues(alpha: .45), width: 1.2),
      ),
      child: Text(
        _numeral(index),
        style: TextStyle(
          fontFamily: settings.fontFamily,
          fontSize: settings.fontSize - 4,
          fontWeight: FontWeight.w800,
          fontStyle: settings.fontStyle,
          color: ink,
        ),
      ),
    );

    final expression = _direction(
      textDirection,
      MathText(text: step.expression, style: base),
    );

    final dualSide =
        settings.language == MathSheetLanguage.dualSide && step.note.isNotEmpty;

    if (dualSide) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 3), child: badge),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: expression),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              color: ink.withValues(alpha: .18),
            ),
            Expanded(
              flex: 2,
              child: _direction(
                TextDirection.rtl,
                MathText(
                  text: step.note,
                  style: base.copyWith(
                    fontSize: settings.fontSize - 2,
                    color: secondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final showNote = settings.explainEachStep && step.note.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 3), child: badge),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                expression,
                if (showNote)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: _direction(
                      TextDirection.rtl,
                      MathText(
                        text: step.note,
                        style: base.copyWith(
                          fontSize: settings.fontSize - 2,
                          color: secondary,
                        ),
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

  Widget _answerBox(
    _SheetLabels labels,
    Color ink,
    Color secondary,
    TextDirection textDirection,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: settings.highlightAnswer
            ? ink.withValues(alpha: .07)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: ink.withValues(alpha: settings.highlightAnswer ? .55 : .2),
          width: 1.2,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${labels.answer}: ',
            style: TextStyle(
              fontFamily: settings.fontFamily,
              fontSize: settings.fontSize - 1,
              fontWeight: FontWeight.w800,
              fontStyle: settings.fontStyle,
              color: secondary,
            ),
          ),
          Expanded(
            child: _direction(
              textDirection,
              MathText(
                text: solution.answer,
                style: TextStyle(
                  fontFamily: settings.fontFamily,
                  fontSize: settings.fontSize + 0.5,
                  fontWeight: FontWeight.w800,
                  fontStyle: settings.fontStyle,
                  color: ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _numeral(int value) {
    if (!settings.arabicNumerals) return '$value';
    const western = '0123456789';
    const eastern = '٠١٢٣٤٥٦٧٨٩';
    return value.toString().split('').map((char) {
      final index = western.indexOf(char);
      return index == -1 ? char : eastern[index];
    }).join();
  }

  Color? _marginColor() {
    switch (settings.margin) {
      case MathSheetMargin.red:
        return const Color(0xFFD46A7E);
      case MathSheetMargin.blue:
        return const Color(0xFF7BA7D7);
      case MathSheetMargin.none:
        return null;
    }
  }

  File? _templateFile(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    final file = File(path);
    return file.existsSync() ? file : null;
  }
}

class _RuledPaperPainter extends CustomPainter {
  final Color lineColor;
  final Color? marginColor;

  const _RuledPaperPainter({required this.lineColor, required this.marginColor});

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    const spacing = 27.0;
    for (var y = spacing; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }
    final margin = marginColor;
    if (margin != null) {
      final marginPaint = Paint()
        ..color = margin
        ..strokeWidth = 1.4;
      const x = 24.0;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), marginPaint);
    }
  }

  @override
  bool shouldRepaint(_RuledPaperPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor ||
      oldDelegate.marginColor != marginColor;
}

class _RingsPainter extends CustomPainter {
  final bool dark;

  const _RingsPainter({required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    final holePaint = Paint()
      ..color = dark ? const Color(0xFF0B0F18) : const Color(0xFFE3E9F3);
    final ringPaint = Paint()
      ..color = dark ? const Color(0xFF55637D) : const Color(0xFFB9C6DA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    const step = 34.0;
    for (var y = 26.0; y < size.height - 10; y += step) {
      final center = Offset(10, y);
      canvas.drawCircle(center, 4.5, holePaint);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 6.5),
        -1.2,
        2.4,
        false,
        ringPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter oldDelegate) => oldDelegate.dark != dark;
}

/// يرسم نص عربي/إنجليزي مع دعم مقاطع LaTeX بين `$...$`.
class MathText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final int? maxLines;

  const MathText({
    super.key,
    required this.text,
    required this.style,
    this.maxLines,
  });

  static final RegExp _arabicRange = RegExp(r'[\u0600-\u06FF]');
  static final RegExp _latinRun = RegExp(
    r'[A-Za-z0-9][A-Za-z0-9+\-*/=().,\[\]{}^_ ]*[A-Za-z0-9)]',
  );

  /// يحمي المقاطع اللاتينية/الرياضية داخل الجملة العربية من انقلاب ترتيبها.
  String _isolateLatinRuns(String raw) {
    if (!_arabicRange.hasMatch(raw)) return raw;
    return raw.replaceAllMapped(_latinRun, (match) => '\u2066${match[0]}\u2069');
  }

  @override
  Widget build(BuildContext context) {
    final segments = _split(_isolateLatinRuns(text));
    if (segments.length == 1 && !segments.first.isMath) {
      return Text(
        segments.first.value,
        style: style,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      );
    }
    return Wrap(
      spacing: 3,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final segment in segments)
          segment.isMath
              ? Directionality(
                  textDirection: TextDirection.ltr,
                  child: Math.tex(
                    segment.value,
                    textStyle: style,
                    mathStyle: MathStyle.text,
                    onErrorFallback: (_) => Text(
                      segment.value,
                      style: style.copyWith(fontFamily: 'monospace'),
                    ),
                  ),
                )
              : Text(segment.value, style: style),
      ],
    );
  }

  List<_MathSegment> _split(String raw) {
    final segments = <_MathSegment>[];
    final pattern = RegExp(r'\$\$([^$]+)\$\$|\$([^$]+)\$');
    var cursor = 0;
    for (final match in pattern.allMatches(raw)) {
      if (match.start > cursor) {
        segments.add(_MathSegment(raw.substring(cursor, match.start), false));
      }
      final formula = (match.group(1) ?? match.group(2) ?? '').trim();
      if (formula.isNotEmpty) segments.add(_MathSegment(formula, true));
      cursor = match.end;
    }
    if (cursor < raw.length) {
      segments.add(_MathSegment(raw.substring(cursor), false));
    }
    if (segments.isEmpty) segments.add(_MathSegment(raw, false));
    return segments;
  }
}

class _MathSegment {
  final String value;
  final bool isMath;

  const _MathSegment(this.value, this.isMath);
}

// ---------------------------------------------------------------------------
// تصدير PDF
// ---------------------------------------------------------------------------

class MathSheetPdf {
  static Future<Uint8List> buildBytes({
    required MathSolution solution,
    required MathSheetSettings settings,
  }) {
    return Printing.convertHtml(
      html: buildHtml(solution: solution, settings: settings),
      format: PdfPageFormat.a4,
    );
  }

  static Future<void> preview({
    required MathSolution solution,
    required MathSheetSettings settings,
  }) async {
    final bytes = await buildBytes(solution: solution, settings: settings);
    await Printing.layoutPdf(
      name: fileName(solution),
      onLayout: (_) async => bytes,
    );
  }

  static String fileName(MathSolution solution) {
    final topic =
        solution.topic.trim().isEmpty ? 'Solution' : solution.topic.trim();
    final safe = topic
        .replaceAll(RegExp(r'[^\w\u0600-\u06FF\s\-]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    return 'Math_$safe.pdf';
  }

  static String buildHtml({
    required MathSolution solution,
    required MathSheetSettings settings,
  }) {
    final labels = _SheetLabels.of(settings);
    final direction = labels.isEnglish ? 'ltr' : 'rtl';
    final ink = settings.paper.isDark ? '#FFFFFF' : _hex(settings.ink.color);
    final secondary = settings.paper.isDark ? '#B9C4D8' : '#5F6B7F';
    final paper = _hex(settings.paper.paperColor);
    final line = _hex(settings.paper.lineColor);
    final margin = switch (settings.margin) {
      MathSheetMargin.red => '#D46A7E',
      MathSheetMargin.blue => '#7BA7D7',
      MathSheetMargin.none => 'transparent',
    };
    final linesCss = settings.paper.hasLines
        ? 'background-image: repeating-linear-gradient(to bottom, transparent 0 26px, $line 26px 27px);'
        : '';
    final marginCss = settings.margin == MathSheetMargin.none
        ? ''
        : 'border-inline-end: 1.4px solid $margin;';
    final answerCss = settings.highlightAnswer
        ? 'background: rgba(30,79,163,0.07);'
        : '';
    final handCss =
        settings.rendersHandwriting ? 'font-style: italic; letter-spacing: .3px;' : '';

    final stepsHtml = StringBuffer();
    for (var i = 0; i < solution.steps.length; i++) {
      final step = solution.steps[i];
      final showNote = settings.explainEachStep;
      if (settings.language == MathSheetLanguage.dualSide &&
          step.note.isNotEmpty) {
        stepsHtml.write(
          '<div class="step"><span class="badge">${i + 1}</span>'
          '<span class="expr">${_esc(step.expression)}</span>'
          '<span class="side">${_esc(step.note)}</span></div>',
        );
      } else {
        stepsHtml.write(
          '<div class="step"><span class="badge">${i + 1}</span>'
          '<span class="expr">${_esc(step.expression)}'
          '${showNote && step.note.isNotEmpty ? '<em class="note">${_esc(step.note)}</em>' : ''}'
          '</span></div>',
        );
      }
    }

    final givenHtml = settings.showGiven && solution.given.isNotEmpty
        ? '<h3>${_esc(labels.given)}</h3><ol>${solution.given.map((item) => '<li>${_esc(item)}</li>').join()}</ol>'
        : '';
    final requiredHtml = settings.showRequired && solution.required.isNotEmpty
        ? '<h3>${_esc(labels.required)}</h3><p>${_esc(solution.required)}</p>'
        : '';
    final formulaHtml = settings.showFormula && solution.formula.isNotEmpty
        ? '<h3>${_esc(labels.formula)}</h3><p>${_esc(solution.formula)}</p>'
        : '';
    final stepsSection = settings.showSteps && solution.steps.isNotEmpty
        ? '<h3>${_esc(labels.steps)}</h3>$stepsHtml'
        : '';
    final answerHtml = settings.showAnswer && solution.answer.isNotEmpty
        ? '<div class="answer"><b>${_esc(labels.answer)}:</b> ${_esc(solution.answer)}</div>'
        : '';
    final noteHtml = settings.showNote && solution.note.isNotEmpty
        ? '<p class="hint">${_esc(labels.note)}: ${_esc(solution.note)}</p>'
        : '';
    final topicHtml = solution.topic.isEmpty
        ? ''
        : '<p class="topic">${_esc(solution.topic)}</p>';

    return '''
<!DOCTYPE html>
<html dir="$direction" lang="${labels.isEnglish ? 'en' : 'ar'}">
<head>
<meta charset="utf-8">
<style>
  @page { size: A4; margin: 10mm; }
  body { margin: 0; font-family: 'Cairo', 'Segoe UI', Tahoma, sans-serif; $handCss }
  .page {
    background: $paper;
    color: $ink;
    padding: 18px 22px;
    border: 1px solid #cfd8e6;
    border-radius: 10px;
    line-height: 1.9;
    $linesCss
    $marginCss
  }
  h1 { font-size: 19px; margin: 0 0 4px; }
  .topic { font-size: 12px; color: $secondary; margin: 0 0 10px; }
  h3 { font-size: 14px; margin: 12px 0 4px; color: $ink; }
  ol { margin: 0; padding-inline-start: 20px; }
  .step { display: flex; align-items: flex-start; gap: 8px; margin: 4px 0; }
  .badge {
    display: inline-block; min-width: 20px; height: 20px; line-height: 20px;
    text-align: center; border: 1px solid $ink; border-radius: 50%;
    font-size: 11px; font-weight: 700;
  }
  .expr { flex: 1; font-size: 14px; }
  .note { display: block; font-size: 11.5px; color: $secondary; font-style: normal; }
  .side {
    flex: 0 0 34%; font-size: 11.5px; color: $secondary;
    border-inline-start: 1px solid #cfd8e6; padding-inline-start: 8px;
  }
  .answer {
    margin-top: 12px; padding: 8px 10px; border: 1.2px solid $ink;
    border-radius: 8px; font-size: 15px; $answerCss
  }
  .hint { font-size: 11.5px; color: $secondary; margin-top: 10px; }
</style>
</head>
<body>
  <div class="page">
    <h1>${_esc(settings.headerTitle)}</h1>
    $topicHtml
    $givenHtml
    $requiredHtml
    $formulaHtml
    $stepsSection
    $answerHtml
    $noteHtml
  </div>
</body>
</html>
''';
  }

  static String _hex(Color color) {
    final value = color.toARGB32().toRadixString(16).padLeft(8, '0');
    return '#${value.substring(2)}';
  }

  static String _esc(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

// ---------------------------------------------------------------------------
// شاشة ورقة الماث
// ---------------------------------------------------------------------------

class MathSheetPage extends StatefulWidget {
  final Map<String, dynamic> appSettings;
  final String? subjectId;
  final String initialQuestion;

  const MathSheetPage({
    super.key,
    required this.appSettings,
    this.subjectId,
    this.initialQuestion = '',
  });

  @override
  State<MathSheetPage> createState() => _MathSheetPageState();
}

class _MathSheetPageState extends State<MathSheetPage> {
  final TextEditingController _questionCtrl = TextEditingController();
  MathSheetSettings _settings = const MathSheetSettings();
  ChatAttachment? _image;
  MathSolution? _solution;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _questionCtrl.text = widget.initialQuestion;
    unawaited(_loadSettings());
  }

  @override
  void dispose() {
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = await MathSheetSettingsStore.load();
    if (!mounted) return;
    setState(() => _settings = settings);
  }

  Future<void> _pickImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    final files = result?.files ?? const <PlatformFile>[];
    if (files.isEmpty) return;
    final file = files.first;
    final bytes = file.bytes;
    if (bytes == null) return;
    setState(() {
      _image = ChatAttachment(
        bytes: bytes,
        mimeType: 'image/${(file.extension ?? 'png').toLowerCase()}',
        fileName: file.name,
        sourcePath: file.path,
      );
    });
  }

  Future<void> _generate() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final solution = await MathSheetGenerator.generate(
        question: _questionCtrl.text,
        settings: _settings,
        appSettings: widget.appSettings,
        image: _image,
        subjectId: widget.subjectId,
      );
      if (!mounted) return;
      setState(() {
        _solution = solution;
        _busy = false;
      });
      if (_settings.autoExportPdf) {
        await _exportPdf();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  Future<void> _exportPdf() async {
    final solution = _solution;
    if (solution == null) return;
    try {
      await MathSheetPdf.preview(solution: solution, settings: _settings);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'تعذر إنشاء ملف PDF: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final solution = _solution;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ورقة الماث'),
        actions: [
          if (solution != null)
            IconButton(
              tooltip: 'تحميل PDF',
              onPressed: _exportPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _questionCtrl,
            minLines: 3,
            maxLines: 8,
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(
              labelText: 'اكتب مسألة الماث',
              hintText: 'مثال: حل المعادلة 2x + 5 = 17',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'إرفاق صورة المسألة',
                onPressed: _pickImage,
                icon: Icon(
                  _image == null ? Icons.image_outlined : Icons.check_circle,
                  color: _image == null ? null : theme.colorScheme.primary,
                ),
              ),
            ),
          ),
          if (_image != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  const Icon(Icons.attach_file, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _image!.fileName ?? 'صورة مرفقة',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _image = null),
                    child: const Text('إزالة'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _generate,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: Text(_busy ? 'بيحل…' : 'حل واعمل الورقة'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (solution != null) ...[
            const SizedBox(height: 18),
            MathNotebookSheet(solution: solution, settings: _settings),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _exportPdf,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('تحميل PDF'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _solution = null),
                    icon: const Icon(Icons.refresh),
                    label: const Text('مسألة جديدة'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// تحويل أي رد إلى ورقة (زرار الثلاث نقاط في الشات)
// ---------------------------------------------------------------------------

class MathSheetLauncher {
  static Future<void> openReplySheet(BuildContext context, String replyText) async {
    final solution = MathSolution.fromReply(replyText);
    final messenger = ScaffoldMessenger.of(context);
    if (solution.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('مفيش خطوات حل في الرد ده')),
      );
      return;
    }
    final navigator = Navigator.of(context);
    final settings = await MathSheetSettingsStore.load();
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => MathSheetPreviewPage(
          solution: solution,
          settings: settings,
        ),
      ),
    );
  }
}

class MathSheetPreviewPage extends StatefulWidget {
  final MathSolution solution;
  final MathSheetSettings settings;

  const MathSheetPreviewPage({
    super.key,
    required this.solution,
    required this.settings,
  });

  @override
  State<MathSheetPreviewPage> createState() => _MathSheetPreviewPageState();
}

class _MathSheetPreviewPageState extends State<MathSheetPreviewPage> {
  Future<void> _exportPdf() async {
    await MathSheetPdf.preview(
      solution: widget.solution,
      settings: widget.settings,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ورقة الماث'),
        actions: [
          IconButton(
            tooltip: 'تحميل PDF',
            onPressed: _exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          MathNotebookSheet(
            solution: widget.solution,
            settings: widget.settings,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('تحميل PDF'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// لوحة إعدادات ورقة الماث (تُضمَّن داخل شاشة الإعدادات)
// ---------------------------------------------------------------------------

class MathSheetSettingsPanel extends StatefulWidget {
  const MathSheetSettingsPanel({super.key});

  @override
  State<MathSheetSettingsPanel> createState() => _MathSheetSettingsPanelState();
}

class _MathSheetSettingsPanelState extends State<MathSheetSettingsPanel> {
  final TextEditingController _headerCtrl = TextEditingController();
  MathSheetSettings _settings = const MathSheetSettings();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _headerCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await MathSheetSettingsStore.load();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _headerCtrl.text = settings.headerTitle;
      _loading = false;
    });
  }

  void _update(MathSheetSettings next) {
    setState(() => _settings = next);
    unawaited(MathSheetSettingsStore.save(next));
  }

  Future<void> _pickTemplate() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const <String>['png', 'jpg', 'jpeg', 'pdf'],
    );
    final files = result?.files ?? const <PlatformFile>[];
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null) return;
    _update(_settings.copyWith(templatePath: path));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _dropdown<MathSheetLanguage>(
          label: 'لغة الورقة',
          value: _settings.language,
          values: MathSheetLanguage.values,
          labelOf: (value) => value.label,
          onChanged: (value) => _update(_settings.copyWith(language: value)),
        ),
        _dropdown<MathSheetDetail>(
          label: 'مستوى التفصيل',
          value: _settings.detail,
          values: MathSheetDetail.values,
          labelOf: (value) => value.label,
          onChanged: (value) => _update(_settings.copyWith(detail: value)),
        ),
        _dropdown<MathSheetPaper>(
          label: 'نمط الورقة',
          value: _settings.paper,
          values: MathSheetPaper.values,
          labelOf: (value) => value.label,
          onChanged: (value) => _update(_settings.copyWith(paper: value)),
        ),
        _dropdown<MathSheetHand>(
          label: 'نوع الخط',
          value: _settings.hand,
          values: MathSheetHand.values,
          labelOf: (value) => value.label,
          onChanged: (value) => _update(_settings.copyWith(hand: value)),
        ),
        _dropdown<MathSheetInk>(
          label: 'لون الحبر',
          value: _settings.ink,
          values: MathSheetInk.values,
          labelOf: (value) => value.label,
          onChanged: (value) => _update(_settings.copyWith(ink: value)),
        ),
        _dropdown<MathSheetMargin>(
          label: 'لون الهامش',
          value: _settings.margin,
          values: MathSheetMargin.values,
          labelOf: (value) => value.label,
          onChanged: (value) => _update(_settings.copyWith(margin: value)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: _headerCtrl,
            decoration: const InputDecoration(
              labelText: 'عنوان الهيدر',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (value) => _update(_settings.copyWith(headerTitle: value)),
          ),
        ),
        Row(
          children: [
            const Text('حجم الخط'),
            Expanded(
              child: Slider(
                value: _settings.fontSize.clamp(11, 22).toDouble(),
                min: 11,
                max: 22,
                divisions: 11,
                label: _settings.fontSize.toStringAsFixed(0),
                onChanged: (value) => _update(_settings.copyWith(fontSize: value)),
              ),
            ),
          ],
        ),
        _switchTile(
          'إظهار المعطيات',
          _settings.showGiven,
          (value) => _update(_settings.copyWith(showGiven: value)),
        ),
        _switchTile(
          'إظهار المطلوب',
          _settings.showRequired,
          (value) => _update(_settings.copyWith(showRequired: value)),
        ),
        _switchTile(
          'إظهار القانون',
          _settings.showFormula,
          (value) => _update(_settings.copyWith(showFormula: value)),
        ),
        _switchTile(
          'إظهار الخطوات',
          _settings.showSteps,
          (value) => _update(_settings.copyWith(showSteps: value)),
        ),
        _switchTile(
          'إظهار الإجابة النهائية',
          _settings.showAnswer,
          (value) => _update(_settings.copyWith(showAnswer: value)),
        ),
        _switchTile(
          'إظهار الملاحظة',
          _settings.showNote,
          (value) => _update(_settings.copyWith(showNote: value)),
        ),
        _switchTile(
          'شرح كل خطوة',
          _settings.explainEachStep,
          (value) => _update(_settings.copyWith(explainEachStep: value)),
        ),
        _switchTile(
          'الوحدات في كل خطوة',
          _settings.showUnits,
          (value) => _update(_settings.copyWith(showUnits: value)),
        ),
        _switchTile(
          'إبراز الإجابة النهائية',
          _settings.highlightAnswer,
          (value) => _update(_settings.copyWith(highlightAnswer: value)),
        ),
        _switchTile(
          'أرقام عربية (١٢٣)',
          _settings.arabicNumerals,
          (value) => _update(_settings.copyWith(arabicNumerals: value)),
        ),
        _switchTile(
          'حلقات الكراسة',
          _settings.showRings,
          (value) => _update(_settings.copyWith(showRings: value)),
        ),
        _switchTile(
          'تحميل PDF تلقائي بعد الحل',
          _settings.autoExportPdf,
          (value) => _update(_settings.copyWith(autoExportPdf: value)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(child: Text('قالب الورقة')),
            TextButton.icon(
              onPressed: _pickTemplate,
              icon: const Icon(Icons.upload_file, size: 18),
              label: const Text('رفع قالب'),
            ),
            if (_settings.templatePath != null)
              IconButton(
                tooltip: 'مسح القالب',
                onPressed: () => _update(_settings.copyWith(clearTemplate: true)),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        if (_settings.templatePath != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _settings.templatePath!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<T> values,
    required String Function(T value) labelOf,
    required ValueChanged<T> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<T>(
        key: ValueKey<T>(value),
        initialValue: value,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        items: [
          for (final item in values)
            DropdownMenuItem<T>(value: item, child: Text(labelOf(item))),
        ],
        onChanged: (selected) {
          if (selected != null) onChanged(selected);
        },
      ),
    );
  }

  Widget _switchTile(String title, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }
}
