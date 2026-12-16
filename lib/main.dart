import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';

const backendUrl = 'http://192.168.1.104:8000';
const cloudUrl = 'http://74.152.66.222:8000';
const appTitle = 'Digi Hokusai';
const artistLabel = 'HOKUSAI';

const _boxColor = Color(0xD90A0F24);
const _textColor = Color(0xFFF5E6D8);
const _accentColor = Color(0xFFF2C46D);
const _headerColor = Color(0xFF080C1E);

void main() => runApp(const DigiArtistApp());

class DigiArtistApp extends StatelessWidget {
  const DigiArtistApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: _accentColor, useMaterial3: true),
      home: const HomePage(),
    );
  }
}

class ChatMessage {
  ChatMessage(this.role, this.content);

  final String role;
  final String content;

  Map<String, String> toJson() => {'role': role, 'content': content};
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _speech = SpeechToText();
  final _promptController = TextEditingController();
  final _messageController = TextEditingController();
  final _chatScroll = ScrollController();
  final List<ChatMessage> _messages = [];

  bool _speechReady = false;
  bool _listening = false;
  bool _sending = false;
  bool _painting = false;
  bool _colorizing = false;
  String? _resolution;
  String? _localeId;
  Uint8List? _image;

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  @override
  void dispose() {
    _speech.stop();
    _promptController.dispose();
    _messageController.dispose();
    _chatScroll.dispose();
    super.dispose();
  }

  void _update(VoidCallback change) {
    if (mounted) setState(change);
  }

  Future<void> _initSpeech() async {
    final ready = await _speech.initialize(
      onStatus: (_) => _update(() => _listening = _speech.isListening),
      onError: (_) => _update(() => _listening = false),
    );
    if (ready) {
      final english = (await _speech.locales()).where((l) => l.localeId.startsWith('en')).toList();
      _localeId = english.isEmpty
          ? null
          : english.firstWhere((l) => l.localeId.contains('US'), orElse: () => english.first).localeId;
    }
    _update(() => _speechReady = ready);
  }

  Future<void> _toggleListening() async {
    if (_speech.isListening) {
      await _speech.stop();
    } else {
      await _speech.listen(
        listenOptions: SpeechListenOptions(localeId: _localeId),
        onResult: (result) => _update(() => _messageController.text = result.recognizedWords),
      );
    }
    _update(() => _listening = _speech.isListening);
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final response = await http.post(
      Uri.parse('$backendUrl$path'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw Exception(data['detail'] ?? response.reasonPhrase);
    }
    return data;
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $error')));
  }

  void _scrollChatToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScroll.hasClients) {
        _chatScroll.animateTo(
          _chatScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;
    if (_speech.isListening) await _speech.stop();

    _messageController.clear();
    _update(() {
      _messages.add(ChatMessage('user', text));
      _sending = true;
    });
    _scrollChatToEnd();

    try {
      final data = await _post('/api/chat', {'messages': _messages.map((m) => m.toJson()).toList()});
      _update(() => _messages.add(ChatMessage('assistant', data['reply'] as String)));
    } catch (error) {
      _update(() {
        _messages.removeLast();
        _messageController.text = text;
      });
      _showError(error);
    } finally {
      _update(() => _sending = false);
      _scrollChatToEnd();
    }
  }

  void _usePrompt(String text) {
    _promptController.text = text;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied to the prompt box'), duration: Duration(seconds: 1)),
    );
  }

  Future<http.Response> _upload(String path, Uint8List image) async {
    final request = http.MultipartRequest('POST', Uri.parse('$cloudUrl$path'))
      ..files.add(http.MultipartFile.fromBytes('image', image, filename: 'image.png'));
    final response = await http.Response.fromStream(await request.send());
    if (response.statusCode != 200) {
      throw Exception('${response.statusCode} ${response.reasonPhrase}');
    }
    return response;
  }

  Future<void> _colorize() async {
    final image = _image;
    if (image == null || _colorizing) return;
    _update(() => _colorizing = true);

    try {
      final resolution = jsonDecode((await _upload('/get/resolution', image)).body) as Map<String, dynamic>;
      final grayscale = await _upload('/convert/grayscale', image);
      _update(() {
        _resolution = '${resolution['width']} × ${resolution['height']}';
        _image = grayscale.bodyBytes;
      });
    } catch (error) {
      _showError(error);
    } finally {
      _update(() => _colorizing = false);
    }
  }

  Future<void> _paint() async {
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty || _painting) return;
    FocusScope.of(context).unfocus();
    _update(() => _painting = true);

    try {
      final data = await _post('/api/generate', {'prompt': prompt});
      _update(() {
        _image = base64Decode(data['image'] as String);
        _resolution = null;
      });
    } catch (error) {
      _showError(error);
    } finally {
      _update(() => _painting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final imageHeight = MediaQuery.of(context).size.height * 0.28;

    return Scaffold(
      body: SingleChildScrollView(
        child: Container(
          height: MediaQuery.sizeOf(context).height,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0B1026), Color(0xFF1B2257), Color(0xFF3A2A6B)],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                _header(),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      children: [
                        _sectionTitle('Art Studio'),
                        _imageBox(imageHeight),
                        const SizedBox(height: 10),
                        _promptBox(),
                        const SizedBox(height: 8),
                        _colorizeButton(),
                        if (_resolution != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('Resolution: $_resolution', style: const TextStyle(color: _textColor)),
                          ),
                        const SizedBox(height: 8),
                        _sectionTitle('Chat Studio'),
                        Expanded(child: _chatBox()),
                        const SizedBox(height: 10),
                        _composer(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      color: _headerColor,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: const Row(
        children: [
          Expanded(
            child: Text(
              appTitle,
              style: TextStyle(color: _textColor, fontSize: 20, fontStyle: FontStyle.italic, fontWeight: FontWeight.w600),
            ),
          ),
          CircleAvatar(
            radius: 20,
            backgroundColor: _textColor,
            child: Icon(Icons.palette, color: _headerColor),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(text, style: const TextStyle(color: _textColor, fontSize: 17, fontFamily: 'Georgia')),
    );
  }

  Widget _imageBox(double height) {
    Widget content;
    if (_painting || _colorizing) {
      content = const CircularProgressIndicator(color: _accentColor);
    } else if (_image != null) {
      content = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.memory(_image!, fit: BoxFit.contain),
      );
    } else {
      content = const Text('Your painting will appear here', style: TextStyle(color: Color(0x99F5E6D8)));
    }

    return Container(
      height: height,
      width: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: _boxColor, borderRadius: BorderRadius.circular(16)),
      child: content,
    );
  }

  Widget _promptBox() {
    return Container(
      decoration: BoxDecoration(color: _boxColor, borderRadius: BorderRadius.circular(16)),
      child: TextField(
        controller: _promptController,
        minLines: 1,
        maxLines: 3,
        style: const TextStyle(color: _textColor),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _paint(),
        decoration: InputDecoration(
          hintText: 'Type your prompt here.',
          hintStyle: const TextStyle(color: Color(0x99F5E6D8)),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          suffixIcon: IconButton(
            tooltip: 'Paint',
            onPressed: _painting ? null : _paint,
            icon: const Icon(Icons.brush, color: _accentColor),
          ),
        ),
      ),
    );
  }

  Widget _colorizeButton() {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: _image == null || _colorizing ? null : _colorize,
        style: FilledButton.styleFrom(backgroundColor: _boxColor, foregroundColor: _textColor),
        child: Text(_colorizing ? 'Colorizing...' : 'colorize'),
      ),
    );
  }

  Widget _chatBox() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: _boxColor, borderRadius: BorderRadius.circular(16)),
      child: ListView.builder(
        controller: _chatScroll,
        padding: const EdgeInsets.all(14),
        itemCount: _messages.length + (_sending ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _messages.length) {
            return _chatLine(artistLabel, 'Thinking...');
          }
          final message = _messages[index];
          if (message.role == 'user') return _chatLine('YOU', message.content);
          return GestureDetector(
            onTap: () => _usePrompt(message.content),
            child: _chatLine(artistLabel, message.content),
          );
        },
      ),
    );
  }

  Widget _chatLine(String label, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text.rich(
        TextSpan(
          style: const TextStyle(color: _textColor, fontSize: 14, height: 1.35),
          children: [
            TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.bold, color: _accentColor)),
            TextSpan(text: text, style: const TextStyle(fontStyle: FontStyle.italic)),
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    return Row(
      children: [
        Material(
          color: _listening ? Colors.redAccent : _headerColor,
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: 'Voice input',
            onPressed: _speechReady ? _toggleListening : null,
            icon: Icon(_listening ? Icons.mic : Icons.mic_none, color: _textColor),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: _boxColor, borderRadius: BorderRadius.circular(24)),
            child: TextField(
              controller: _messageController,
              style: const TextStyle(color: _textColor),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendMessage(),
              decoration: InputDecoration(
                hintText: 'Type your message here.',
                hintStyle: const TextStyle(color: Color(0x99F5E6D8)),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                suffixIcon: IconButton(
                  tooltip: 'Send message',
                  onPressed: _sending ? null : _sendMessage,
                  icon: const Icon(Icons.send, color: _accentColor),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
