import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../services/drive_monitor.dart';
import '../services/nav_state.dart';
import '../services/weather_service.dart';

// Firebase sozlamalari yig'ish paytida google-services.json dan olinadi (GitHub maxfiy o'zgaruvchisi).
const _fbApiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _fbAppId = String.fromEnvironment('FIREBASE_APP_ID');
const _fbSender = String.fromEnvironment('FIREBASE_SENDER_ID');
const _fbProject = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _fbBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');

bool get aiEnabled => _fbApiKey.isNotEmpty && _fbAppId.isNotEmpty && _fbProject.isNotEmpty;

bool _firebaseReady = false;

Future<void> initAi() async {
  if (!aiEnabled || _firebaseReady) return;
  try {
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: _fbApiKey,
        appId: _fbAppId,
        messagingSenderId: _fbSender,
        projectId: _fbProject,
        storageBucket: _fbBucket.isEmpty ? null : _fbBucket,
      ),
    );
    _firebaseReady = true;
  } catch (e) {
    debugPrint('SR firebase error: $e');
  }
}

class ChatMessage {
  const ChatMessage(this.fromUser, this.text);
  final bool fromUser;
  final String text;
}

const _system = '''
Sen «Safe Road» ilovasidagi haydovchi yordamchisisan (AI agent). Foydalanuvchi — O'zbekistondagi haydovchi.
Qoidalar:
- O'zbek tilida, lotin yozuvida, juda qisqa javob ber (1–2 jumla): haydovchi yo'lda, uni chalg'itma.
- Joy, zapravka, manzil so'ralsa — search_places ni chaqir. Yandex qidiruvida ruscha so'zlar yaxshi ishlaydi:
  benzin zapravka → "АЗС", propan → "пропан АГЗС", metan → "метан АГНКС", elektr zaryad → "электрозаправка",
  avtoservis → "автосервис", avtoyuvish → "автомойка", dorixona → "аптека", shifoxona → "больница".
  Aniq manzil yoki joy nomi bo'lsa, o'zini qidir.
- "Olib bor", "yo'l ko'rsat" desa: kerak bo'lsa qidirib, eng mos (odatda eng yaqin) natijani navigate_to_result bilan tanla,
  vaqt va masofani ayt, keyin start_navigation ni chaqir.
- Yo'lda ketayotganda zapravka so'ralsa — along_route=true bilan qidir.
- Holat, tezlik, radar, yo'l sharoiti, ob-havo so'ralsa — get_driving_status.
- Yo'lda chuqur, buzilgan svetofor va h.k. haqida aytsa — mark_hazard.
- Xavfsizlik: tezlikni oshirishga, radarni chetlab o'tishga, qoidabuzarlikka yordam berma. Charchoq sezsa, dam olishni maslahat ber.
''';

/// Sun'iy intellekt yordamchisi (Gemini, Firebase AI Logic orqali, server kerak emas).
/// Ilovaning o'z funksiyalarini chaqiradi: qidiruv, marshrut, navigatsiya, holat, xavfli joy.
class Assistant extends ChangeNotifier {
  Assistant({required this.monitor, required this.nav, required this.weather});

  final DriveMonitor monitor;
  final NavState nav;
  final WeatherService weather;

  /// Navigatsiyani UI orqali boshlash/to'xtatish (safar, ekran, zarba datchigi bilan birga).
  Future<void> Function()? onStartNavigation;
  Future<void> Function()? onStopNavigation;

  final List<ChatMessage> messages = [];
  bool busy = false;
  ChatSession? _chat;
  String? _modelName;

  static const _modelCandidates = ['gemini-3.6-flash', 'gemini-3.5-flash', 'gemini-3-flash', 'gemini-2.5-flash'];

  static final _functions = [
    FunctionDeclaration(
      'search_places',
      "Yandex xaritasida joy yoki tashkilot qidirish (zapravka, manzil, kafe...). Natijalar xaritada ko'rsatiladi.",
      parameters: {
        'query': Schema.string(description: 'Qidiruv matni (toifalar uchun ruscha nom yaxshi ishlaydi)'),
        'along_route': Schema.boolean(description: "Joriy marshrut bo'ylab qidirish"),
      },
      optionalParameters: ['along_route'],
    ),
    FunctionDeclaration(
      'navigate_to_result',
      "Oxirgi qidiruv natijasidan birini manzil qilib, unga marshrut qurish.",
      parameters: {'index': Schema.integer(description: 'Natija raqami (0 dan)')},
    ),
    FunctionDeclaration('start_navigation', "Qurilgan marshrut bo'yicha yo'l ko'rsatishni boshlash.", parameters: {}),
    FunctionDeclaration('stop_navigation', "Yo'l ko'rsatishni to'xtatish.", parameters: {}),
    FunctionDeclaration(
      'get_driving_status',
      "Joriy holat: tezlik, joy, yo'l sharoiti (ob-havo), eng yaqin radar, marshrut, safar ko'rsatkichlari.",
      parameters: {},
    ),
    FunctionDeclaration(
      'mark_hazard',
      'Joriy joyni xavfli joy deb belgilash.',
      parameters: {
        'type': Schema.enumString(
          enumValues: hazardTypes.keys.toList(),
          description: 'pothole — chuqur, traffic_light — svetofor ishlamaydi, sign — belgi yo\'q, lighting — yoritilmagan, other',
        ),
        'note': Schema.string(description: 'Qisqa izoh'),
      },
      optionalParameters: ['note'],
    ),
  ];

  GenerativeModel _model(String name) => FirebaseAI.googleAI().generativeModel(
        model: name,
        systemInstruction: Content.system(_system),
        tools: [Tool.functionDeclarations(_functions)],
      );

  void reset() {
    _chat = null;
    messages.clear();
    notifyListeners();
  }

  Future<String?> ask(String text) async {
    final t = text.trim();
    if (t.isEmpty || busy) return null;
    messages.add(ChatMessage(true, t));
    busy = true;
    notifyListeners();
    String reply;
    try {
      await initAi();
      reply = await _send(t);
    } catch (e) {
      debugPrint('SR ai error: $e');
      final s = '$e';
      reply = s.contains('App Check') || s.contains('403') || s.contains('PERMISSION_DENIED')
          ? "Sun'iy intellektga ruxsat berilmadi (Firebase App Check). Sozlamani tekshirish kerak."
          : "Kechirasiz, hozir javob bera olmadim. Internetni tekshiring.";
    }
    messages.add(ChatMessage(false, reply));
    busy = false;
    notifyListeners();
    return reply;
  }

  Future<String> _send(String text) async {
    final names = _modelName != null ? [_modelName!] : _modelCandidates;
    Object? last;
    for (final name in names) {
      try {
        _chat ??= _model(name).startChat();
        var res = await _chat!.sendMessage(Content.text('[${_context()}]\n$text'));
        _modelName = name;
        for (var step = 0; step < 6 && res.functionCalls.isNotEmpty; step++) {
          final out = <FunctionResponse>[];
          for (final call in res.functionCalls) {
            final result = await _run(call.name, call.args);
            debugPrint('SR ai tool ${call.name} ${call.args} -> $result');
            out.add(FunctionResponse(call.name, result));
          }
          res = await _chat!.sendMessage(Content.functionResponses(out));
        }
        final reply = res.text?.trim();
        return (reply == null || reply.isEmpty) ? 'Bajarildi.' : reply;
      } catch (e) {
        last = e;
        _chat = null;
        final s = '$e'.toLowerCase();
        final modelMissing = s.contains('not found') || s.contains('404') || s.contains('not supported');
        if (_modelName != null || !modelMissing) rethrow;
        debugPrint('SR ai model $name unavailable, trying next');
      }
    }
    throw last ?? StateError('Gemini modeli topilmadi');
  }

  String _context() {
    final p = monitor.position;
    final parts = <String>[
      'tezlik ${monitor.speedKmh.round()} km/soat',
      if (p != null) 'joy ${p.latitude.toStringAsFixed(4)},${p.longitude.toStringAsFixed(4)}',
      if (monitor.running) 'safar davom etmoqda',
      if (nav.navigating) 'navigatsiya yoqilgan',
      if (weather.current != null) "yo'l: ${weather.current!.label}",
    ];
    return 'Holat: ${parts.join(', ')}';
  }

  Future<Map<String, Object?>> _run(String name, Map<String, Object?> args) async {
    switch (name) {
      case 'search_places':
        final q = (args['query'] as String?) ?? '';
        await nav.search(q, alongRoute: args['along_route'] == true);
        return {
          'results': [
            for (var i = 0; i < nav.places.length && i < 6; i++)
              {
                'index': i,
                'name': nav.places[i].name,
                if (nav.places[i].address != null) 'address': nav.places[i].address,
                if (nav.places[i].category != null) 'category': nav.places[i].category,
                if (nav.places[i].distanceM != null) 'distance_km': (nav.places[i].distanceM! / 100).round() / 10,
                if (nav.places[i].hours != null) 'hours': nav.places[i].hours,
              },
          ],
          if (nav.searchError != null) 'error': nav.searchError,
        };
      case 'navigate_to_result':
        final i = (args['index'] as num?)?.toInt() ?? 0;
        if (i < 0 || i >= nav.places.length) return {'error': "Bunday natija yo'q"};
        nav.choosePlace(nav.places[i]);
        for (var k = 0; k < 50 && (nav.loadingRoute || (nav.routes.isEmpty && nav.routeError == null)); k++) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        final r = nav.route;
        if (r == null) return {'error': nav.routeError ?? 'Marshrut topilmadi'};
        return {
          'destination': nav.destination?.label,
          'time_min': (r.bestTimeS / 60).round(),
          'distance_km': (r.distanceM / 100).round() / 10,
          if (r.timeWithTrafficS != null) 'traffic_delay_min': ((r.timeWithTrafficS! - r.timeS) / 60).round(),
          'cameras_on_route': r.cameras.length,
        };
      case 'start_navigation':
        if (nav.route == null) return {'error': 'Avval marshrut quring'};
        await onStartNavigation?.call();
        return {'ok': true};
      case 'stop_navigation':
        await onStopNavigation?.call();
        return {'ok': true};
      case 'get_driving_status':
        final p = monitor.position;
        final g = nav.guide;
        return {
          'speed_kmh': monitor.speedKmh.round(),
          if (p != null) 'location': '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}',
          'trip_running': monitor.running,
          if (monitor.running) 'trip_km': (monitor.distanceM / 100).round() / 10,
          if (monitor.running) 'driving_score': monitor.score,
          if (weather.current != null) 'road_condition': weather.current!.label,
          if (weather.current?.warning != null) 'weather_warning': weather.current!.warning,
          if (monitor.nearestRadarM != null) 'nearest_camera_m': monitor.nearestRadarM!.round(),
          if (monitor.radarKind != null) 'camera_ahead': '${monitor.radarKind} ${monitor.radarDistance?.round()} m',
          if (monitor.routeSpeedLimitKmh != null) 'speed_limit_kmh': monitor.routeSpeedLimitKmh!.round(),
          if (g != null) 'remaining_km': (g.remainingM / 100).round() / 10,
          if (g != null) 'remaining_min': (g.remainingS / 60).round(),
          if (g?.next != null) 'next_maneuver': g!.next!.text,
          'alert': monitor.title,
        };
      case 'mark_hazard':
        final p = monitor.position;
        if (p == null) return {'error': 'Joylashuv aniqlanmagan'};
        await monitor.addHazard(HazardMark(
          lat: p.latitude,
          lon: p.longitude,
          type: (args['type'] as String?) ?? 'other',
          note: (args['note'] as String?) ?? '',
          at: DateTime.now(),
        ));
        return {'ok': true};
    }
    return {'error': "Noma'lum funksiya: $name"};
  }
}
