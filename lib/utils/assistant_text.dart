import 'package:flutter/material.dart';

class AssistantText {
  static String removeGeminiBranding(String text) =>
      text.replaceAll(RegExp(r'\bGemini\b', caseSensitive: false), '');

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

  static TextDirection directionFor(String text) {
    final trimmed = text.replaceFirst(
      RegExp(r'^[\s\p{P}\p{S}]+', unicode: true),
      '',
    );
    if (RegExp(r'^[\u0600-\u06FF]').hasMatch(trimmed)) return TextDirection.rtl;
    if (RegExp(r'^[A-Za-z0-9]').hasMatch(trimmed)) return TextDirection.ltr;
    final arabicCount = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latinCount = RegExp(r'[A-Za-z]').allMatches(text).length;
    return arabicCount >= latinCount ? TextDirection.rtl : TextDirection.ltr;
  }
}
