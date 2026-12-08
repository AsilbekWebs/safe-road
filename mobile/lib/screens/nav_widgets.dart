import 'dart:async';

import 'package:flutter/material.dart';

import '../nav/guide.dart';
import '../nav/models.dart';
import '../services/nav_state.dart';
import '../widgets/common.dart';

/// Tez qidiruv toifalari (Yandex bazasida ruscha nomlar bilan qidiriladi).
const List<(String, String, IconData)> placeCategories = [
  ('Benzin', 'АЗС', Icons.local_gas_station),
  ('Propan', 'пропан АГЗС', Icons.propane_tank_outlined),
  ('Metan', 'метан АГНКС', Icons.propane_outlined),
  ('Elektr zaryad', 'электрозаправка', Icons.ev_station),
  ('Avtoservis', 'автосервис', Icons.build_outlined),
  ('Avtoyuvish', 'автомойка', Icons.local_car_wash),
  ('Dorixona', 'аптека', Icons.local_pharmacy_outlined),
  ('Kafe', 'кафе', Icons.restaurant),
];

String formatDurationShort(double seconds) {
  final m = (seconds / 60).round();
  if (m < 60) return '$m daq';
  return '${m ~/ 60} soat ${m % 60} daq';
}

String formatDistance(double m) => m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km';

/// Yuqoridagi qidiruv satri va toifalar (Yandex xaritasi bilan).
class SearchBarPanel extends StatelessWidget {
  const SearchBarPanel({super.key, required this.onOpen});
  final void Function([String? query]) onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.white,
          elevation: 4,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => onOpen(),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(Icons.search, color: Colors.black54),
                  SizedBox(width: 10),
                  Text('Qayerga boramiz?', style: TextStyle(color: Colors.black54, fontSize: 17)),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final c in placeCategories)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    avatar: Icon(c.$3, size: 18, color: Colors.black87),
                    label: Text(c.$1, style: const TextStyle(color: Colors.black87)),
                    backgroundColor: Colors.white,
                    side: BorderSide.none,
                    elevation: 2,
                    onPressed: () => onOpen(c.$2),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Qidiruv oynasi: matn, toifalar, natijalar ro'yxati.
class SearchSheet extends StatefulWidget {
  const SearchSheet({super.key, required this.nav, this.initialQuery});
  final NavState nav;
  final String? initialQuery;

  @override
  State<SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<SearchSheet> {
  late final TextEditingController _text = TextEditingController(text: _label(widget.initialQuery));
  Timer? _debounce;
  bool _along = false;
  String? _query;

  static String _label(String? q) {
    if (q == null) return '';
    for (final c in placeCategories) {
      if (c.$2 == q) return c.$1;
    }
    return q;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery != null) _run(widget.initialQuery!);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _run(String q) {
    _query = q;
    widget.nav.search(q, alongRoute: _along);
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () {
      if (v.trim().length >= 2) _run(v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final nav = widget.nav;
    return AnimatedBuilder(
      animation: nav,
      builder: (context, _) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.8,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _text,
                  autofocus: widget.initialQuery == null,
                  textInputAction: TextInputAction.search,
                  onChanged: _onChanged,
                  onSubmitted: (v) => _run(v),
                  decoration: InputDecoration(
                    hintText: 'Manzil, joy yoki tashkilot',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: nav.searching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : null,
                  ),
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final c in placeCategories)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: Icon(c.$3, size: 18),
                          label: Text(c.$1),
                          selected: _query == c.$2,
                          onSelected: (_) {
                            _text.text = c.$1;
                            _run(c.$2);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              if (nav.route != null)
                SwitchListTile(
                  dense: true,
                  title: const Text("Marshrut bo'ylab qidirish"),
                  value: _along,
                  onChanged: (v) {
                    setState(() => _along = v);
                    if (_query != null) _run(_query!);
                  },
                ),
              if (nav.searchError != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(nav.searchError!, style: const TextStyle(color: AppColors.muted)),
                ),
              Expanded(
                child: ListView.separated(
                  itemCount: nav.places.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final p = nav.places[i];
                    return ListTile(
                      leading: const Icon(Icons.place_outlined),
                      title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        [
                          if (p.category != null) p.category!,
                          if (p.address != null) p.address!,
                          if (p.hours != null) p.hours!,
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: p.distanceM == null ? null : Text(formatDistance(p.distanceM!)),
                      onTap: () {
                        nav.choosePlace(p);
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
    );
  }
}

/// Marshrutni tanlash: vaqt (probka bilan), masofa; "Yo'lga chiqish".
class RoutePanel extends StatelessWidget {
  const RoutePanel({super.key, required this.nav, required this.onGo});
  final NavState nav;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context) {
    final d = nav.destination;
    return Container(
      color: AppColors.panel,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.location_on, color: AppColors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(d?.label ?? 'Manzil',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              IconButton(onPressed: nav.clear, icon: const Icon(Icons.close), tooltip: 'Bekor qilish'),
            ],
          ),
          if (nav.loadingRoute) const LinearProgressIndicator(),
          if (nav.routeError != null) Text(nav.routeError!, style: const TextStyle(color: AppColors.red)),
          SizedBox(
            height: 74,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < nav.routes.length; i++)
                  GestureDetector(
                    onTap: () => nav.selectRoute(i),
                    child: Container(
                      width: 150,
                      margin: const EdgeInsets.only(right: 8, top: 4),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: i == nav.selected ? const Color(0xFF1D2D4A) : const Color(0xFF1A1D22),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: i == nav.selected ? const Color(0xFF1A73E8) : Colors.transparent, width: 2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(formatDurationShort(nav.routes[i].bestTimeS),
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                          Text(
                            '${formatDistance(nav.routes[i].distanceM)}'
                            '${_jam(nav.routes[i])}',
                            style: const TextStyle(color: AppColors.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: AppColors.amber,
              foregroundColor: Colors.black,
            ),
            onPressed: nav.routes.isEmpty ? null : onGo,
            icon: const Icon(Icons.navigation),
            label: const Text("Yo'lga chiqish", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  static String _jam(RouteOption r) {
    final t = r.timeWithTrafficS;
    if (t == null) return '';
    final extra = ((t - r.timeS) / 60).round();
    return extra >= 2 ? ' · probka +$extra daq' : ' · probka yo\'q';
  }
}

IconData maneuverIcon(String action) => switch (action) {
      'left' => Icons.turn_left,
      'right' => Icons.turn_right,
      'slight_left' => Icons.turn_slight_left,
      'slight_right' => Icons.turn_slight_right,
      'hard_left' => Icons.turn_sharp_left,
      'hard_right' => Icons.turn_sharp_right,
      'uturn' => Icons.u_turn_left,
      'roundabout' => Icons.roundabout_left,
      'finish' => Icons.flag,
      _ => Icons.straight,
    };

/// Navigatsiya paytida yuqoridagi manevr kartasi (Yandex Navigator kabi).
class ManeuverBanner extends StatelessWidget {
  const ManeuverBanner({super.key, required this.state});
  final GuideState state;

  @override
  Widget build(BuildContext context) {
    final next = state.next;
    final d = state.nextDistanceM;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xF0134E2E),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
      ),
      child: Row(
        children: [
          Icon(maneuverIcon(next?.action ?? 'straight'), size: 46, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d == null ? "To'g'riga" : formatDistance(d),
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, height: 1.1)),
                if (next != null)
                  Text(next.street ?? next.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Navigatsiya paytida pastki panel: qolgan vaqt, masofa, yetib borish vaqti.
class NavBottomBar extends StatelessWidget {
  const NavBottomBar({super.key, required this.state, required this.onStop, required this.onSearch});
  final GuideState? state;
  final VoidCallback onStop;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final arrive = s == null ? null : DateTime.now().add(Duration(seconds: s.remainingS.round()));
    return Container(
      color: AppColors.panel,
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: s == null
                ? const Text('Marshrut boshlanmoqda...')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(formatDurationShort(s.remainingS),
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF4ADE80))),
                      Text(
                        '${formatDistance(s.remainingM)} · ${arrive!.hour.toString().padLeft(2, '0')}:${arrive.minute.toString().padLeft(2, '0')} da yetasiz',
                        style: const TextStyle(color: AppColors.muted, fontSize: 13),
                      ),
                    ],
                  ),
          ),
          IconButton.filledTonal(
            tooltip: 'Marshrut bo\'ylab zapravka va boshqa joylar',
            onPressed: onSearch,
            icon: const Icon(Icons.local_gas_station),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red, foregroundColor: Colors.white),
            onPressed: onStop,
            child: const Text('Tugatish'),
          ),
        ],
      ),
    );
  }
}

/// Probka tugmasi: svetofor rangida, Yandex probka bali (0–10) bilan.
class TrafficButton extends StatelessWidget {
  const TrafficButton({super.key, required this.on, required this.level, required this.onTap});
  final bool on;
  final int? level;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lv = level;
    final color = !on || lv == null
        ? Colors.grey
        : (lv <= 3 ? const Color(0xFF22A447) : (lv <= 6 ? const Color(0xFFF2B01E) : const Color(0xFFE5322B)));
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 4,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 50,
          height: 50,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: Text(on && lv != null ? '$lv' : 'P',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
            ),
          ),
        ),
      ),
    );
  }
}
