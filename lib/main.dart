import 'import 'package:flutter/material.dart';
import 'package:google_generative_ai/google_generative_ai.dart';

void main() => runApp(const ArabicTutorApp());

class ArabicTutorApp extends StatelessWidget {
  const ArabicTutorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0E1117),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4285F4),
          brightness: Brightness.dark,
        ),
      ),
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

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final String apiKey = 'AQ.Ab8RN6Ld98fPenwT8nYKy-2tyki1BC9cY02GwT3zeKDeHOHkcQ';
  String selectedModel = 'gemini-3.5-flash-lite';
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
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

  final List<String> suggestions = [
    'اشرحلي الفرق بين كان الناقصة والتامة',
    'ما هي أشهر أسواق العصر الجاهلي؟',
    'اعملّي سؤال اختيار من متعدد في النحو',
  ];

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? presetText]) async {
    final text = (presetText ?? _controller.text).trim();
    if (text.isEmpty || _isLoading) return;

    setState(() {
      _messages.add({'role': 'user', 'text': text});
      _isLoading = true;
      _controller.clear();
    });
    _scrollToBottom();

    if (selectedModel == 'offline-model') {
      await Future.delayed(const Duration(milliseconds: 400));
      final lines = curriculumData.split('\n');
      final matches = lines.where((l) => l.contains(text)).join('\n');
      setState(() {
        _messages.add({
          'role': 'ai',
          'text': matches.isNotEmpty
              ? '📴 نتيجة البحث في المنهج (بدون نت):\n$matches'
              : '📴 لم أجد هذه الكلمة في الجزء المحفوظ حاليًا من المنهج.'
        });
        _isLoading = false;
      });
      _scrollToBottom();
      return;
    }

    if (selectedModel == 'second-api') {
      await Future.delayed(const Duration(milliseconds: 400));
      setState(() {
        _messages.add({
          'role': 'ai',
          'text': '🔌 خانة الـ API التاني جاهزة! ابعتلي مفتاح الشركة التانية في التحديث الجاي عشان نربطها هنا.'
        });
        _isLoading = false;
      });
      _scrollToBottom();
      return;
    }

    try {
      final model = GenerativeModel(
        model: selectedModel,
        apiKey: apiKey,
        systemInstruction: Content.system(
          'أنت مدرس لغة عربية ذكي للصف الأول الثانوي. أجب على أسئلة الطالب بدقة وبأسلوب مبسط ومنظم في نقاط، بالاعتماد فقط على نصوص المنهج التالية. إذا كان السؤال خارج المنهج، أخبره بلطف أن المعلومة غير موجودة في المنهج الحالي.\nالمنهج:\n$curriculumData',
        ),
      );
      final response = await model.generateContent([Content.text(text)]);
      setState(() {
        _messages.add({'role': 'ai', 'text': response.text ?? 'لم يصل رد.'});
      });
    } catch (e) {
      setState(() {
        _messages.add({'role': 'ai', 'text': 'حدث خطأ في الاتصال:\n$e'});
      });
    } finally {
      setState(() => _isLoading = false);
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF161B22),
        elevation: 0,
        centerTitle: true,
        title: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFF21262D),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.blueAccent.withOpacity(0.4)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: selectedModel,
              dropdownColor: const Color(0xFF161B22),
              icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.blueAccent),
              items: const [
                DropdownMenuItem(
                  value: 'gemini-3.5-flash-lite',
                  child: Text('✨ Gemini 3.5 Flash', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
                DropdownMenuItem(
                  value: 'second-api',
                  child: Text('🌐 API خارجي (قريبًا)', style: TextStyle(fontSize: 15)),
                ),
                DropdownMenuItem(
                  value: 'offline-model',
                  child: Text('📴 نموذج بدون نت', style: TextStyle(fontSize: 15)),
                ),
              ],
              onChanged: (val) => setState(() => selectedModel = val!),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? _buildWelcomeScreen()
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) => _buildAnimatedMessage(_messages[index]),
                  ),
          ),
          if (_isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.blueAccent),
                  ),
                  const SizedBox(width: 10),
                  Text('جاري التفكير في المنهج...', style: TextStyle(color: Colors.grey.shade400, fontSize: 13)),
                ],
              ),
            ),
          _buildInputArea(),
        ],
      ),
    );
  }

  Widget _buildWelcomeScreen() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [Color(0xFF4285F4), Color(0xFF9B72CB)]),
                boxShadow: [BoxShadow(color: Colors.blueAccent.withOpacity(0.3), blurRadius: 20)],
              ),
              child: const Icon(Icons.auto_awesome, size: 42, color: Colors.white),
            ),
            const SizedBox(height: 20),
            ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                colors: [Color(0xFF60A5FA), Color(0xFFC084FC)],
              ).createShader(bounds),
              child: const Text(
                'أهلاً بك يا بطل أولى ثانوي',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'مساعدك الذكي لمذاكرة اللغة العربية من منهجك',
              style: TextStyle(fontSize: 14, color: Colors.grey.shade400),
            ),
            const SizedBox(height: 28),
            ...suggestions.map((s) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    onTap: () => _sendMessage(s),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF161B22),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey.shade800),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lightbulb_outline, color: Colors.amberAccent, size: 20),
                          const SizedBox(width: 12),
                          Expanded(child: Text(s, style: const TextStyle(fontSize: 14))),
                        ],
                      ),
                    ),
                  ),
                )),
          ],
        ),
      ),
    );
  }

  Widget _buildAnimatedMessage(Map<String, String> msg) {
    final isUser = msg['role'] == 'user';
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
:flutter/material.dart';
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
