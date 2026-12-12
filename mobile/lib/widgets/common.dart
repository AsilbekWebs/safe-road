import 'package:flutter/material.dart';

/// Ilova ranglari: tungi yo'l — to'q ko'k fon, yo'l chizig'i firuza, xavf darajasi sariq/to'q sariq/qizil.
class AppColors {
  static const background = Color(0xFF070B12);
  static const panel = Color(0xFF111824);
  static const panel2 = Color(0xFF1A2333);
  static const glass = Color(0xE60D1420);
  static const line = Color(0xFF263246);
  static const muted = Color(0xFF8FA0B6);
  static const cyan = Color(0xFF22E3FF);
  static const green = Color(0xFF3DDC84);
  static const yellow = Color(0xFFFFD43B);
  static const orange = Color(0xFFFF8A1F);
  static const red = Color(0xFFFF3B3B);
  static const amber = Color(0xFFFFB81C);
  static const blue = Color(0xFF4A86F2);
  static const infoBg = Color(0xFF14243D);

  /// Burilish keskinligi rangi: 0 yumshoq … 3 juda keskin.
  static Color severity(int s) => const [cyan, yellow, orange, red][s.clamp(0, 3)];
}

/// Yo'l belgisi ko'rinishidagi tezlik: oq doira, qizil hoshiya.
class SpeedSign extends StatelessWidget {
  const SpeedSign({super.key, required this.value, this.size = 112, this.pulse = false});

  final int? value;
  final double size;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final sign = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.red, width: size * 0.11),
      ),
      child: Text(
        value?.toString() ?? '–',
        style: TextStyle(color: Colors.black, fontSize: size * 0.34, fontWeight: FontWeight.w800),
      ),
    );
    if (!pulse) return sign;
    return TweenAnimationBuilder<double>(
      key: ValueKey(value),
      tween: Tween(begin: 1.08, end: 1.0),
      duration: const Duration(milliseconds: 500),
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: sign,
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, required this.child, this.padding = const EdgeInsets.all(16)});

  final String? title;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? AppColors.red : null,
      behavior: SnackBarBehavior.floating,
    ));
}

String formatDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}
