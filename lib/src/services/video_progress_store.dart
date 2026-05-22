import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_cache_service.dart';

class VideoProgress {
  const VideoProgress({
    required this.position,
    required this.duration,
    required this.updatedAt,
  });

  final Duration position;
  final Duration duration;
  final DateTime updatedAt;

  bool get canResume {
    if (position.inSeconds < 8) return false;
    if (duration == Duration.zero) return true;
    return duration - position > const Duration(seconds: 8);
  }

  Map<String, Object> toJson() {
    return {
      'positionMs': position.inMilliseconds,
      'durationMs': duration.inMilliseconds,
      'updatedAt': updatedAt.millisecondsSinceEpoch,
    };
  }

  static VideoProgress? fromJson(Object? value) {
    if (value is! String || value.isEmpty) return null;
    try {
      final json = Map<String, Object?>.from(jsonDecode(value) as Map);
      return VideoProgress(
        position: Duration(milliseconds: (json['positionMs'] as num).round()),
        duration: Duration(
          milliseconds: (json['durationMs'] as num?)?.round() ?? 0,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (json['updatedAt'] as num?)?.round() ?? 0,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}

class VideoProgressStore {
  const VideoProgressStore();

  Future<VideoProgress?> read(String url) async {
    if (url.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final progress = VideoProgress.fromJson(prefs.getString(_key(url)));
    return progress?.canResume == true ? progress : null;
  }

  Future<void> save({
    required String url,
    required Duration position,
    required Duration duration,
  }) async {
    if (url.isEmpty || position.inSeconds < 3) return;
    if (duration != Duration.zero &&
        duration - position <= const Duration(seconds: 4)) {
      await clear(url);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(url),
      jsonEncode(
        VideoProgress(
          position: position,
          duration: duration,
          updatedAt: DateTime.now(),
        ).toJson(),
      ),
    );
  }

  Future<void> clear(String url) async {
    if (url.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(url));
  }

  static String _key(String url) {
    return '${AppCacheService.videoProgressPrefix()}${_stableHash(url)}';
  }

  static String _stableHash(String input) {
    var hash = 0xcbf29ce484222325;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0x1fffffffffffff;
    }
    return hash.toRadixString(16);
  }
}
