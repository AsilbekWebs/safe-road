// OpenStreetMap teglari bo'yicha yo'l haqida ma'lumot: qoplama, turi, tezlik cheklovi.
import 'physics.dart';

enum SurfaceKind { paved, gravel, dirt, unknown }

const _pavedSurfaces = {
  'asphalt', 'paved', 'concrete', 'concrete:plates', 'concrete:lanes', 'chipseal', 'paving_stones', 'sett', 'metal',
};
const _gravelSurfaces = {
  'gravel', 'fine_gravel', 'compacted', 'pebblestone', 'cobblestone', 'unhewn_cobblestone', 'rock',
};
const _dirtSurfaces = {'unpaved', 'dirt', 'ground', 'earth', 'sand', 'mud', 'grass', 'soil', 'clay'};
const _majorRoads = {
  'motorway', 'trunk', 'primary', 'secondary', 'tertiary',
  'motorway_link', 'trunk_link', 'primary_link', 'secondary_link', 'tertiary_link',
};

SurfaceKind surfaceKindOf(Map<String, String> tags) {
  final s = tags['surface'];
  if (s != null) {
    if (_pavedSurfaces.contains(s)) return SurfaceKind.paved;
    if (_gravelSurfaces.contains(s)) return SurfaceKind.gravel;
    if (_dirtSurfaces.contains(s)) return SurfaceKind.dirt;
  }
  final hw = tags['highway'] ?? '';
  if (hw == 'track') {
    final tt = tags['tracktype'];
    if (tt == 'grade1') return SurfaceKind.paved;
    if (tt == 'grade2') return SurfaceKind.gravel;
    return SurfaceKind.dirt;
  }
  if (_majorRoads.contains(hw)) return SurfaceKind.paved;
  return SurfaceKind.unknown;
}

String surfaceLabel(SurfaceKind k, Map<String, String> tags) {
  switch (k) {
    case SurfaceKind.paved:
      final s = tags['surface'] ?? '';
      if (s.startsWith('concrete')) return 'Beton';
      if (s == 'paving_stones' || s == 'sett') return 'Tosh plitka';
      return 'Asfalt';
    case SurfaceKind.gravel:
      return "Shag'al";
    case SurfaceKind.dirt:
      return "Tuproq yo'l";
    case SurfaceKind.unknown:
      return 'Asfalt';
  }
}

String roadTypeLabel(String highway) {
  switch (highway) {
    case 'motorway':
      return 'Avtomagistral';
    case 'trunk':
      return "Magistral yo'l";
    case 'primary':
      return "Asosiy yo'l";
    case 'secondary':
      return "Viloyat yo'li";
    case 'tertiary':
      return "Tuman yo'li";
    case 'unclassified':
      return "Qishloq yo'li";
    case 'residential':
    case 'living_street':
      return "Ko'cha";
    case 'track':
      return "Dala yo'li";
    default:
      return highway.endsWith('_link') ? "Ulanish yo'li" : "Yo'l";
  }
}

/// "70", "70 km/h" → 70; "60 mph" → 97; boshqasi → null.
int? parseMaxSpeed(String? v) {
  if (v == null) return null;
  final m = RegExp(r'^\s*(\d{2,3})\s*(mph)?').firstMatch(v);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return m.group(2) != null ? (n * 1.609).round() : n;
}

/// Yo'l qoplamasi va ob-havo holatiga ([weatherSurfaceId]: dry/wet/snow/ice) qarab ishqalanish koeffitsienti.
Surface effectiveSurface(SurfaceKind kind, String weatherSurfaceId) {
  const table = <SurfaceKind, List<double>>{
    SurfaceKind.paved: [0.70, 0.45, 0.25, 0.10],
    SurfaceKind.unknown: [0.70, 0.45, 0.25, 0.10],
    SurfaceKind.gravel: [0.50, 0.40, 0.22, 0.10],
    SurfaceKind.dirt: [0.45, 0.30, 0.20, 0.10],
  };
  const ids = ['dry', 'wet', 'snow', 'ice'];
  final w = ids.indexOf(weatherSurfaceId);
  final wi = w < 0 ? 0 : w;
  final mu = table[kind]![wi];
  final base = surfaceById(ids[wi]);
  if (kind == SurfaceKind.paved || kind == SurfaceKind.unknown) return base;
  final name = kind == SurfaceKind.gravel ? "Shag'al" : "Tuproq yo'l";
  final state = const ['quruq', "ho'l", 'qorli', 'muzlagan'][wi];
  return Surface('${kind.name}_${ids[wi]}', '$name ($state)', mu);
}
