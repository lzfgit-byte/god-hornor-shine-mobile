// ignore_for_file: avoid_web_libraries_in_flutter

// ignore: deprecated_member_use
import 'dart:html' as html;
// ignore: deprecated_member_use
import 'dart:js' as js;
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';

class HlsPlayer extends StatefulWidget {
  const HlsPlayer({
    super.key,
    required this.sourceUrl,
    required this.proxyUrl,
    required this.isFullscreen,
    required this.onFullscreen,
    required this.onError,
    required this.playbackSpeed,
    required this.onPlaybackSpeedChanged,
    this.resumePosition,
    this.resumeRequestId = 0,
    this.onProgressChanged,
  });

  final String sourceUrl;
  final String proxyUrl;
  final bool isFullscreen;
  final VoidCallback onFullscreen;
  final ValueChanged<Object> onError;
  final double playbackSpeed;
  final ValueChanged<double> onPlaybackSpeedChanged;
  final Duration? resumePosition;
  final int resumeRequestId;
  final void Function(Duration position, Duration duration)? onProgressChanged;

  @override
  State<HlsPlayer> createState() => _HlsPlayerState();
}

class _HlsPlayerState extends State<HlsPlayer> {
  late final String _viewType;
  late final html.VideoElement _video;

  @override
  void initState() {
    super.initState();
    _viewType = 'ghs-hls-player-${DateTime.now().microsecondsSinceEpoch}';
    _video = html.VideoElement()
      ..controls = true
      ..autoplay = true
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = 'black'
      ..style.objectFit = 'contain';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => _video);
    _load();
  }

  @override
  void didUpdateWidget(covariant HlsPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceUrl != widget.sourceUrl ||
        oldWidget.proxyUrl != widget.proxyUrl) {
      _load();
    }
  }

  @override
  void dispose() {
    js.context.callMethod('ghsDisposeHls', [_video]);
    _video.pause();
    _video.removeAttribute('src');
    _video.load();
    super.dispose();
  }

  void _load() {
    js.context.callMethod('ghsPlayHls', [
      _video,
      widget.sourceUrl,
      widget.proxyUrl,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    _video.style.objectFit = 'contain';
    return HtmlElementView(viewType: _viewType);
  }
}
