/// Tashqi ilovadan (Telegram, WhatsApp, brauzer) kelgan lokatsiya havolasini o'qish.
///
/// Qo'llab-quvvatlanadi:
/// * `geo:41.31,69.27`, `geo:0,0?q=41.31,69.27(Nom)`, `geo:0,0?q=Manzil+matni`
/// * `google.navigation:q=41.31,69.27`
/// * `https://maps.google.com/?q=41.31,69.27`, `https://www.google.com/maps/@41.31,69.27,15z`,
///   `https://www.google.com/maps/place/.../@41.31,69.27,...`
/// * `https://yandex.uz/maps/?pt=69.27,41.31` yoki `?ll=69.27,41.31` (Yandex'da avval uzunlik)
class GeoTarget {
  const GeoTarget({this.lat, this.lon, this.label, this.query});
  final double? lat;
  final double? lon;
  final String? label;

  /// Koordinata o'rniga manzil matni kelgan bo'lsa (qidiruv orqali topiladi).
  final String? query;

  bool get hasPoint => lat != null && lon != null;

  @override
  String toString() => 'GeoTarget($lat, $lon, $label, $query)';
}

final _pair = RegExp(r'(-?\d{1,3}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)');

bool _valid(double la, double lo) => la.abs() <= 90 && lo.abs() <= 180 && !(la == 0 && lo == 0);

GeoTarget? _fromLatLonText(String text, {String? label}) {
  final m = _pair.firstMatch(text);
  if (m == null) return null;
  final la = double.parse(m.group(1)!), lo = double.parse(m.group(2)!);
  return _valid(la, lo) ? GeoTarget(lat: la, lon: lo, label: label) : null;
}

GeoTarget? parseGeoLink(String raw) {
  final text = Uri.decodeFull(raw.trim()).replaceAll('+', ' ');
  final lower = text.toLowerCase();

  if (lower.startsWith('geo:')) {
    final body = text.substring(4);
    final qi = body.indexOf('?');
    final path = qi < 0 ? body : body.substring(0, qi);
    final query = qi < 0 ? '' : body.substring(qi + 1);
    final q = RegExp(r'(?:^|&)q=([^&]*)').firstMatch(query)?.group(1);
    if (q != null && q.isNotEmpty) {
      final label = RegExp(r'\(([^)]*)\)').firstMatch(q)?.group(1);
      final fromQ = _fromLatLonText(q.replaceAll(RegExp(r'\([^)]*\)'), ''), label: label);
      if (fromQ != null) return fromQ;
      final fromPath = _fromLatLonText(path);
      if (fromPath != null) return GeoTarget(lat: fromPath.lat, lon: fromPath.lon, label: q);
      return GeoTarget(query: q.trim());
    }
    return _fromLatLonText(path);
  }

  if (lower.startsWith('google.navigation:')) {
    final q = RegExp(r'q=([^&]*)').firstMatch(text)?.group(1) ?? '';
    return _fromLatLonText(q) ?? (q.isEmpty ? null : GeoTarget(query: q));
  }

  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  if (host.contains('yandex')) {
    for (final key in ['pt', 'whatshere[point]', 'll']) {
      final v = uri.queryParameters[key];
      if (v == null) continue;
      final m = _pair.firstMatch(v);
      if (m != null) {
        final lo = double.parse(m.group(1)!), la = double.parse(m.group(2)!);
        if (_valid(la, lo)) return GeoTarget(lat: la, lon: lo);
      }
    }
    final t = uri.queryParameters['text'];
    return t == null ? null : GeoTarget(query: t);
  }
  if (host.contains('google')) {
    for (final key in ['q', 'query', 'daddr', 'destination', 'll']) {
      final v = uri.queryParameters[key];
      if (v == null) continue;
      final g = _fromLatLonText(v);
      if (g != null) return g;
    }
    final at = RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(uri.path);
    if (at != null) {
      final la = double.parse(at.group(1)!), lo = double.parse(at.group(2)!);
      if (_valid(la, lo)) return GeoTarget(lat: la, lon: lo);
    }
    final q = uri.queryParameters['q'] ?? uri.queryParameters['query'];
    if (q != null) return GeoTarget(query: q);
  }
  return null;
}
