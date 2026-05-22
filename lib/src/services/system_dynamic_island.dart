import 'package:live_activities/live_activities.dart';

import 'ws_message_service.dart';

class SystemDynamicIsland {
  static final LiveActivities _liveActivities = LiveActivities();
  static bool? _supported;
  static bool _initialized = false;
  static const _activityId = 'ghs_ws_message';
  static const _activityTag = 'ghs_ws';

  static Future<bool> get isSupported async {
    final cached = _supported;
    if (cached != null) return cached;
    try {
      _supported =
          await _liveActivities.areActivitiesSupported() &&
          await _liveActivities.areActivitiesEnabled();
    } catch (_) {
      _supported = false;
    }
    return _supported!;
  }

  static Future<bool> show(WsMessage message) async {
    if (!await isSupported) return false;
    try {
      await _init();
      await _liveActivities.createOrUpdateActivity(
        _activityId,
        {
          'text': _textFor(message),
          'type': message.type ?? '',
          'category': message.category,
        },
        activityTag: _activityTag,
        removeWhenAppIsKilled: true,
        iOSEnableRemoteUpdates: false,
        staleIn: const Duration(minutes: 1),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _init() async {
    if (_initialized) return;
    await _liveActivities.init(
      appGroupId: 'group.ghs_m.live_activities',
      requestAndroidNotificationPermission: false,
    );
    _initialized = true;
  }

  static String _textFor(WsMessage message) {
    final msg = message.message?.trim();
    if (msg != null && msg.isNotEmpty) return msg;
    final title = message.title?.trim();
    if (title != null && title.isNotEmpty) return title;
    final percentage = message.percentage;
    if (percentage != null) {
      return '${percentage.clamp(0, 100).toStringAsFixed(0)}%';
    }
    return message.displayMessage;
  }
}
