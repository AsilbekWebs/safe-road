import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

import '../core/geo_link.dart';
import '../data/radar_db.dart';
import '../map/yandex_api.dart';
import '../nav/guide.dart';
import '../nav/models.dart';
import 'alert_player.dart';
import 'drive_monitor.dart';

/// Manzil, qidiruv, marshrut va yo'l ko'rsatish (navigatsiya) holati.
class NavState extends ChangeNotifier {
  NavState({required this.alerts});

  final AlertPlayer alerts;
  DriveMonitor? _monitor;

  GeoTarget? destination;

  /// Koordinatasiz manzil matni (qidiruv orqali topiladi).
  String? pendingQuery;

  // ---- Qidiruv ----
  List<Place> places = const [];
  bool searching = false;
  String? searchError;

  // ---- Marshrut ----
  List<RouteOption> routes = const [];
  int selected = 0;
  bool loadingRoute = false;
  String? routeError;

  // ---- Navigatsiya ----
  bool navigating = false;
  NavigationGuide? _guide;
  GuideState? guide;
  DateTime _lastReroute = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<String> _announced = {};

  /// Oldindagi yo'l xavfi (asfaltsiz yo'l, notekislik, temir yo'l) — ekranda ko'rsatiladi.
  String? hazardAhead;

  StreamSubscription<Uri>? _sub;
  String? _lastLink;

  /// Manzil GPS aniqlanmasdan oldin kelgan bo'lsa (masalan, Telegram'dan), joylashuv kelgach marshrut quriladi.
  bool _needRoute = false;

  RouteOption? get route => routes.isEmpty ? null : routes[selected.clamp(0, routes.length - 1)];

  void attach(DriveMonitor m) {
    _monitor = m;
    m.addListener(_onMonitor);
  }

  GeoPoint? get _here {
    final p = _monitor?.position;
    return p == null ? null : GeoPoint(p.latitude, p.longitude);
  }

  void setTarget(GeoTarget t) {
    if (t.hasPoint) {
      destination = t;
      pendingQuery = null;
      places = const [];
      notifyListeners();
      if (yandexEnabled) {
        if (_here == null) {
          _needRoute = true;
        } else {
          buildRoutes();
        }
      }
    } else {
      pendingQuery = t.query;
      notifyListeners();
      final q = t.query;
      if (yandexEnabled && q != null) {
        if (_here == null) {
          _needRoute = true;
        } else {
          _searchPending(q);
        }
      }
    }
  }

  void _searchPending(String q) {
    search(q).then((_) {
      if (places.isNotEmpty && pendingQuery == q) choosePlace(places.first);
    });
  }

  void choosePlace(Place p) {
    setTarget(GeoTarget(lat: p.point.lat, lon: p.point.lon, label: p.name));
  }

  void clear() {
    stopNavigation();
    destination = null;
    pendingQuery = null;
    routes = const [];
    places = const [];
    routeError = null;
    notifyListeners();
  }

  void clearPlaces() {
    places = const [];
    notifyListeners();
  }

  Future<void> search(String text, {bool alongRoute = false}) async {
    final here = _here;
    if (!yandexEnabled || here == null || text.trim().isEmpty) return;
    searching = true;
    searchError = null;
    notifyListeners();
    try {
      places = await YandexApi.instance.search(text.trim(), here, along: alongRoute ? route?.points : null);
      if (places.isEmpty) searchError = 'Hech narsa topilmadi';
    } catch (e) {
      searchError = "Qidirib bo'lmadi: internetni tekshiring";
      places = const [];
    } finally {
      searching = false;
      notifyListeners();
    }
  }

  Future<void> buildRoutes() async {
    final here = _here;
    final d = destination;
    if (!yandexEnabled || here == null || d == null || !d.hasPoint) return;
    loadingRoute = true;
    routeError = null;
    notifyListeners();
    try {
      routes = await YandexApi.instance.routes(here, GeoPoint(d.lat!, d.lon!), azimuth: _monitor?.heading);
      selected = 0;
      if (routes.isEmpty) routeError = "Marshrut topilmadi";
      if (navigating && routes.isNotEmpty) _startGuide();
    } catch (e) {
      routeError = "Marshrut qurib bo'lmadi: internetni tekshiring";
    } finally {
      loadingRoute = false;
      notifyListeners();
    }
  }

  void selectRoute(int i) {
    if (i < 0 || i >= routes.length) return;
    selected = i;
    notifyListeners();
  }

  void startNavigation() {
    if (route == null) return;
    navigating = true;
    _announced.clear();
    _startGuide();
    notifyListeners();
  }

  void _startGuide() {
    final r = route;
    if (r == null) return;
    _guide = NavigationGuide(r);
    guide = null;
    _monitor?.setRouteCameras([
      for (final c in r.cameras) RadarPoint(0, c.point.lat, c.point.lon, true, speedLimitKmh: c.speedLimitKmh),
    ]);
  }

  void stopNavigation() {
    navigating = false;
    hazardAhead = null;
    _guide = null;
    guide = null;
    _monitor?.routeSpeedLimitKmh = null;
    _monitor?.setRouteCameras(const []);
  }

  void _onMonitor() {
    if (_needRoute && _here != null) {
      _needRoute = false;
      final q = pendingQuery;
      if (destination != null) {
        buildRoutes();
      } else if (q != null) {
        _searchPending(q);
      }
    }
    final m = _monitor;
    final g = _guide;
    final p = m?.position;
    if (!navigating || m == null || g == null || p == null) return;
    final st = g.update(GeoPoint(p.latitude, p.longitude), accuracyM: p.accuracy);
    guide = st;
    m.routeSpeedLimitKmh = st.speedLimitKmh;
    if (st.arrived) {
      alerts.alert('Manzilga yetib keldingiz', force: true);
      stopNavigation();
      routes = const [];
      destination = null;
      notifyListeners();
      return;
    }
    if (st.offRoute && DateTime.now().difference(_lastReroute) > const Duration(seconds: 15)) {
      _lastReroute = DateTime.now();
      alerts.alert('Marshrut qayta hisoblanmoqda', force: true);
      buildRoutes();
    }
    // Yo'l xavflari: 300 m qolganda bir marta aytiladi.
    hazardAhead = null;
    final r = route;
    if (r != null) {
      for (final h in r.hazards) {
        final d = g.cumAt(h.pointIndex) - st.alongM;
        if (d < -20) continue;
        if (d > 300) break;
        hazardAhead = '${h.text} (${d.round()} m)';
        if (_announced.add('hz-${h.kind}-${h.pointIndex}')) alerts.alert(h.text, force: true);
        break;
      }
    }
    final next = st.next;
    final nd = st.nextDistanceM;
    if (next != null && nd != null) {
      // Manevr oldidan ikki marta: ~400 m va ~100 m da.
      for (final mark in const [400.0, 100.0]) {
        final key = '${next.pointIndex}-$mark';
        if (nd <= mark && nd > mark - 150 && _announced.add(key)) {
          alerts.alert(maneuverPhrase(next, nd), force: true);
        }
      }
    }
    notifyListeners();
  }

  /// Boshqa ilovadan "xaritada ochish" bosilganda (geo:, google.navigation:, Google/Yandex havolalari).
  Future<void> listenForLinks() async {
    final links = AppLinks();
    void handle(Uri uri) {
      final s = uri.toString();
      if (s == _lastLink) return;
      _lastLink = s;
      final t = parseGeoLink(s);
      debugPrint('SR link $s -> $t');
      if (t != null) setTarget(t);
    }

    try {
      final initial = await links.getInitialLink();
      if (initial != null) handle(initial);
    } catch (e) {
      debugPrint('SR link error: $e');
    }
    _sub = links.uriLinkStream.listen(handle, onError: (Object e) => debugPrint('SR link error: $e'));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _monitor?.removeListener(_onMonitor);
    super.dispose();
  }
}
