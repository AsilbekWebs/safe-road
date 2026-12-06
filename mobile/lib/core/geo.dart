// GPS izidan joriy burilish radiusini taxminiy aniqlash.
import 'dart:math' as math;

class _Pt {
  const _Pt(this.x, this.y);
  final double x;
  final double y;
}

class _Raw {
  const _Raw(this.r, this.left);
  final double r;
  final bool left;
}

/// Oxirgi ~40 m yo'ldagi uch nuqta (boshi, o'rtasi, oxiri) orqali o'tuvchi aylana radiusi.
///
/// GPS shovqini yolg'on ogohlantirish bermasligi uchun burilish ketma-ket ikki o'lchovda
/// bir tomonga bo'lsagina tasdiqlanadi va ikkalasidan kattarog'i (yumshoqrog'i) olinadi.
/// Prototipdagi (index.html) algoritm bilan bir xil.
class CurvatureEstimator {
  final List<_Pt> _pts = [];
  double? _lat0;
  double? _lon0;
  int _version = 0;
  int _evaluatedVersion = -1;
  _Raw? _prev;
  double? _confirmed;

  void reset() {
    _pts.clear();
    _lat0 = null;
    _lon0 = null;
    _version = 0;
    _evaluatedVersion = -1;
    _prev = null;
    _confirmed = null;
  }

  void add(double lat, double lon) {
    _lat0 ??= lat;
    _lon0 ??= lon;
    final x = (lon - _lon0!) * 111320 * math.cos(_lat0! * math.pi / 180);
    final y = -(lat - _lat0!) * 110540;
    if (_pts.isEmpty || _dist(_pts.last, _Pt(x, y)) >= 3) {
      _pts.add(_Pt(x, y));
      _version++;
      if (_pts.length > 300) _pts.removeAt(0);
    }
  }

  /// Tasdiqlangan radius (m) yoki null (to'g'ri yo'l / ma'lumot yetarli emas).
  double? radius() {
    if (_version == _evaluatedVersion) return _confirmed;
    _evaluatedVersion = _version;
    final raw = _rawRadius();
    final prev = _prev;
    _prev = raw;
    _confirmed = (raw == null || prev == null || raw.left != prev.left) ? null : math.max(raw.r, prev.r);
    return _confirmed;
  }

  _Raw? _rawRadius() {
    if (_pts.length < 3) return null;
    final cum = <double>[0];
    var i = _pts.length - 1;
    var s = 0.0;
    while (i > 0 && s < 40) {
      s += _dist(_pts[i], _pts[i - 1]);
      i--;
      cum.add(s);
    }
    if (s < 25) return null;
    final n = _pts.length - 1;
    final a = _pts[i], b = _pts[n];
    var k = 0;
    while (k < cum.length - 1 && cum[k] < s / 2) {
      k++;
    }
    final m = _pts[n - k];
    if (identical(m, a) || identical(m, b)) return null;
    final ab = _dist(a, b), am = _dist(a, m), mb = _dist(m, b);
    final cross = (m.x - a.x) * (b.y - a.y) - (b.x - a.x) * (m.y - a.y);
    if (cross.abs() < 1e-6) return null;
    final r = ab * am * mb / (2 * cross.abs());
    return r > 400 ? null : _Raw(r, cross > 0);
  }

  static double _dist(_Pt p, _Pt q) {
    final dx = p.x - q.x, dy = p.y - q.y;
    return math.sqrt(dx * dx + dy * dy);
  }
}
