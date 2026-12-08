import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

import '../core/geo_link.dart';

/// Manzil: Telegram'dan kelgan lokatsiya, xaritada tanlangan joy yoki qidiruv natijasi.
class NavState extends ChangeNotifier {
  GeoTarget? destination;

  /// Koordinatasiz manzil matni (qidiruv orqali topiladi).
  String? pendingQuery;

  StreamSubscription<Uri>? _sub;
  String? _lastLink;

  void setTarget(GeoTarget t) {
    if (t.hasPoint) {
      destination = t;
      pendingQuery = null;
    } else {
      pendingQuery = t.query;
    }
    notifyListeners();
  }

  void clear() {
    destination = null;
    pendingQuery = null;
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
    super.dispose();
  }
}
