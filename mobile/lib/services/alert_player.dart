import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../core/curve_announcer.dart';

/// Ogohlantirish: o'zbekcha ovozli xabar (oldindan yozilgan bo'laklardan), tebranish, signal.
class AlertPlayer {
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _clip = AudioPlayer();
  bool _voice = false;
  bool enabled = true;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  /// assets/voice/ dagi mavjud bo'laklar.
  final Set<String> _clips = {};
  final List<Phrase> _pending = [];
  bool _busy = false;

  /// Oxirgi aytilgan xabar (ekranda ko'rsatish uchun).
  final ValueNotifier<String?> lastText = ValueNotifier(null);

  bool get hasVoice => _voice;
  Set<String> get clips => _clips;
  bool hasClips(List<String> ids) => ids.isNotEmpty && ids.every(_clips.contains);

  Future<void> init() async {
    // Navigatsiya ovozi sifatida: musiqa vaqtincha pasayadi, telefon jim rejimida ham eshitiladi.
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
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      for (final a in manifest.listAssets()) {
        if (a.startsWith('assets/voice/') && a.endsWith('.mp3')) {
          _clips.add(a.substring('assets/voice/'.length, a.length - 4));
        }
      }
      debugPrint('SR voice clips: ${_clips.length}');
    } catch (e) {
      debugPrint('SR asset manifest error: $e');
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

  /// Ovozli xabar. Bo'laklar yetishmasa — qurilmada o'zbek TTS bo'lsa matn o'qiladi,
  /// bo'lmasa signal va tebranish.
  Future<void> say(Phrase p) async {
    debugPrint('SR say $p');
    lastText.value = p.text;
    if (!enabled) return;
    _last = DateTime.now();
    await HapticFeedback.heavyImpact();
    if (p.critical) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await HapticFeedback.heavyImpact();
    }
    if (!hasClips(p.clips)) {
      if (_voice) {
        try {
          await _tts.speak(p.text);
        } catch (_) {}
      } else {
        await SystemSound.play(SystemSoundType.alert);
      }
      return;
    }
    if (p.critical) {
      _pending.insert(0, p);
    } else {
      if (_pending.length >= 2) _pending.removeAt(0);
      _pending.add(p);
    }
    if (!_busy) unawaited(_run());
  }

  Future<void> _run() async {
    _busy = true;
    try {
      while (_pending.isNotEmpty) {
        final p = _pending.removeAt(0);
        for (final id in p.clips) {
          await _playClip(id);
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _playClip(String id) async {
    final done = Completer<void>();
    final sub = _clip.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    try {
      await _clip.stop();
      await _clip.play(AssetSource('voice/$id.mp3'), volume: 1.0);
      await done.future.timeout(const Duration(seconds: 6), onTimeout: () {});
      debugPrint('SR voice $id ok');
    } catch (e) {
      debugPrint('SR voice $id error: $e');
    } finally {
      await sub.cancel();
    }
  }

  /// Bitta yozuv (masalan, "slowdown").
  Future<void> voice(String name, {String fallbackText = '', bool critical = false}) =>
      say(Phrase([name], fallbackText, critical: critical));

  /// Signal va tebranish; bir xil ogohlantirish 3 soniyada bir martadan ko'p emas.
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
