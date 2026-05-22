import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppCacheInfo {
  const AppCacheInfo({required this.bytes, required this.playbackRecordCount});

  final int bytes;
  final int playbackRecordCount;
}

class AppCacheService {
  static const _videoProgressPrefix = 'ghs.videoProgress.';

  Future<AppCacheInfo> inspect() async {
    final prefs = await SharedPreferences.getInstance();
    final playbackKeys = _playbackKeys(prefs);
    var bytes = playbackKeys.fold<int>(
      0,
      (sum, key) => sum + key.length + (prefs.getString(key)?.length ?? 0),
    );
    bytes += await _tempBytes();
    return AppCacheInfo(bytes: bytes, playbackRecordCount: playbackKeys.length);
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in _playbackKeys(prefs)) {
      await prefs.remove(key);
    }
    await _clearTemporaryDirectory();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  static bool isVideoProgressKey(String key) {
    return key.startsWith(_videoProgressPrefix);
  }

  static String videoProgressPrefix() => _videoProgressPrefix;

  List<String> _playbackKeys(SharedPreferences prefs) {
    return prefs.getKeys().where(isVideoProgressKey).toList(growable: false);
  }

  Future<int> _tempBytes() async {
    try {
      final directory = await getTemporaryDirectory();
      return _directoryBytes(directory);
    } catch (_) {
      return 0;
    }
  }

  Future<int> _directoryBytes(Directory directory) async {
    if (!await directory.exists()) return 0;
    var total = 0;
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {
          // Ignore files that disappear while calculating cache size.
        }
      }
    }
    return total;
  }

  Future<void> _clearTemporaryDirectory() async {
    try {
      final directory = await getTemporaryDirectory();
      if (!await directory.exists()) return;
      await for (final entity in directory.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {
          // Some platform-owned cache files can be locked; leave them alone.
        }
      }
    } catch (_) {
      // Cache cleanup is best-effort across platforms.
    }
  }
}
