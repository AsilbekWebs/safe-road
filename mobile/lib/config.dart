/// Backend manzili.
///
/// Android emulyatorda kompyuterdagi Django serverga `10.0.2.2` orqali ulaniladi.
/// Haqiqiy telefonda kompyuterning lokal IP manzilini yoki server domenini bering:
///   flutter run --dart-define=API_URL=http://192.168.1.10:8000/api
const String apiBaseUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8000/api',
);

/// Xavfli zonalar shu radiusda yuklanadi (m) va shuncha yurilgach yangilanadi.
const double zoneFetchRadiusM = 5000;
const double zoneRefetchDistanceM = 2000;

/// SOS ortga sanash davomiyligi, soniya.
const int sosCountdownSeconds = 20;
