import '../academic_high_pipeline.dart';
import '../../constants/research_limits.dart';
import '../../utils/math_symbols.dart';

class LatexValidation {
  final List<String> issues;

  const LatexValidation(this.issues);

  bool get passed => issues.isEmpty;
}

/// Engine 3 — `الرياضيات والخوارزميات`.
///
/// Runs a deterministic LaTeX syntax and symbol validator before a math
/// section is accepted. The validator never rewrites the text; it reports the
/// defect so the section can be regenerated with explicit feedback.
class MathematicsEngine {
  const MathematicsEngine();

  static const double temperature = 0.15;
  static const Duration timeout = ResearchLimits.chapterTimeout;

  static final RegExp _begin = RegExp(r'\\begin\{([^}]+)\}');
  static final RegExp _end = RegExp(r'\\end\{([^}]+)\}');
  static final RegExp _greekCommand = RegExp(
    r'\\(alpha|beta|gamma|delta|epsilon|varepsilon|zeta|eta|theta|vartheta|'
    r'iota|kappa|lambda|mu|nu|xi|pi|rho|sigma|tau|upsilon|phi|varphi|chi|'
    r'psi|omega|Gamma|Delta|Theta|Lambda|Xi|Pi|Sigma|Upsilon|Phi|Psi|Omega)\b',
  );

  String promptSuffix({required bool isEnglish}) => isEnglish
      ? 'MATHEMATICAL FORMALISM RULES: define the probability space, every '
            'random variable, the likelihood, the prior and the posterior '
            'derivation; state each theorem with its assumptions and a complete '
            'proof; write every algorithm as numbered steps with an explicit '
            'time and memory complexity in Big-O notation. Reuse only the '
            'symbols locked in the ModelContract.'
      : 'قواعد الصياغة الرياضية: عرّف فضاء الاحتمال وكل متغير عشوائي ودالة '
            'الإمكان والتوزيع القبلي واشتقاق التوزيع اللاحق؛ اعرض كل مبرهنة '
            'بافتراضاتها وبرهانًا كاملًا؛ واكتب كل خوارزمية بخطوات مرقمة مع '
            'تعقيد زمني وذاكري صريح بصيغة Big-O. لا تستخدم إلا الرموز المثبتة '
            'في عقد النموذج.';

  /// Checks balanced braces/environments and ModelContract symbol adherence.
  LatexValidation validate(
    String text, {
    ModelContract? contract,
    bool isEnglish = false,
  }) {
    final issues = <String>[];
    final prose = _proseOnly(text);

    var depth = 0;
    for (var index = 0; index < prose.length; index++) {
      final char = prose[index];
      if (char == '\\' && index + 1 < prose.length) {
        index++;
        continue;
      }
      if (char == '{') depth++;
      if (char == '}') depth--;
      if (depth < 0) {
        issues.add(
          isEnglish
              ? 'unbalanced closing brace "}"'
              : 'قوس إغلاق "}" دون فتح مقابل',
        );
        depth = 0;
        break;
      }
    }
    if (depth > 0) {
      issues.add(
        isEnglish
            ? '$depth unclosed "{" brace(s) in the math block'
            : '$depth قوس فتح "{" دون إغلاق في الكتلة الرياضية',
      );
    }

    final begins = <String, int>{};
    for (final match in _begin.allMatches(prose)) {
      final name = match.group(1)!;
      begins[name] = (begins[name] ?? 0) + 1;
    }
    for (final match in _end.allMatches(prose)) {
      final name = match.group(1)!;
      final count = begins[name] ?? 0;
      if (count == 0) {
        issues.add(
          isEnglish
              ? '\\end{$name} without a matching \\begin{$name}'
              : '\\end{$name} دون \\begin{$name} مقابل',
        );
      } else {
        begins[name] = count - 1;
      }
    }
    for (final entry in begins.entries) {
      if (entry.value > 0) {
        issues.add(
          isEnglish
              ? '\\begin{${entry.key}} is never closed'
              : '\\begin{${entry.key}} دون إغلاق',
        );
      }
    }

    if (contract != null && contract.symbols.isNotEmpty) {
      final approved = <String>{
        for (final symbol in contract.symbols.keys)
          _baseSymbol(symbol).toLowerCase(),
      };
      final unknown = <String>{};
      for (final match in _greekCommand.allMatches(prose)) {
        final command = match.group(1)!;
        final unicode = _greekUnicode(command);
        if (unicode == null) continue;
        if (approved.contains(unicode.toLowerCase())) continue;
        unknown.add('\\$command');
      }
      if (unknown.isNotEmpty) {
        issues.add(
          isEnglish
              ? 'Greek symbols outside the locked contract: '
                    '${unknown.join(', ')}'
              : 'رموز يونانية خارج العقد المثبت: ${unknown.join('، ')}',
        );
      }
    }
    return LatexValidation(issues.take(6).toList(growable: false));
  }

  static String _proseOnly(String text) {
    final buffer = StringBuffer();
    var inFence = false;
    for (final line in text.replaceAll('\r\n', '\n').split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (!inFence) buffer.writeln(line);
    }
    return buffer.toString();
  }

  static String _baseSymbol(String symbol) {
    final base = stripSymbolDecorations(symbol);
    // Deliberately different from ResearchIrCompiler: keep the raw symbol.
    return base.isEmpty ? symbol.trim() : base;
  }

  static String? _greekUnicode(String command) {
    const map = {
      'alpha': 'α',
      'beta': 'β',
      'gamma': 'γ',
      'delta': 'δ',
      'epsilon': 'ε',
      'varepsilon': 'ε',
      'zeta': 'ζ',
      'eta': 'η',
      'theta': 'θ',
      'vartheta': 'θ',
      'iota': 'ι',
      'kappa': 'κ',
      'lambda': 'λ',
      'mu': 'μ',
      'nu': 'ν',
      'xi': 'ξ',
      'pi': 'π',
      'rho': 'ρ',
      'sigma': 'σ',
      'tau': 'τ',
      'upsilon': 'υ',
      'phi': 'φ',
      'varphi': 'φ',
      'chi': 'χ',
      'psi': 'ψ',
      'omega': 'ω',
      'Gamma': 'Γ',
      'Delta': 'Δ',
      'Theta': 'Θ',
      'Lambda': 'Λ',
      'Xi': 'Ξ',
      'Pi': 'Π',
      'Sigma': 'Σ',
      'Upsilon': 'Υ',
      'Phi': 'Φ',
      'Psi': 'Ψ',
      'Omega': 'Ω',
    };
    return map[command];
  }
}
