import 'package:flutter/material.dart';
import 'package:google_generative_ai/google_generative_ai.dart';

void main() => runApp(const ArabicTutorApp());

class ArabicTutorApp extends StatelessWidget {
  const ArabicTutorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: ChatScreen(),
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final String apiKey = 'AQ.Ab8RN6Ld98fPenwT8nYKy-2tyki1BC9cY02GwT3zeKDeHOHkcQ';
  String selectedModel = 'gemini-3.5-flash-lite';
  final TextEditingController _controller = TextEditingController();
  final List<Map<String, String>> _messages = [];
  bool _isLoading = false;

  final String curriculumData = '''
  [النحو - كان وأخواتها الناقصة والتامة]:
  كان، أصبح، أضحى، ظل، أمسى، بات، صار، ليس، ما زال، ما برح، ما فتئ، ما انفك، ما دام.
  ترفع المبتدأ ويسمى اسمها وتنصب الخبر ويسمى خبرها.
  وتكون تامة إذا اكتفت بمرفوعها (فاعل) ولم تحتج لخبر، مثل: اتق الله حيثما كنت (التاء فاعل).
  [الأدب - العصر الجاهلي]:
  يمتد العصر الجاهلي قبل ظهور الإسلام بنحو قرن ونصف (150 عامًا).
  من أشهر أسواق العرب الأدبية: عكاظ، ذو المجاز، مجنة.
  ''';

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _messages.add({'role': 'user', 'text': text});
      _isLoading = true;
      _controller.clear();
    });

    if (selectedModel == 'offline-model') {
      final lines = curriculumData.split('\n');
      final matches = lines.where((l) => l.contains(text)).join('\n');
      setState(() {
        _messages.add({
          'role': 'ai',
          'text': matches.isNotEmpty
              ? 'نتيجة البحث في المنهج (بدون نت):\n$matches'
              : 'لم أجد هذه الكلمة في الجزء المحفوظ حاليًا من المنهج.'
        });
        _isLoading = false;
      });
      return;
    }

    if (selectedModel == 'second-api') {
      setState(() {
        _messages.add({
          'role': 'ai',
          'text': 'خانة الـ API التاني جاهزة لربطها قريبًا.'
        });
        _isLoading = false;
      });
      return;
    }

    try {
      final model = GenerativeModel(
        model: selectedModel,
        apiKey: apiKey,
        systemInstruction: Content.system(
          'أنت مدرس لغة عربية للصف الأول الثانوي. أجب على أسئلة الطالب بدقة وبأسلوب مبسط بالاعتماد فقط على نصوص المنهج التالية. إذا كان السؤال خارج المنهج، أخبره بلطف أن المعلومة غير موجودة في المنهج الحالي.\nالمنهج:\n$curriculumData',
        ),
      );
      final response = await model.generateContent([Content.text(text)]);
      setState(() {
        _messages.add({'role': 'ai', 'text': response.text ?? 'لم يصل رد.'});
      });
    } catch (e) {
      setState(() {
        _messages.add({'role': 'ai', 'text': 'الخطأ: $e'});
      });
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: DropdownButton<String>(
          value: selectedModel,
          underline: const SizedBox(),
          items: const [
            DropdownMenuItem(value: 'gemini-3.5-flash-lite', child: Text('⚡ Gemini 3.5 Flash')),
            DropdownMenuItem(value: 'second-api', child: Text('🌐 API خارجي (قريبًا)')),
            DropdownMenuItem(value: 'offline-model', child: Text('📴 نموذج بدون نت')),
          ],
          onChanged: (val) => setState(() => selectedModel = val!),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final isUser = msg['role'] == 'user';
                return Align(
                  alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isUser ? Colors.blue.shade800 : Colors.grey.shade800,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(msg['text']!, style: const TextStyle(fontSize: 16)),
                  ),
                );
              },
            ),
          ),
          if (_isLoading) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: InputDecoration(
                      hintText: 'اسأل في منهج العربي...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(25)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sendMessage,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
nerative_ai/google_generative_ai.dart';

void main() => runApp(const ArabicTutorApp());

class ArabicTutorApp extends StatelessWidget {
  const ArabicTutorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: ChatScreen(),
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final String apiKey = 'AQ.Ab8RN6Ld98fPenwT8nYKy-2tyki1BC9cY02GwT3zeKDeHOHkcQ';
  String selectedModel = 'gemini-2.5-flash';
  final TextEditingController _controller = TextEditingController();
  final List<Map<String, String>> _messages = [];
  bool _isLoading = false;

  final String curriculumData = '''
  [النحو - كان وأخواتها الناقصة والتامة]:
  كان، أصبح، أضحى، ظل، أمسى، بات، صار، ليس، ما زال، ما برح، ما فتئ، ما انفك، ما دام.
  ترفع المبتدأ ويسمى اسمها وتنصب الخبر ويسمى خبرها.
  وتكون تامة إذا اكتفت بمرفوعها (فاعل) ولم تحتج لخبر، مثل: اتق الله حيثما كنت (التاء فاعل).
  [الأدب - العصر الجاهلي]:
  يمتد العصر الجاهلي قبل ظهور الإسلام بنحو قرن ونصف (150 عامًا).
  من أشهر أسواق العرب الأدبية: عكاظ، ذو المجاز، مجنة.
  ''';

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _messages.add({'role': 'user', 'text': text});
      _isLoading = true;
      _controller.clear();
    });

    if (selectedModel == 'offline-search') {
      final lines = curriculumData.split('\n');
      final matches = lines.where((l) => l.contains(text)).join('\n');
      setState(() {
        _messages.add({
          'role': 'ai',
          'text': matches.isNotEmpty
              ? 'نتيجة البحث في المنهج (بدون نت):\n$matches'
              : 'لم أجد هذه الكلمة في الجزء المحفوظ حاليًا من المنهج.'
        });
        _isLoading = false;
      });
      return;
    }

    try {
      final model = GenerativeModel(
        model: selectedModel,
        apiKey: apiKey,
        systemInstruction: Content.system(
          'أنت مدرس لغة عربية للصف الأول الثانوي. أجب على أسئلة الطالب بدقة وبأسلوب مبسط بالاعتماد فقط على نصوص المنهج التالية. إذا كان السؤال خارج المنهج، أخبره بلطف أن المعلومة غير موجودة في المنهج الحالي.\nالمنهج:\n$curriculumData',
        ),
      );
      final response = await model.generateContent([Content.text(text)]);
      setState(() {
        _messages.add({'role': 'ai', 'text': response.text ?? 'لم يصل رد.'});
      });
    } catch (e) {
      setState(() {
        _messages.add({'role': 'ai', 'text': 'تأكد من الإنترنت ومفتاح الـ API.\nالخطأ: $e'});
      });
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: DropdownButton<String>(
          value: selectedModel,
          underline: const SizedBox(),
          items: const [
            DropdownMenuItem(value: 'gemini-2.5-flash', child: Text('⚡ Gemini Flash (سريع)')),
            DropdownMenuItem(value: 'gemini-2.5-pro', child: Text('🧠 Gemini Pro (تفكير عميق)')),
            DropdownMenuItem(value: 'offline-search', child: Text('📴 بحث المنهج (بدون نت)')),
          ],
          onChanged: (val) => setState(() => selectedModel = val!),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final isUser = msg['role'] == 'user';
                return Align(
                  alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isUser ? Colors.blue.shade800 : Colors.grey.shade800,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(msg['text']!, style: const TextStyle(fontSize: 16)),
                  ),
                );
              },
            ),
          ),
          if (_isLoading) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: InputDecoration(
                      hintText: 'اسأل في منهج العربي...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(25)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sendMessage,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
