import 'package:flutter/material.dart';

import '../data/quiz_bank.dart';
import '../widgets/common.dart';

/// Vaziyatli kazuslar (internetsiz ishlaydi).
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key});

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  int _index = 0;
  int _correct = 0;
  int? _selected;

  bool get _finished => _index >= quizBank.length;

  void _choose(int i) {
    if (_selected != null) return;
    setState(() {
      _selected = i;
      if (i == quizBank[_index].correct) _correct++;
    });
  }

  void _next() {
    setState(() {
      if (_finished) {
        _index = 0;
        _correct = 0;
      } else {
        _index++;
      }
      _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) {
      final total = quizBank.length;
      final message = _correct >= total - 1
          ? "A'lo! Qoidalarni yaxshi bilasiz."
          : _correct >= (total * 0.7).round()
              ? "Yaxshi natija. Xato qilgan vaziyatlarni qayta ko'rib chiqing."
              : 'Qoidalarni takrorlash kerak. Kazuslarni qaytadan yeching.';
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 24),
          Center(child: SpeedSign(value: _correct, size: 150)),
          const SizedBox(height: 16),
          Text("$_correct / $total to'g'ri javob", textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton(onPressed: _next, child: const Text('Qaytadan boshlash')),
        ],
      );
    }

    final q = quizBank[_index];
    final answered = _selected != null;
    final ok = answered && _selected == q.correct;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: LinearProgressIndicator(
                value: (_index + 1) / quizBank.length,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 12),
            Text('${_index + 1} / ${quizBank.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          height: 120,
          decoration: BoxDecoration(color: AppColors.panel2, borderRadius: BorderRadius.circular(16)),
          child: Icon(q.icon, size: 64, color: AppColors.amber),
        ),
        const SizedBox(height: 16),
        Text(q.text, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, height: 1.3)),
        const SizedBox(height: 14),
        for (var i = 0; i < q.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.all(14),
                minimumSize: const Size.fromHeight(52),
                backgroundColor: !answered
                    ? null
                    : i == q.correct
                        ? const Color(0xFF1D3A73)
                        : i == _selected
                            ? const Color(0xFF5A1C1A)
                            : null,
                side: BorderSide(
                  color: !answered
                      ? AppColors.line
                      : i == q.correct
                          ? AppColors.blue
                          : i == _selected
                              ? AppColors.red
                              : AppColors.line,
                ),
              ),
              onPressed: () => _choose(i), // javob berilgach _choose hech narsa qilmaydi
              child: Text(q.options[i], style: const TextStyle(color: Colors.white, fontSize: 16)),
            ),
          ),
        if (answered) ...[
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ok ? "To'g'ri" : "Noto'g'ri", style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(q.explanation),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _next,
            child: Text(_index == quizBank.length - 1 ? "Natijani ko'rish" : 'Keyingi'),
          ),
        ],
        const SizedBox(height: 8),
        Text("To'g'ri javoblar: $_correct", style: const TextStyle(color: AppColors.muted)),
      ],
    );
  }
}
