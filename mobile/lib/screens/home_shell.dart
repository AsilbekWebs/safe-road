import 'package:flutter/material.dart';

import '../services/app_scope.dart';
import 'curve_screen.dart';
import 'drive_screen.dart';
import 'fatigue_screen.dart';
import 'learn_screen.dart';
import 'sos_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _crashHooked = false;

  static const _titles = ['Haydash', 'Burilishda xavfsiz tezlik', 'Charchoqni tekshirish', 'Vaziyatli kazuslar', 'Avariyada SOS'];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_crashHooked) return;
    _crashHooked = true;
    final services = AppScope.of(context);
    // Zarba aniqlansa, qaysi ekranda bo'lishidan qat'i nazar ortga sanash ochiladi.
    services.crash.onCrash = (g) {
      services.monitor.addEvent('crash_detected', 'Zarba: ${g.toStringAsFixed(1)} g');
      navigatorKey.currentState?.push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => SosCountdownPage(reason: 'Sensor ${g.toStringAsFixed(1)} g zarbani qayd etdi.'),
      ));
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Haydash ekrani — to'liq xarita, sarlavhasiz.
      appBar: _index == 0
          ? null
          : AppBar(title: Text(_titles[_index], style: const TextStyle(fontWeight: FontWeight.w800))),
      body: IndexedStack(
        index: _index,
        children: const [DriveScreen(), CurveScreen(), FatigueScreen(), LearnScreen(), SosScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.speed), label: 'Haydash'),
          NavigationDestination(icon: Icon(Icons.turn_right), label: 'Burilish'),
          NavigationDestination(icon: Icon(Icons.visibility), label: 'Charchoq'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: "O'rganish"),
          NavigationDestination(icon: Icon(Icons.sos), label: 'SOS'),
        ],
      ),
    );
  }
}
