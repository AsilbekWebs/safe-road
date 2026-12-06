import 'package:flutter/material.dart';

import '../core/physics.dart';
import '../data/api_client.dart';
import '../services/app_scope.dart';
import '../widgets/common.dart';

/// Hisobga kirish / ro'yxatdan o'tish / chiqish oynasi.
Future<void> showAccountSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AccountSheet(),
  );
}

class _AccountSheet extends StatefulWidget {
  const _AccountSheet();

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  bool _register = false;
  bool _busy = false;
  String? _error;
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = AppScope.of(context);
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = 'Login va parolni kiriting.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_register) {
        await s.api.register(
          username: username,
          password: password,
          phone: _phone.text.trim(),
          vehicleType: s.store.vehicleId,
        );
      } else {
        await s.api.login(username, password);
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text('Xush kelibsiz, $username!')));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.status == 401 ? "Login yoki parol noto'g'ri." : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pad = EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16);

    if (s.store.isLoggedIn) {
      return Padding(
        padding: pad,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Hisob: ${s.store.username ?? ''}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text(
              'Safarlar, charchoq testlari va xabarlaringiz serverda saqlanadi.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () async {
                await s.api.logout();
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.logout),
              label: const Text('Hisobdan chiqish'),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: pad,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _register ? "Ro'yxatdan o'tish" : 'Hisobga kirish',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _username,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Login'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Parol',
                helperText: _register ? "Kamida 8 belgi, faqat raqamlardan iborat bo'lmasin" : null,
              ),
            ),
            if (_register) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Telefon (ixtiyoriy)', hintText: '+998 90 123 45 67'),
              ),
              const SizedBox(height: 6),
              Text(
                'Transport turi: ${vehicleById(s.store.vehicleId).name}',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.red)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? 'Kuting…' : (_register ? "Ro'yxatdan o'tish" : 'Kirish')),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _register = !_register),
              child: Text(_register ? 'Hisobim bor: kirish' : "Hisobim yo'q: ro'yxatdan o'tish"),
            ),
          ],
        ),
      ),
    );
  }
}
