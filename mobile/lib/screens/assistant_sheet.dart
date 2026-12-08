import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../ai/assistant.dart';
import '../services/app_scope.dart';
import '../widgets/common.dart';

const _suggestions = [
  'Eng yaqin propan zapravka',
  "Yo'l holati qanday?",
  'Oldinda radar bormi?',
  "Yo'lda benzin zapravka",
  'Chorsu bozoriga olib bor',
];

/// Sun'iy intellekt yordamchisi: ovoz yoki matn bilan buyruq.
class AssistantSheet extends StatefulWidget {
  const AssistantSheet({super.key});

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final SpeechToText _stt = SpeechToText();
  bool _sttReady = false;
  bool _listening = false;
  String? _localeId;

  @override
  void dispose() {
    _stt.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    _text.clear();
    final a = AppScope.of(context).assistant;
    final reply = await a.ask(text);
    if (reply != null && mounted) AppScope.of(context).alerts.speak(reply);
    _toEnd();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  Future<void> _mic() async {
    if (_listening) {
      await _stt.stop();
      setState(() => _listening = false);
      return;
    }
    if (!_sttReady) {
      _sttReady = await _stt.initialize(onStatus: (s) {
        if ((s == 'done' || s == 'notListening') && mounted) setState(() => _listening = false);
      });
      if (_sttReady) {
        final locales = await _stt.locales();
        String? pick(String prefix) {
          for (final l in locales) {
            if (l.localeId.toLowerCase().startsWith(prefix)) return l.localeId;
          }
          return null;
        }

        _localeId = pick('uz') ?? pick('ru');
      }
    }
    if (!_sttReady) {
      if (mounted) showMessage(context, "Ovozni tanib bo'lmadi: mikrofonga ruxsat bering yoki Google ilovasini yangilang.", error: true);
      return;
    }
    setState(() => _listening = true);
    await _stt.listen(
      localeId: _localeId,
      listenFor: const Duration(seconds: 12),
      pauseFor: const Duration(seconds: 3),
      onResult: (r) {
        _text.text = r.recognizedWords;
        if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
          setState(() => _listening = false);
          _send(r.recognizedWords);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context).assistant;
    return AnimatedBuilder(
      animation: a,
      builder: (context, _) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.auto_awesome, color: AppColors.amber),
                title: const Text('AI yordamchi', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text('Ovoz yoki matn bilan: joy qidirish, yo\'l, radar, yo\'l holati'),
                trailing: IconButton(tooltip: 'Yangi suhbat', onPressed: a.reset, icon: const Icon(Icons.refresh)),
              ),
              if (!aiEnabled)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    "Sun'iy intellekt hali ulanmagan: Firebase sozlamasi (google-services.json) qo'shilgach ishlaydi.",
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
              Expanded(
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final m in a.messages)
                      Align(
                        alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                          decoration: BoxDecoration(
                            color: m.fromUser ? AppColors.amber : const Color(0xFF1D2D4A),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(m.text, style: TextStyle(color: m.fromUser ? Colors.black : Colors.white, fontSize: 15)),
                        ),
                      ),
                    if (a.busy)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                      ),
                    if (a.messages.isEmpty)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final s in _suggestions) ActionChip(label: Text(s), onPressed: aiEnabled ? () => _send(s) : null),
                        ],
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          enabled: aiEnabled,
                          textInputAction: TextInputAction.send,
                          onSubmitted: _send,
                          decoration: const InputDecoration(hintText: "Masalan: eng yaqin metan zapravka", isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        tooltip: 'Gapirish',
                        style: IconButton.styleFrom(backgroundColor: _listening ? AppColors.red : AppColors.amber),
                        onPressed: aiEnabled ? _mic : null,
                        icon: Icon(_listening ? Icons.stop : Icons.mic, color: Colors.black),
                      ),
                      IconButton(
                        tooltip: 'Yuborish',
                        onPressed: aiEnabled && !a.busy ? () => _send(_text.text) : null,
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
