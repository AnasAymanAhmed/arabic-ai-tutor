import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const ArabicTutorApp());

class ArabicTutorApp extends StatelessWidget {
  const ArabicTutorApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const Directionality(textDirection: TextDirection.rtl, child: ChatScreen()),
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
  final ScrollController _scrollController = ScrollController();

  List<Map<String, dynamic>> _sessions = [];
  int _currentIndex = 0;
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

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('chat_sessions');
    if (raw != null) {
      setState(() {
        _sessions = List<Map<String, dynamic>>.from(jsonDecode(raw));
      });
    }
    if (_sessions.isEmpty) _createNewChat(save: false);
  }

  Future<void> _saveSessions() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('chat_sessions', jsonEncode(_sessions));
  }

  void _createNewChat({bool save = true}) {
    setState(() {
      _sessions.insert(0, {'title': 'محادثة جديدة', 'messages': []});
      _currentIndex = 0;
    });
    if (save) _saveSessions();
  }

  void _deleteChat(int index) {
    setState(() {
      _sessions.removeAt(index);
      if (_sessions.isEmpty) {
        _createNewChat(save: false);
      } else if (_currentIndex >= _sessions.length) {
        _currentIndex = _sessions.length - 1;
      }
    });
    _saveSessions();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _isLoading) return;

    final currentChat = _sessions[_currentIndex];
    final msgs = currentChat['messages'] as List;

    setState(() {
      if (msgs.isEmpty) {
        currentChat['title'] = text.length > 26 ? '${text.substring(0, 26)}...' : text;
      }
      msgs.add({'role': 'user', 'text': text});
      _isLoading = true;
      _controller.clear();
    });
    _saveSessions();
    _scrollToBottom();

    if (selectedModel == 'offline-model') {
      final matches = curriculumData.split('\n').where((l) => l.contains(text)).join('\n');
      setState(() {
        msgs.add({'role': 'ai', 'text': matches.isNotEmpty ? '📴 بدون نت:\n$matches' : '📴 غير موجود في المنهج الحالي.'});
        _isLoading = false;
      });
      _saveSessions();
      _scrollToBottom();
      return;
    }

    if (selectedModel == 'second-api') {
      setState(() {
        msgs.add({'role': 'ai', 'text': '🌐 خانة الـ API التاني جاهزة لربطها قريبًا.'});
        _isLoading = false;
      });
      _saveSessions();
      _scrollToBottom();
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
      setState(() => msgs.add({'role': 'ai', 'text': response.text ?? 'لم يصل رد.'}));
    } catch (e) {
      setState(() => msgs.add({'role': 'ai', 'text': 'الخطأ: $e'}));
    } finally {
      setState(() => _isLoading = false);
      _saveSessions();
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sessions.isEmpty) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final messages = _sessions[_currentIndex]['messages'] as List;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: selectedModel,
            items: const [
              DropdownMenuItem(value: 'gemini-3.5-flash-lite', child: Text('⚡ Gemini 3.5 Flash')),
              DropdownMenuItem(value: 'second-api', child: Text('🌐 API خارجي (قريبًا)')),
              DropdownMenuItem(value: 'offline-model', child: Text('📴 نموذج بدون نت')),
            ],
            onChanged: (val) => setState(() => selectedModel = val!),
          ),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.edit_square), onPressed: () => _createNewChat()),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
                  onPressed: () {
                    _createNewChat();
                    Navigator.pop(context);
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('محادثة جديدة'),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: _sessions.length,
                  itemBuilder: (context, idx) {
                    return ListTile(
                      selected: idx == _currentIndex,
                      leading: const Icon(Icons.chat_bubble_outline, size: 20),
                      title: Text(_sessions[idx]['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                        onPressed: () => _deleteChat(idx),
                      ),
                      onTap: () {
                        setState(() => _currentIndex = idx);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(12),
              itemCount: messages.length,
              itemBuilder: (context, index) {
                final msg = messages[index];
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(msg['text'], style: const TextStyle(fontSize: 16)),
                        if (!isUser)
                          IconButton(
                            icon: const Icon(Icons.copy, size: 16),
                            onPressed: () => Clipboard.setData(ClipboardData(text: msg['text'])),
                          ),
                      ],
                    ),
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
                IconButton.filled(onPressed: _sendMessage, icon: const Icon(Icons.send)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
