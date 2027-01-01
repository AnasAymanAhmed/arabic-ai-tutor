import 'dart:convert';

import '../academic_high_pipeline.dart';
import '../research_ir_compiler.dart';

/// Result of the Dart-side strict `ModelContract` JSON validator.
class ContractValidation {
  final List<String> issues;

  const ContractValidation(this.issues);

  bool get passed => issues.isEmpty;
}

/// Strict validator for the JSON returned by the Contract Architect.
///
/// The Dart validator is the source of truth: a contract that does not declare
/// one scope per section, one symbol dictionary and a citation allow-list is
/// rejected before any writer sees it.
class ModelContractValidator {
  const ModelContractValidator();

  ContractValidation validateJson(
    String raw, {
    required int chapterCount,
    required Set<int> allowedCitations,
  }) {
    final issues = <String>[];
    final text = raw.replaceAll(RegExp(r'```[a-zA-Z]*'), '').trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      return const ContractValidation(['contract JSON is missing']);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } on FormatException {
      return const ContractValidation(['contract JSON is not parseable']);
    }
    if (decoded is! Map) {
      return const ContractValidation(['contract root must be a JSON object']);
    }
    final form = decoded['form']?.toString().trim() ?? '';
    if (form.isEmpty) issues.add('model form is missing');
    if ((decoded['observation_equation']?.toString() ?? '').trim().isEmpty) {
      issues.add('observation equation is missing');
    }
    final symbols = decoded['symbols'];
    if (symbols is! List || symbols.isEmpty) {
      issues.add('symbol dictionary is empty');
    } else {
      for (final entry in symbols) {
        if (entry is! Map ||
            (entry['symbol']?.toString() ?? '').trim().isEmpty ||
            (entry['definition']?.toString() ?? '').trim().isEmpty) {
          issues.add('symbol entry without symbol/definition');
          break;
        }
      }
    }
    final chapters = decoded['chapters'];
    if (chapters is! List) {
      issues.add('chapter scopes are missing');
    } else {
      if (chapters.length != chapterCount) {
        issues.add(
          'expected $chapterCount chapter scopes, got ${chapters.length}',
        );
      }
      final seen = <int>{};
      for (final entry in chapters) {
        final scope = ChapterScope.tryParse(entry);
        if (scope == null) {
          issues.add('a chapter scope is malformed');
          continue;
        }
        if (!seen.add(scope.chapter)) {
          issues.add('duplicate scope for section ${scope.chapter}');
        }
        for (final citation in scope.citations) {
          if (!allowedCitations.contains(citation)) {
            issues.add('section ${scope.chapter} cites unknown [$citation]');
            break;
          }
        }
      }
      for (var chapter = 1; chapter <= chapterCount; chapter++) {
        if (!seen.contains(chapter)) {
          issues.add('section $chapter has no exclusive scope');
        }
      }
    }
    return ContractValidation(issues);
  }

  ContractValidation validateContract(
    ModelContract contract, {
    required int chapterCount,
    required Set<int> allowedCitations,
  }) {
    final issues = <String>[];
    if (!contract.isUsable) issues.add('contract is empty');
    if (contract.symbols.isEmpty) issues.add('symbol dictionary is empty');
    if (contract.observationEquation.trim().isEmpty) {
      issues.add('observation equation is missing');
    }
    for (var chapter = 1; chapter <= chapterCount; chapter++) {
      final scope = contract.scopeFor(chapter);
      if (scope == null || scope.scope.trim().isEmpty) {
        issues.add('section $chapter has no exclusive scope');
      }
    }
    for (final scope in contract.scopes) {
      for (final citation in scope.citations) {
        if (!allowedCitations.contains(citation)) {
          issues.add('section ${scope.chapter} cites unknown [$citation]');
          break;
        }
      }
    }
    return ContractValidation(issues);
  }
}

/// PRISMA 2020 synthesis rules injected into Engine 2.
class Prisma2020Rules {
  Prisma2020Rules._();

  static String promptBlock({required bool isEnglish}) => isEnglish
      ? 'PRISMA 2020 SYNTHESIS RULES (OBLIGATORY):\n'
            '1. Report the identification → screening → eligibility → included '
            'flow with real counts from the evidence drawer; never invent a '
            'count.\n'
            '2. State the inclusion and exclusion criteria explicitly and apply '
            'them consistently.\n'
            '3. Separate study characteristics from outcome synthesis; do not '
            'merge them into one paragraph.\n'
            '4. Assess risk of bias per source family and name the instrument '
            'used.\n'
            '5. Every synthesized claim carries its citation id; an '
            'uncited claim is a gap, not a finding.\n'
            '6. Report heterogeneity (methodological and statistical) and how '
            'it constrains generalization.'
      : 'قواعد التوليف PRISMA 2020 (إلزامية):\n'
            '1. اعرض مسار التحديد ← الفرز ← الأهلية ← الإدراج بأعداد حقيقية من '
            'درج الأدلة، ويُحظر اختراع أي عدد.\n'
            '2. اذكر معايير الإدراج والاستبعاد صراحةً وطبّقها باتساق.\n'
            '3. افصل خصائص الدراسات عن توليف النتائج، ولا تدمجهما في فقرة '
            'واحدة.\n'
            '4. قيّم خطر التحيز لكل عائلة مصادر وسمِّ الأداة المستخدمة.\n'
            '5. كل ادعاء مُولَّف يحمل رقم مرجعه؛ والادعاء بلا استشهاد فجوة لا '
            'نتيجة.\n'
            '6. أبلغ عن عدم التجانس المنهجي والإحصائي وأثره على قابلية '
            'التعميم.';

  static String notationRule({required bool isEnglish}) => isEnglish
      ? 'NOTATION TABLE RULE: render the "Canonical Notation and '
            'Dimensionality Contract" table ONCE, in Section 1 only. Later '
            'sections must reuse the locked symbols without reprinting the '
            'table.'
      : 'قاعدة جدول الرموز: اعرض جدول «عقد الرموز والأبعاد المعياري» مرة واحدة '
            'فقط في القسم الأول. تعيد الأقسام اللاحقة استخدام الرموز المثبّتة '
            'دون إعادة طباعة الجدول.';
}

/// Engine 2 — `التأسيس وعقد الرموز`.
class FoundationsEngine {
  const FoundationsEngine();

  static final RegExp _notationHeading = RegExp(
    r'^\s*#{2,4}\s*.*(?:canonical\s+notation|notation\s*(?:&|and)\s*'
    r'(?:dimensionality\s*)?contract|symbol\s*dictionary|'
    r'عقد\s*الرموز|الرموز\s*والأبعاد|جدول\s*الرموز).*$',
    caseSensitive: false,
    unicode: true,
  );

  /// Appends the PRISMA and notation rules to the writer prompt of Sections 1–2.
  String promptSuffix({required int chapterIndex, required bool isEnglish}) {
    if (chapterIndex > 1) return '';
    return [
      Prisma2020Rules.promptBlock(isEnglish: isEnglish),
      Prisma2020Rules.notationRule(isEnglish: isEnglish),
    ].join('\n\n');
  }

  /// Removes every duplicate notation table so the canonical contract appears
  /// exactly once, in Section 1.
  ({Map<int, String> chapters, int removed}) stripDuplicateNotationTables(
    Map<int, String> chapters,
  ) {
    final sorted = chapters.keys.toList()..sort();
    var keepSeen = false;
    var removed = 0;
    final cleaned = <int, String>{};
    for (final index in sorted) {
      final text = chapters[index] ?? '';
      final result = _stripInChapter(text, keepFirst: !keepSeen);
      if (result.kept) keepSeen = true;
      removed += result.removed;
      cleaned[index] = result.text;
    }
    return (chapters: cleaned, removed: removed);
  }

  ({String text, int removed, bool kept}) _stripInChapter(
    String text, {
    required bool keepFirst,
  }) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final output = <String>[];
    var removed = 0;
    var kept = false;
    var inFence = false;
    var index = 0;
    while (index < lines.length) {
      final line = lines[index];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        output.add(line);
        index++;
        continue;
      }
      if (!inFence && _notationHeading.hasMatch(line)) {
        final block = <String>[line];
        var cursor = index + 1;
        while (cursor < lines.length && lines[cursor].trim().isEmpty) {
          block.add(lines[cursor]);
          cursor++;
        }
        while (cursor < lines.length &&
            lines[cursor].trimLeft().startsWith('|')) {
          block.add(lines[cursor]);
          cursor++;
        }
        if (keepFirst && !kept) {
          output.addAll(block);
          kept = true;
        } else {
          removed++;
        }
        index = cursor;
        continue;
      }
      output.add(line);
      index++;
    }
    return (text: output.join('\n'), removed: removed, kept: kept);
  }

  /// Inserts the locked `ResearchIR` notation contract into Section 1 when the
  /// writer forgot it. The table is placed directly below the sentence that
  /// introduces the contract, so Chapter 1 always carries the canonical table
  /// before any other symbol table.
  ({Map<int, String> chapters, bool inserted}) ensureCanonicalNotationTable({
    required Map<int, String> chapters,
    required ResearchIr ir,
    required bool isEnglish,
  }) {
    if (chapters.isEmpty || ir.symbols.isEmpty) {
      return (chapters: chapters, inserted: false);
    }
    final sorted = chapters.keys.toList()..sort();
    final first = sorted.first;
    final text = chapters[first] ?? '';
    if (text.trim().isEmpty || _hasNotationTable(text)) {
      return (chapters: chapters, inserted: false);
    }
    final table = ir.notationTable(isEnglish: isEnglish);
    if (table.trim().isEmpty) return (chapters: chapters, inserted: false);
    final updated = Map<int, String>.from(chapters)
      ..[first] = _insertAfterIntroSentence(text, table);
    return (chapters: updated, inserted: true);
  }

  static bool _hasNotationTable(String text) {
    if (_notationHeading.hasMatch(text)) return true;
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (!lower.startsWith('|')) continue;
      final hasSymbol = lower.contains('symbol') || line.contains('الرمز');
      final hasShape =
          lower.contains('shape') ||
          lower.contains('math type') ||
          line.contains('البعد');
      if (hasSymbol && hasShape) return true;
    }
    return false;
  }

  static final RegExp _notationIntroSentence = RegExp(
    r'notat|symbol|dimension|dimensionality|contract|'
    r'الرموز|الأبعاد|عقد|الترميز',
    caseSensitive: false,
    unicode: true,
  );

  static String _insertAfterIntroSentence(String text, String table) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    var firstProseEnd = -1;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#') || trimmed.startsWith('|')) continue;
      if (_notationIntroSentence.hasMatch(trimmed)) {
        return [
          ...lines.sublist(0, i + 1),
          '',
          table,
          '',
          ...lines.sublist(i + 1),
        ].join('\n');
      }
      if (firstProseEnd < 0) firstProseEnd = i;
    }
    final anchor = firstProseEnd < 0 ? lines.length : firstProseEnd + 1;
    return [
      ...lines.sublist(0, anchor),
      '',
      table,
      '',
      ...lines.sublist(anchor),
    ].join('\n');
  }
}
