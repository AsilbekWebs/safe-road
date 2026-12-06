import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/models.dart';
import '../services/app_scope.dart';
import '../widgets/common.dart';

Future<void> _launch(BuildContext context, Uri uri) async {
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) showMessage(context, "Ilovani ochib bo'lmadi: $uri", error: true);
}

Uri smsUri(List<String> phones, String body) =>
    Uri.parse('sms:${phones.map((p) => p.replaceAll(RegExp(r'[^\d+]'), '')).join(',')}'
        '?body=${Uri.encodeComponent(body)}');

class SosScreen extends StatefulWidget {
  const SosScreen({super.key});

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  Future<void> _addContact() async {
    final store = AppScope.of(context).store;
    final name = TextEditingController();
    final phone = TextEditingController();
    final result = await showDialog<EmergencyContact>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Kontakt qo'shish"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Ism')),
            const SizedBox(height: 10),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Telefon', hintText: '+998 90 123 45 67'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Bekor qilish')),
          FilledButton(
            onPressed: () {
              final n = name.text.trim(), p = phone.text.trim();
              if (n.isEmpty || !RegExp(r'^\+?[\d\s()-]{6,}$').hasMatch(p)) return;
              Navigator.pop(ctx, EmergencyContact(n, p));
            },
            child: const Text("Qo'shish"),
          ),
        ],
      ),
    );
    name.dispose();
    phone.dispose();
    if (result == null) return;
    await store.saveContacts([...store.contacts, result]);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final crash = s.crash;
    final contacts = s.store.contacts;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Zarbani kuzatish',
          child: ValueListenableBuilder<bool>(
            valueListenable: crash.active,
            builder: (context, active, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<double>(
                  valueListenable: crash.currentG,
                  builder: (context, g, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LinearProgressIndicator(
                        value: (g / 8).clamp(0.0, 1.0).toDouble(),
                        minHeight: 14,
                        color: g >= crash.thresholdG ? AppColors.red : AppColors.blue,
                        backgroundColor: AppColors.panel2,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        active ? '${g.toStringAsFixed(1)} g, kuzatilmoqda' : 'Kuzatuv o\'chiq',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton(
                      onPressed: () {
                        if (active) {
                          crash.stop();
                        } else {
                          crash.start();
                        }
                      },
                      child: Text(active ? "Kuzatuvni o'chirish" : 'Kuzatuvni yoqish'),
                    ),
                    OutlinedButton(onPressed: crash.simulate, child: const Text('Zarbani sinash')),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<double>(
                  value: crash.thresholdG,
                  decoration: const InputDecoration(labelText: 'Sezgirlik chegarasi'),
                  items: const [
                    DropdownMenuItem(value: 3.0, child: Text('3 g, sezgir')),
                    DropdownMenuItem(value: 4.0, child: Text('4 g, tavsiya')),
                    DropdownMenuItem(value: 6.0, child: Text('6 g, faqat kuchli zarba')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    crash.thresholdG = v;
                    s.store.setCrashThresholdG(v);
                    setState(() {});
                  },
                ),
                const SizedBox(height: 8),
                const Text(
                  "Haydash boshlanganda kuzatuv avtomatik yoqiladi. Keskin zarba sezilsa, 20 soniya ortga sanaladi; "
                  "«Men yaxshiman» bosilmasa, joylashuvingiz bilan favqulodda xabar tayyorlanadi.",
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Favqulodda kontaktlar',
          child: Column(
            children: [
              if (contacts.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text("Kontakt qo'shing: avariyada ularga xabar tayyorlanadi.", style: TextStyle(color: AppColors.muted)),
                ),
              for (var i = 0; i < contacts.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person),
                  title: Text(contacts[i].name),
                  subtitle: Text(contacts[i].phone),
                  trailing: IconButton(
                    tooltip: "O'chirish",
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final list = [...contacts]..removeAt(i);
                      await s.store.saveContacts(list);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(onPressed: _addContact, icon: const Icon(Icons.add), label: const Text("Kontakt qo'shish")),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.red, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52)),
                onPressed: () => _launch(context, Uri.parse('tel:103')),
                icon: const Icon(Icons.local_hospital),
                label: const Text('Tez yordam: 103'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => _launch(context, Uri.parse('tel:102')),
                icon: const Icon(Icons.local_police),
                label: const Text('IIV: 102'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Zarbadan keyingi ortga sanash. Haydovchi javob bermasa, favqulodda xabar tayyorlanadi.
class SosCountdownPage extends StatefulWidget {
  const SosCountdownPage({super.key, required this.reason});

  final String reason;

  @override
  State<SosCountdownPage> createState() => _SosCountdownPageState();
}

class _SosCountdownPageState extends State<SosCountdownPage> {
  int _left = sosCountdownSeconds;
  Timer? _timer;
  String? _message;
  List<EmergencyContact> _contacts = [];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _contacts = AppScope.of(context).store.contacts;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    final s = AppScope.of(context);
    setState(() => _left--);
    s.alerts.tick();
    if (_left <= 0) {
      _timer?.cancel();
      _prepareMessage();
    }
  }

  Future<void> _prepareMessage() async {
    final s = AppScope.of(context);
    Position? pos = s.monitor.position;
    if (pos == null) {
      try {
        pos = await Geolocator.getLastKnownPosition();
      } catch (_) {
        pos = null;
      }
    }
    final now = TimeOfDay.now();
    final hm = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final location = pos == null
        ? 'aniqlanmadi'
        : 'https://maps.google.com/?q=${pos.latitude.toStringAsFixed(5)},${pos.longitude.toStringAsFixed(5)}';
    s.monitor.addEvent('sos', 'SOS xabari tayyorlandi');
    if (!mounted) return;
    setState(() {
      _message = 'SOS! Safe Road ilovasi avariya ehtimolini aniqladi ($hm). '
          'Haydovchi $sosCountdownSeconds soniya javob bermadi.\n'
          'Joylashuv: $location\n'
          "Iltimos, darhol bog'laning yoki 103 ga qo'ng'iroq qiling.";
    });
  }

  @override
  Widget build(BuildContext context) {
    final msg = _message;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(msg == null ? 'Zarba aniqlandi' : 'Favqulodda xabar')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: msg == null ? _countdown() : _messageView(msg),
      ),
    );
  }

  Widget _countdown() {
    return Column(
      children: [
        Text(widget.reason, style: const TextStyle(color: AppColors.muted)),
        const Spacer(),
        SizedBox(
          width: 200,
          height: 200,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: _left / sosCountdownSeconds,
                strokeWidth: 12,
                color: AppColors.red,
                backgroundColor: AppColors.panel2,
              ),
              Center(child: Text('$_left', style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w800))),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text('Hammasi joyidami? Bekor qilinmasa, favqulodda xabar tayyorlanadi.', textAlign: TextAlign.center),
        const Spacer(),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
          onPressed: () {
            _timer?.cancel();
            AppScope.of(context).monitor.addEvent('crash_detected', 'SOS bekor qilindi: haydovchi javob berdi');
            Navigator.pop(context);
          },
          child: const Text('Men yaxshiman', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }

  Widget _messageView(String msg) {
    return ListView(
      children: [
        const Text(
          "Telefon xabarni o'zi yubora olmaydi: quyidagi tugmalar SMS yoki qo'ng'iroq ilovasini ochadi.",
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 12),
        SectionCard(child: SelectableText(msg)),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.red, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(56)),
          onPressed: () => _launch(context, Uri.parse('tel:103')),
          icon: const Icon(Icons.call),
          label: const Text("103 ga qo'ng'iroq"),
        ),
        const SizedBox(height: 10),
        if (_contacts.isNotEmpty)
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => _launch(context, smsUri(_contacts.map((c) => c.phone).toList(), msg)),
            icon: const Icon(Icons.sms),
            label: const Text('Barcha kontaktlarga SMS'),
          ),
        for (final c in _contacts)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => _launch(context, smsUri([c.phone], msg)),
              child: Text('SMS: ${c.name}, ${c.phone}'),
            ),
          ),
        if (_contacts.isEmpty)
          const Text("Kontaktlar yo'q. SOS bo'limida qo'shing.", style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 16),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Yopish')),
      ],
    );
  }
}
