import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'video_controls.dart';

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
  VideoPlayerController? _controller;
  VideoPlayerController? _openingController;
  bool _reportedError = false;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HlsPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.proxyUrl != widget.proxyUrl) {
      _load();
    } else if (oldWidget.resumeRequestId != widget.resumeRequestId) {
      _seekToResumePosition();
    }
  }

  @override
  void dispose() {
    _loadSeq++;
    final openingController = _openingController;
    _openingController = null;
    openingController?.removeListener(_handleControllerChanged);
    if (openingController != null) {
      unawaited(openingController.pause());
      unawaited(openingController.dispose());
    }
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_handleControllerChanged);
    if (controller != null) {
      unawaited(controller.pause());
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  Future<void> _load() async {
    final loadSeq = ++_loadSeq;
    final previous = _controller;
    _controller = null;
    previous?.removeListener(_handleControllerChanged);
    final openingController = _openingController;
    _openingController = null;
    openingController?.removeListener(_handleControllerChanged);
    if (openingController != null && openingController != previous) {
      await openingController.pause();
      await openingController.dispose();
    }
    if (previous != null) {
      await previous.pause();
      await previous.dispose();
    }
    if (!mounted || loadSeq != _loadSeq) return;

    setState(() {
      _controller = null;
      _reportedError = false;
    });

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.proxyUrl),
      formatHint: VideoFormat.hls,
      httpHeaders: const {'Accept': 'application/vnd.apple.mpegurl,*/*'},
    )..addListener(_handleControllerChanged);
    _openingController = controller;

    try {
      await controller.initialize();
      if (!mounted || loadSeq != _loadSeq) {
        await _disposeStaleController(controller);
        return;
      }
      await controller.setPlaybackSpeed(widget.playbackSpeed);
      if (!mounted || loadSeq != _loadSeq) {
        await _disposeStaleController(controller);
        return;
      }
      await controller.play();
      await WakelockPlus.enable();
      if (mounted && loadSeq == _loadSeq) {
        if (_openingController == controller) _openingController = null;
        setState(() => _controller = controller);
      } else {
        await _disposeStaleController(controller);
      }
    } catch (error) {
      await _disposeStaleController(controller);
      if (mounted && loadSeq == _loadSeq) {
        _reportError(error);
      }
    }
  }

  Future<void> _disposeStaleController(VideoPlayerController controller) async {
    if (_openingController == controller) _openingController = null;
    controller.removeListener(_handleControllerChanged);
    await controller.pause();
    await controller.dispose();
  }

  void _handleControllerChanged() {
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    widget.onProgressChanged?.call(value.position, value.duration);
    if (!value.hasError) return;
    _reportError(value.errorDescription ?? 'Video playback failed');
  }

  Future<void> _seekToResumePosition() async {
    final controller = _controller;
    final resumePosition = widget.resumePosition;
    if (controller == null ||
        resumePosition == null ||
        resumePosition <= Duration.zero) {
      return;
    }
    await controller.seekTo(resumePosition);
  }

  void _reportError(Object error) {
    if (_reportedError) return;
    _reportedError = true;
    widget.onError(error);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    final aspectRatio = controller.value.aspectRatio == 0
        ? 16 / 9
        : controller.value.aspectRatio;
    final video = AspectRatio(
      aspectRatio: aspectRatio,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          VideoPlayer(controller),
          VideoControls(
            controller: controller,
            isFullscreen: widget.isFullscreen,
            onFullscreen: widget.onFullscreen,
            playbackSpeed: widget.playbackSpeed,
            onPlaybackSpeedChanged: widget.onPlaybackSpeedChanged,
          ),
        ],
      ),
    );
    return Center(child: video);
  }
}
