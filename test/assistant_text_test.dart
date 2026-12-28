import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/utils/assistant_text.dart';

void main() {
  test('removes Gemini branding without changing other text', () {
    expect(
      AssistantText.removeGeminiBranding('Gemini answered: the answer is 42.'),
      ' answered: the answer is 42.',
    );
    expect(AssistantText.removeGeminiBranding('gemini and GEMINI'), ' and ');
  });

  test('preserves offline Markdown paragraphs and indentation', () {
    const response =
        '\r\nFirst paragraph.\r\n\r\n- item\r\n  - nested\r\n\r\n```text\r\n  code\r\n```\r\n';

    expect(
      AssistantText.formatOfflineResponse(response),
      'First paragraph.\n\n- item\n  - nested\n\n```text\n  code\n```',
    );
  });

  test('detects Arabic and English directions after leading punctuation', () {
    expect(AssistantText.directionFor('📖 ما معنى الكلمة؟'), TextDirection.rtl);
    expect(AssistantText.directionFor('**Past Simple** is a tense.'), TextDirection.ltr);
    expect(AssistantText.directionFor('2026: English answer'), TextDirection.ltr);
  });

  test('cleans research Markdown for plain-text copying', () {
    expect(
      AssistantText.cleanResearchForCopy(
        '## عنوان\n\n**خلاصة** مع [مصدر](https://example.com).',
      ),
      'عنوان\n\nخلاصة مع مصدر (https://example.com).',
    );
  });

  test('cleans online Markdown without changing fenced code or URLs', () {
    expect(
      AssistantText.cleanMarkdownForCopy(
        '### عنوان\n\n**نص** ورابط [المصدر](https://example.com/a).\n\n'
        '```python\nprint("**keep**")\n### code\n```',
      ),
      'عنوان\n\nنص ورابط المصدر (https://example.com/a).\n\n'
      '```python\nprint("**keep**")\n### code\n```',
    );
  });
}
