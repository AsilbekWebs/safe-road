import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Internet so'rovlari: avval telefonning o'z sertifikatlari bilan; eski Android'da yangi ildiz
/// sertifikati bo'lmasa (CERTIFICATE_VERIFY_FAILED), ilova ichidagi yangilangan to'plam bilan qayta.
class Net {
  static final http.Client _plain = http.Client();
  static http.Client? _bundled;
  static bool _bundleTried = false;
  static bool preferBundled = false;

  static Future<http.Client?> _bundle() async {
    if (_bundleTried) return _bundled;
    _bundleTried = true;
    try {
      final data = await rootBundle.load('assets/certs/cacert.pem');
      final ctx = SecurityContext(withTrustedRoots: false)..setTrustedCertificatesBytes(data.buffer.asUint8List());
      _bundled = IOClient(HttpClient(context: ctx)..connectionTimeout = const Duration(seconds: 20));
      debugPrint('SR net: sertifikatlar to\'plami yuklandi (${data.lengthInBytes} bayt)');
    } catch (e) {
      debugPrint('SR net: sertifikatlar to\'plami yo\'q: $e');
    }
    return _bundled;
  }

  static Future<http.Response> _run(Future<http.Response> Function(http.Client c) send) async {
    if (preferBundled) {
      final b = await _bundle();
      if (b != null) return send(b);
    }
    try {
      return await send(_plain);
    } on HandshakeException catch (e) {
      final b = await _bundle();
      if (b == null) rethrow;
      debugPrint('SR net: $e — ilova sertifikatlari bilan qayta');
      final res = await send(b);
      preferBundled = true;
      return res;
    }
  }

  static Future<http.Response> get(Uri uri, {Map<String, String>? headers, Duration timeout = const Duration(seconds: 15)}) =>
      _run((c) => c.get(uri, headers: headers).timeout(timeout));

  static Future<http.Response> post(Uri uri,
          {Map<String, String>? headers, Object? body, Duration timeout = const Duration(seconds: 30)}) =>
      _run((c) => c.post(uri, headers: headers, body: body).timeout(timeout));
}
