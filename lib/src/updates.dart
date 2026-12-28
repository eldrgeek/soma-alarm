import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Looks for a newer Pulse among this repository's GitHub releases.
///
/// The app only looks. The browser downloads the APK and Android asks before
/// installing it, and refuses one that is not signed with the same key.
class Updates {
  const Updates();

  static const _channel = MethodChannel('org.esr.sidekick/open');
  static final _latest = Uri.https(
    'api.github.com',
    '/repos/eldrgeek/soma-alarm/releases/latest',
  );

  Future<String?> installedVersion() =>
      _channel.invokeMethod<String>('version');

  /// The version to update to, or null if this one is current. Throws if the
  /// check could not be made.
  Future<String?> available() async {
    final installed = await installedVersion();
    if (installed == null) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(_latest);
      request.headers.set(HttpHeaders.userAgentHeader, 'pulse-app');
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      // No release has been published yet.
      if (response.statusCode == HttpStatus.notFound) return null;
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('GitHub answered ${response.statusCode}');
      }
      final body = await response.transform(utf8.decoder).join();
      final tag = (jsonDecode(body) as Map<String, dynamic>)['tag_name'];
      final version = (tag as String).replaceFirst('v', '');
      return isNewer(version, installed) ? version : null;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> download() async =>
      await _channel.invokeMethod<bool>('update') ?? false;

  /// Compares versions such as 1.10.0 and 1.9.2 number by number.
  static bool isNewer(String candidate, String installed) {
    List<int> parts(String v) => [
      for (final p in v.split('.')) int.tryParse(p) ?? 0,
    ];
    final a = parts(candidate), b = parts(installed);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }
}
