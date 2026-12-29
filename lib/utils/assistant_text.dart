import 'package:flutter/material.dart';

import 'research_text.dart';

class AssistantText {
  static String removeGeminiBranding(String text) =>
      text.replaceAll(RegExp(r'\bGemini\b', caseSensitive: false), '');

  static String cleanResearchForCopy(
    String markdown, {
    List<Map>? sources,
  }) {
    final cleanText = cleanMarkdownForCopy(markdown);
    if (sources == null || sources.isEmpty) return cleanText;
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

  static String cleanMarkdownForCopy(String markdown) {
    final normalized = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final codeBlocks = RegExp(r'```[\s\S]*?```|~~~[\s\S]*?~~~');
    final output = StringBuffer();
    var cursor = 0;
    for (final match in codeBlocks.allMatches(normalized)) {
      output.write(_cleanMarkdownText(normalized.substring(cursor, match.start)));
      output.write(match.group(0));
      cursor = match.end;
    }
    output.write(_cleanMarkdownText(normalized.substring(cursor)));
    return output.toString().trim();
  }

  static String _cleanMarkdownText(String text) => text
      .replaceAllMapped(
        RegExp(r'^[ \t]{0,3}#{1,6}[ \t]+', multiLine: true),
        (_) => '',
      )
      .replaceAll(RegExp(r'^[ \t]{0,3}>[ \t]?', multiLine: true), '')
      .replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\((https?://[^)]+)\)'),
        (match) => '${match.group(1)} (${match.group(2)})',
      )
      .replaceAllMapped(
        RegExp(r'(\*\*|__)(.*?)\1'),
        (match) => match.group(2) ?? '',
      )
      .replaceAllMapped(
        RegExp(r'(?<!\*)\*(?!\*)(.*?)\*(?!\*)'),
        (match) => match.group(1) ?? '',
      )
      .replaceAllMapped(
        RegExp(r'(?<!`)`([^`\n]+)`(?!`)'),
        (match) => match.group(1) ?? '',
      );

  static String formatOfflineResponse(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized
        .split('\n')
        .where((line) => !RegExp(r'^\s*\.\s*$').hasMatch(line))
        .toList(growable: false);
    var first = 0;
    var last = lines.length;
    while (first < last && lines[first].trim().isEmpty) {
      first++;
    }
    while (last > first && lines[last - 1].trim().isEmpty) {
      last--;
    }
    return lines.sublist(first, last).join('\n');
  }

  static TextDirection offlineDirectionFor(String text) {
    final firstLetter = RegExp(
      r'\p{L}',
      unicode: true,
    ).firstMatch(text)?.group(0);
    if (firstLetter == null) return TextDirection.rtl;
    return RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]')
            .hasMatch(firstLetter)
        ? TextDirection.rtl
        : TextDirection.ltr;
  }

  /// Arabic numbered list items (`1. العنوان`) must stay RTL, otherwise the
  /// marker jumps to the far left of the line.
  static TextDirection directionFor(String text) {
    final trimmed = text
        .replaceFirst(
          RegExp(r'^\s*(?:\d{1,3}[.)\-]|[-*•+])\s+'),
          '',
        )
        .replaceFirst(RegExp(r'^[\s\p{P}\p{S}]+', unicode: true), '');
    if (RegExp(r'^[\u0600-\u06FF]').hasMatch(trimmed)) return TextDirection.rtl;
    if (RegExp(r'^[A-Za-z0-9]').hasMatch(trimmed)) return TextDirection.ltr;
    final arabicCount = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latinCount = RegExp(r'[A-Za-z]').allMatches(text).length;
    return arabicCount >= latinCount ? TextDirection.rtl : TextDirection.ltr;
  }
}
