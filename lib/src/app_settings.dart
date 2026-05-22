import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  const AppSettings({
    required this.serverUrl,
    required this.websocketUrl,
    required this.requestTimeoutSeconds,
    required this.comicImageTimeoutSeconds,
  });

  static const defaultServerUrl = 'http://192.168.31.154:4000';
  static const defaultWebsocketUrl = 'ws://192.168.31.154:4001';
  static const defaultRequestTimeoutSeconds = 60;
  static const defaultComicImageTimeoutSeconds = 5;

  final String serverUrl;
  final String websocketUrl;
  final int requestTimeoutSeconds;
  final int comicImageTimeoutSeconds;

  Duration get requestTimeout => Duration(seconds: requestTimeoutSeconds);
  Duration get comicImageTimeout => Duration(seconds: comicImageTimeoutSeconds);

  AppSettings copyWith({
    String? serverUrl,
    String? websocketUrl,
    int? requestTimeoutSeconds,
    int? comicImageTimeoutSeconds,
  }) {
    return AppSettings(
      serverUrl: serverUrl ?? this.serverUrl,
      websocketUrl: websocketUrl ?? this.websocketUrl,
      requestTimeoutSeconds:
          requestTimeoutSeconds ?? this.requestTimeoutSeconds,
      comicImageTimeoutSeconds:
          comicImageTimeoutSeconds ?? this.comicImageTimeoutSeconds,
    );
  }

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      serverUrl:
          prefs.getString(_serverUrlKey)?.trim().nonEmpty ?? defaultServerUrl,
      websocketUrl:
          prefs.getString(_websocketUrlKey)?.trim().nonEmpty ??
          defaultWebsocketUrl,
      requestTimeoutSeconds: _clampTimeout(
        prefs.getInt(_requestTimeoutKey) ?? defaultRequestTimeoutSeconds,
      ),
      comicImageTimeoutSeconds: _clampComicImageTimeout(
        prefs.getInt(_comicImageTimeoutKey) ?? defaultComicImageTimeoutSeconds,
      ),
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverUrlKey, serverUrl);
    await prefs.setString(_websocketUrlKey, websocketUrl);
    await prefs.setInt(_requestTimeoutKey, requestTimeoutSeconds);
    await prefs.setInt(_comicImageTimeoutKey, comicImageTimeoutSeconds);
  }

  static int _clampTimeout(int value) => value.clamp(5, 180);
  static int _clampComicImageTimeout(int value) => value.clamp(3, 120);

  static const _serverUrlKey = 'ghs.serverUrl';
  static const _websocketUrlKey = 'ghs.websocketUrl';
  static const _requestTimeoutKey = 'ghs.requestTimeoutSeconds';
  static const _comicImageTimeoutKey = 'ghs.comicImageTimeoutSeconds';
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}
