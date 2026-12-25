import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

void main() => runApp(const SkyAgentApp());

const _native = MethodChannel('com.example.sky_agent/control');

class SkyAgentApp extends StatelessWidget {
  const SkyAgentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Sky Agent',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6750D8)),
        scaffoldBackgroundColor: const Color(0xFFF7F6FC),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      home: const AssistantPage(),
    );
  }
}

class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});
  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final _message = TextEditingController();
  final _base = TextEditingController(text: 'https://api.openai.com/v1');
  final _key = TextEditingController();
  final _model = TextEditingController(text: 'gpt-4o-mini');
  final _speech = stt.SpeechToText();
  final List<Map<String, String>> _messages = [];
  bool _busy = false, _listening = false, _ready = false;
  String _status = 'ابدأ بربط مزود الذكاء الاصطناعي ثم فعّل صلاحية التحكم.';

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _checkAccessibility();
  }

  Future<void> _loadSettings() async {
    final p = await SharedPreferences.getInstance();
    _base.text = p.getString('base') ?? _base.text;
    _key.text = p.getString('key') ?? '';
    _model.text = p.getString('model') ?? _model.text;
    if (mounted) setState(() {});
  }

  Future<void> _saveSettings() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('base', _base.text.trim());
    await p.setString('key', _key.text.trim());
    await p.setString('model', _model.text.trim());
    if (mounted) {
      setState(() => _status = 'تم حفظ إعدادات المزود على الهاتف.');
      Navigator.pop(context);
    }
  }

  Future<void> _checkAccessibility() async {
    try {
      final enabled = await _native.invokeMethod<bool>('isAccessibilityEnabled') ?? false;
      if (mounted) setState(() => _ready = enabled);
    } catch (_) {}
  }

  Future<void> _openAccessibility() async {
    await _native.invokeMethod('openAccessibilitySettings');
    await Future.delayed(const Duration(seconds: 1));
    _checkAccessibility();
  }

  Future<void> _voice() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    final available = await _speech.initialize(
      onStatus: (s) { if (mounted && (s == 'done' || s == 'notListening')) setState(() => _listening = false); },
      onError: (_) { if (mounted) setState(() => _listening = false); },
    );
    if (!available) {
      _show('تعذر تشغيل التعرف على الصوت. تحقق من صلاحية الميكروفون وخدمات Google.');
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      localeId: 'ar',
      listenFor: const Duration(seconds: 30),
      onResult: (r) {
        _message.text = r.recognizedWords;
        _message.selection = TextSelection.collapsed(offset: _message.text.length);
        if (r.finalResult && mounted) setState(() => _listening = false);
      },
    );
  }

  void _show(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _settings() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('إعدادات الذكاء الاصطناعي', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            TextField(controller: _base, decoration: const InputDecoration(labelText: 'Base URL', hintText: 'https://api.openai.com/v1')),
            const SizedBox(height: 12),
            TextField(controller: _key, obscureText: true, decoration: const InputDecoration(labelText: 'API Key')),
            const SizedBox(height: 12),
            TextField(controller: _model, decoration: const InputDecoration(labelText: 'اسم النموذج')),
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: _saveSettings, icon: const Icon(Icons.save), label: const Text('حفظ الإعدادات')),
            const SizedBox(height: 8),
            const Text('يدعم أي مزود يوفر واجهة متوافقة مع OpenAI Chat Completions.', style: TextStyle(color: Colors.grey)),
          ]),
        ),
      ),
    );
  }

  Future<String> _askProvider(String userText, String screen) async {
    final base = _base.text.trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty || _key.text.trim().isEmpty || _model.text.trim().isEmpty) {
      throw Exception('أدخل Base URL و API Key واسم النموذج من الإعدادات.');
    }
    final uri = Uri.parse('$base/chat/completions');
    final system = '''
أنت وكيل تحكم في هاتف Android. أعد JSON صالحاً فقط دون Markdown بهذا الشكل:
{"reply":"رسالة قصيرة بالعربية","actions":[{"type":"click_text","text":"النص الظاهر"}]}
الأفعال المدعومة:
- {"type":"click_text","text":"..."} للضغط على عنصر يحمل النص.
- {"type":"type_text","text":"..."} لكتابة النص في الحقل المحدد حالياً.
- {"type":"scroll","direction":"down"} أو up.
- {"type":"back"} أو {"type":"home"} أو {"type":"recents"}.
- {"type":"launch_app","package":"com.example.app"} لفتح تطبيق بمعرّف الحزمة.
- {"type":"tap","x":500,"y":900} للضغط على إحداثيات الشاشة.
يمكن إرجاع عدة أفعال مرتبة. لا تخترع أسماء حزم أو عناصر غير ظاهرة؛ اطلب توضيحاً عند الحاجة.
لا تنفذ شراء أو دفع أو إرسال رسالة/نشر أو حذف بيانات أو إجراء أمني حساس دون سؤال المستخدم أولاً.
إذا كان الطلب سؤالاً فقط فأعد actions فارغة.
محتوى الشاشة الحالي:
$screen
''';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    try {
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${_key.text.trim()}');
      req.write(jsonEncode({
        'model': _model.text.trim(),
        'temperature': 0.2,
        'messages': [
          {'role': 'system', 'content': system},
          {'role': 'user', 'content': userText},
        ],
      }));
      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('خطأ المزود (${res.statusCode}): ${body.length > 400 ? body.substring(0, 400) : body}');
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      return data['choices'][0]['message']['content'] as String;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _send() async {
    final prompt = _message.text.trim();
    if (prompt.isEmpty || _busy) return;
    if (!_ready) {
      _show('فعّل خدمة Sky Agent من إعدادات إمكانية الوصول أولاً.');
      await _openAccessibility();
      return;
    }
    setState(() {
      _busy = true;
      _messages.add({'role': 'user', 'text': prompt});
      _message.clear();
      _status = 'يتم تحليل الأمر...';
    });
    try {
      final screen = await _native.invokeMethod<String>('getScreenText') ?? '(لا توجد بيانات شاشة)';
      final raw = await _askProvider(prompt, screen);
      final cleaned = raw.replaceAll(RegExp(r'^```(?:json)?\s*|\s*```$', multiLine: true), '').trim();
      final decoded = jsonDecode(cleaned) as Map<String, dynamic>;
      final reply = (decoded['reply'] ?? 'تم تحليل طلبك.').toString();
      final actions = (decoded['actions'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      if (actions.isNotEmpty && mounted) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('تأكيد تنفيذ الأوامر'),
            content: Text('$reply\n\nسيتم تنفيذ ${actions.length} إجراء على الهاتف. هل تريد المتابعة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تنفيذ')),
            ],
          ),
        );
        if (accepted == true) {
          for (final action in actions) {
            await _native.invokeMethod('executeAction', action);
            await Future.delayed(const Duration(milliseconds: 450));
          }
          _show('انتهى تنفيذ الأوامر.');
        }
      }
      if (mounted) {
        setState(() {
          _messages.add({'role': 'assistant', 'text': reply});
          _status = actions.isEmpty ? 'لا توجد إجراءات للتنفيذ.' : 'تمت معالجة ${actions.length} إجراءات.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.add({'role': 'assistant', 'text': 'تعذر إكمال الطلب: ${e.toString().replaceFirst('Exception: ', '')}'});
          _status = 'تحقق من الإنترنت وإعدادات المزود وصيغة الاستجابة.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _message.dispose(); _base.dispose(); _key.dispose(); _model.dispose();
    _speech.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Row(children: [
            CircleAvatar(backgroundColor: Color(0xFF6750D8), child: Icon(Icons.auto_awesome, color: Colors.white)),
            SizedBox(width: 10), Text('Sky Agent', style: TextStyle(fontWeight: FontWeight.bold)),
          ]),
          actions: [
            IconButton(onPressed: _settings, icon: const Icon(Icons.tune), tooltip: 'إعدادات المزود'),
            IconButton(onPressed: _checkAccessibility, icon: const Icon(Icons.refresh), tooltip: 'تحديث الحالة'),
          ],
        ),
        body: Column(children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Icon(_ready ? Icons.verified_user : Icons.lock_outline, color: _ready ? Colors.green : Colors.orange),
              const SizedBox(width: 10),
              Expanded(child: Text(_ready ? 'خدمة التحكم مفعّلة' : 'خدمة التحكم غير مفعّلة', style: const TextStyle(fontWeight: FontWeight.w600))),
              if (!_ready) TextButton(onPressed: _openAccessibility, child: const Text('تفعيل')),
            ]),
          ),
          Expanded(
            child: _messages.isEmpty
                ? Center(child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.smart_toy_outlined, size: 64, color: Color(0xFF6750D8)),
                      const SizedBox(height: 16),
                      const Text('ماذا تريد أن أفعل؟', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text('مثال: افتح واتساب، أو ارجع إلى الشاشة الرئيسية، أو ابحث عن إعداد معين.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade700)),
                    ]),
                  ))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _messages.length,
                    itemBuilder: (context, i) {
                      final m = _messages[i];
                      final user = m['role'] == 'user';
                      return Align(
                        alignment: user ? Alignment.centerLeft : Alignment.centerRight,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 320),
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: user ? const Color(0xFF6750D8) : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(m['text']!, style: TextStyle(color: user ? Colors.white : Colors.black87)),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Row(children: [
              Expanded(child: Text(_status, style: TextStyle(fontSize: 11, color: Colors.grey.shade700))),
              if (_busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                IconButton.filledTonal(
                  onPressed: _busy ? null : _voice,
                  icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                  tooltip: 'تحدث',
                ),
                const SizedBox(width: 6),
                Expanded(child: TextField(
                  controller: _message,
                  minLines: 1, maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(hintText: 'اكتب أمراً لهاتفك...', contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
                )),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _busy ? null : _send,
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: 'إرسال',
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
