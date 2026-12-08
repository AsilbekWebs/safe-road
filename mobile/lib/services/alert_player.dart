import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Ogohlantirish: tebranish, tovush va (qurilmada o'zbek ovozi bo'lsa) matnni o'qib berish.
class AlertPlayer {
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _clip = AudioPlayer();
  bool _voice = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  /// Ovozli xabarlar navbati: biri tugamay turib keyingisi boshlanmaydi
  /// (masalan, "Yuz metrdan keyin radar", keyin "Tezlikni pasaytiring").
  final List<String> _queue = [];
  bool _playing = false;
  DateTime _startedAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get hasVoice => _voice;

  Future<void> init() async {
    // Ovozli xabar navigatsiya ovozi sifatida chalinadi: musiqa yoki navigator ovozi
    // vaqtincha pasayadi, telefon "jim" rejimida bo'lsa ham eshitiladi (media ovozi balandligida).
    _clip.onPlayerComplete.listen((_) => _next());
    try {
      await _clip.setReleaseMode(ReleaseMode.stop);
      await _clip.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: false,
          stayAwake: false,
          contentType: AndroidContentType.speech,
          usageType: AndroidUsageType.assistanceNavigationGuidance,
          audioFocus: AndroidAudioFocus.gainTransientMayDuck,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: const {AVAudioSessionOptions.duckOthers},
        ),
      ));
    } catch (e) {
      debugPrint('SR audio context error: $e');
    }
    try {
      final available = await _tts.isLanguageAvailable('uz-UZ');
      if (available == true) {
        await _tts.setLanguage('uz-UZ');
        await _tts.setSpeechRate(0.5);
        _voice = true;
      }
    } catch (_) {
      _voice = false;
    }
  }

  /// Bir xil ogohlantirish 3 soniyada bir martadan ko'p takrorlanmaydi.
  Future<void> alert(String text, {bool critical = false, bool force = false}) async {
    final now = DateTime.now();
    if (!force && now.difference(_last) < const Duration(seconds: 3)) return;
    _last = now;
    await HapticFeedback.heavyImpact();
    await SystemSound.play(SystemSoundType.alert);
    if (critical) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await HapticFeedback.heavyImpact();
    }
    if (_voice) {
      try {
        await _tts.speak(text);
      } catch (_) {}
    }
  }

  /// Oldindan yozilgan o'zbekcha ovozli xabar: assets/voice/<name>.mp3
  /// (radar, camera, radar100, camera100, slowdown, passed). Qurilmada o'zbek TTS bo'lmasa ham ishlaydi.
  /// Yozuvni ijro etib bo'lmasa, oddiy ogohlantirish [fallbackText] bilan chalinadi.
  Future<void> voice(String name, {String fallbackText = '', bool critical = false}) async {
    _last = DateTime.now();
    await HapticFeedback.heavyImpact();
    if (critical) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await HapticFeedback.heavyImpact();
    }
    // Yozuvlar 2 soniyadan qisqa: "tugadi" hodisasi kelmay qolsa, navbat qotib qolmasin.
    if (_playing && DateTime.now().difference(_startedAt) > const Duration(seconds: 5)) _playing = false;
    if (_queue.contains(name)) return;
    if (_queue.length >= 3) _queue.removeAt(0);
    _queue.add(name);
    if (!_playing) await _next(fallbackText: fallbackText, critical: critical);
  }

  Future<void> _next({String fallbackText = '', bool critical = false}) async {
    if (_queue.isEmpty) {
      _playing = false;
      return;
    }
    final name = _queue.removeAt(0);
    _playing = true;
    _startedAt = DateTime.now();
    try {
      await _clip.stop();
      await _clip.play(AssetSource('voice/$name.mp3'), volume: 1.0);
      debugPrint('SR voice $name ok');
    } catch (e) {
      debugPrint('SR voice $name error: $e');
      _playing = false;
      await alert(fallbackText, critical: critical, force: true);
      await _next();
    }
  }

  /// Matnni o'qib berish (qurilmada o'zbek ovozi bo'lsa).
  Future<void> speak(String text) async {
    if (!_voice) return;
    try {
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> tick() async {
    await HapticFeedback.mediumImpact();
    await SystemSound.play(SystemSoundType.click);
  }

  void dispose() {
    _tts.stop();
    _clip.dispose();
  }
}
