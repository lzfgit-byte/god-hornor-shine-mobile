import 'dart:async';

import 'package:flutter/material.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:video_player/video_player.dart';
import 'package:volume_controller/volume_controller.dart';

class VideoControls extends StatefulWidget {
  const VideoControls({
    super.key,
    required this.controller,
    required this.isFullscreen,
    required this.onFullscreen,
    required this.playbackSpeed,
    required this.onPlaybackSpeedChanged,
  });

  final VideoPlayerController controller;
  final bool isFullscreen;
  final VoidCallback onFullscreen;
  final double playbackSpeed;
  final ValueChanged<double> onPlaybackSpeedChanged;

  @override
  State<VideoControls> createState() => _VideoControlsState();
}

class _VideoControlsState extends State<VideoControls> {
  bool _showControls = true;
  String? _hint;
  Timer? _hideTimer;
  Timer? _hintTimer;
  bool _fastForwarding = false;
  bool _replaying = false;
  _VerticalAdjustKind? _adjustKind;
  double? _adjustValue;
  double? _dragStartBrightness;
  double? _dragStartVolume;
  double _dragStartDy = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onVideoChanged);
    widget.controller.setPlaybackSpeed(widget.playbackSpeed);
    _scheduleAutoHide();
  }

  @override
  void didUpdateWidget(covariant VideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onVideoChanged);
      widget.controller.addListener(_onVideoChanged);
      widget.controller.setPlaybackSpeed(widget.playbackSpeed);
      return;
    }
    if (!_fastForwarding && oldWidget.playbackSpeed != widget.playbackSpeed) {
      widget.controller.setPlaybackSpeed(widget.playbackSpeed);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _hintTimer?.cancel();
    widget.controller.removeListener(_onVideoChanged);
    ScreenBrightness.instance.resetApplicationScreenBrightness();
    super.dispose();
  }

  void _onVideoChanged() {
    if (!mounted) return;
    _replayIfEnded();
    setState(() {});
  }

  Future<void> _replayIfEnded() async {
    final value = widget.controller.value;
    if (_replaying || value.duration == Duration.zero) return;
    if (value.position + const Duration(milliseconds: 350) < value.duration) {
      return;
    }
    _replaying = true;
    await widget.controller.seekTo(Duration.zero);
    await widget.controller.play();
    _replaying = false;
  }

  void _toggleControls() {
    if (_showControls) {
      setState(() => _showControls = false);
      _hideTimer?.cancel();
    } else {
      _revealControls();
    }
  }

  void _revealControls() {
    setState(() => _showControls = true);
    _scheduleAutoHide();
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    if (!widget.controller.value.isPlaying) return;
    _hideTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _showControls = false);
    });
  }

  Future<void> _togglePlay() async {
    if (widget.controller.value.isPlaying) {
      await widget.controller.pause();
    } else {
      await widget.controller.play();
    }
    if (mounted) _revealControls();
  }

  Future<void> _togglePlayByDoubleTap() async {
    if (widget.controller.value.isPlaying) {
      await widget.controller.pause();
      _showHint('暂停');
    } else {
      await widget.controller.play();
      _showHint('播放');
    }
    if (mounted) {
      setState(() => _showControls = false);
      _scheduleAutoHide();
    }
  }

  Future<void> _seekBy(Duration offset) async {
    final value = widget.controller.value;
    var target = value.position + offset;
    if (target < Duration.zero) target = Duration.zero;
    if (value.duration != Duration.zero && target > value.duration) {
      target = value.duration;
    }
    await widget.controller.seekTo(target);
    if (!mounted) return;
    setState(() {
      _showControls = true;
      _hint = offset.isNegative ? '-10s' : '+10s';
    });
    _scheduleAutoHide();
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  Future<void> _setFastForward(bool enabled) async {
    final speed = _longPressSpeed;
    await widget.controller.setPlaybackSpeed(
      enabled ? speed : widget.playbackSpeed,
    );
    if (!mounted) return;
    if (enabled) {
      _hintTimer?.cancel();
      setState(() {
        _fastForwarding = true;
        _hint = '${_formatSpeed(speed)}x';
        _showControls = false;
      });
    } else {
      setState(() {
        _fastForwarding = false;
        _hint = null;
      });
    }
  }

  double get _longPressSpeed =>
      widget.playbackSpeed == 1.0 ? 2.0 : widget.playbackSpeed;

  Future<void> _selectSpeed(double speed) async {
    await widget.controller.setPlaybackSpeed(speed);
    widget.onPlaybackSpeedChanged(speed);
    if (!mounted) return;
    _showHint('${_formatSpeed(speed)}x');
    _scheduleAutoHide();
  }

  void _showHint(String value) {
    _adjustKind = null;
    _adjustValue = null;
    _hintTimer?.cancel();
    setState(() => _hint = value);
    _hintTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  Future<void> _startVerticalAdjust(
    _VerticalAdjustKind kind,
    DragStartDetails details,
  ) async {
    _dragStartDy = details.localPosition.dy;
    _hintTimer?.cancel();
    _hideTimer?.cancel();
    try {
      if (kind == _VerticalAdjustKind.brightness) {
        _dragStartBrightness = await ScreenBrightness.instance.application;
        _adjustValue = _dragStartBrightness;
      } else {
        final volume = VolumeController.instance;
        volume.showSystemUI = false;
        _dragStartVolume = await volume.getVolume();
        _adjustValue = _dragStartVolume;
      }
    } catch (_) {
      _adjustValue = 0.5;
    }
    if (!mounted) return;
    setState(() {
      _adjustKind = kind;
      _hint = null;
      _showControls = false;
    });
  }

  Future<void> _updateVerticalAdjust(
    _VerticalAdjustKind kind,
    DragUpdateDetails details,
  ) async {
    final height = context.size?.height ?? 1;
    final delta = (_dragStartDy - details.localPosition.dy) / height;
    final start = kind == _VerticalAdjustKind.brightness
        ? (_dragStartBrightness ?? 0.5)
        : (_dragStartVolume ?? 0.5);
    final value = (start + delta).clamp(0.0, 1.0);
    try {
      if (kind == _VerticalAdjustKind.brightness) {
        await ScreenBrightness.instance.setApplicationScreenBrightness(value);
      } else {
        await VolumeController.instance.setVolume(value);
      }
    } catch (_) {
      // Some desktop/web targets do not expose these controls.
    }
    if (!mounted) return;
    setState(() {
      _adjustKind = kind;
      _adjustValue = value;
      _hint = null;
      _showControls = false;
    });
  }

  void _endVerticalAdjust() {
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      setState(() {
        _adjustKind = null;
        _adjustValue = null;
      });
    });
    _scheduleAutoHide();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTap: () => _seekBy(const Duration(seconds: -10)),
                onVerticalDragStart: (details) => _startVerticalAdjust(
                  _VerticalAdjustKind.brightness,
                  details,
                ),
                onVerticalDragUpdate: (details) => _updateVerticalAdjust(
                  _VerticalAdjustKind.brightness,
                  details,
                ),
                onVerticalDragEnd: (_) => _endVerticalAdjust(),
                onVerticalDragCancel: _endVerticalAdjust,
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTap: _togglePlayByDoubleTap,
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTap: () => _seekBy(const Duration(seconds: 10)),
                onVerticalDragStart: (details) =>
                    _startVerticalAdjust(_VerticalAdjustKind.volume, details),
                onVerticalDragUpdate: (details) =>
                    _updateVerticalAdjust(_VerticalAdjustKind.volume, details),
                onVerticalDragEnd: (_) => _endVerticalAdjust(),
                onVerticalDragCancel: _endVerticalAdjust,
                onLongPressStart: (_) => _setFastForward(true),
                onLongPressEnd: (_) => _setFastForward(false),
                onLongPressCancel: () => _setFastForward(false),
              ),
            ),
          ],
        ),
        Center(
          child: AnimatedOpacity(
            opacity: _hint == null && _adjustKind == null ? 0 : 1,
            duration: const Duration(milliseconds: 120),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_fastForwarding) const _FastForwardMark(),
                if (_fastForwarding) const SizedBox(width: 8),
                _AdjustHint(
                  hint: _hint,
                  kind: _adjustKind,
                  value: _adjustValue,
                ),
              ],
            ),
          ),
        ),
        AnimatedOpacity(
          opacity: _showControls ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.10),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.56),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_showControls)
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    color: Colors.white,
                    visualDensity: VisualDensity.compact,
                    onPressed: _togglePlay,
                    icon: Icon(
                      widget.controller.value.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                  ),
                  Text(
                    _formatDuration(widget.controller.value.position),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _ScrubbableProgressBar(
                      controller: widget.controller,
                      height: 28,
                      playedColor: Colors.white,
                      bufferedColor: Colors.white38,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _formatDuration(widget.controller.value.duration),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  PopupMenuButton<double>(
                    tooltip: '倍速',
                    initialValue: widget.playbackSpeed,
                    onSelected: _selectSpeed,
                    itemBuilder: (context) => _speedOptions
                        .map(
                          (speed) => PopupMenuItem<double>(
                            value: speed,
                            child: Row(
                              children: [
                                if (speed == widget.playbackSpeed)
                                  const Icon(Icons.check, size: 18)
                                else
                                  const SizedBox(width: 18),
                                const SizedBox(width: 8),
                                Text('${_formatSpeed(speed)}x'),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '${_formatSpeed(widget.playbackSpeed)}x',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    color: Colors.white,
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onFullscreen,
                    icon: Icon(
                      widget.isFullscreen
                          ? Icons.fullscreen_exit
                          : Icons.fullscreen,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (!_showControls)
          Align(
            alignment: Alignment.bottomCenter,
            child: _ScrubbableProgressBar(
              controller: widget.controller,
              height: 8,
              playedColor: Colors.redAccent,
              bufferedColor: Colors.white30,
              backgroundColor: Colors.white12,
              enabled: false,
            ),
          ),
      ],
    );
  }
}

enum _VerticalAdjustKind { brightness, volume }

class _AdjustHint extends StatelessWidget {
  const _AdjustHint({
    required this.hint,
    required this.kind,
    required this.value,
  });

  final String? hint;
  final _VerticalAdjustKind? kind;
  final double? value;

  @override
  Widget build(BuildContext context) {
    final kind = this.kind;
    final value = this.value;
    final icon = kind == _VerticalAdjustKind.brightness
        ? Icons.brightness_6
        : kind == _VerticalAdjustKind.volume
        ? Icons.volume_up
        : null;
    final text = kind == null || value == null
        ? (hint ?? '')
        : '${(value * 100).round()}%';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(width: 8),
            ],
            Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScrubbableProgressBar extends StatelessWidget {
  const _ScrubbableProgressBar({
    required this.controller,
    required this.height,
    required this.playedColor,
    required this.bufferedColor,
    required this.backgroundColor,
    this.enabled = true,
  });

  final VideoPlayerController controller;
  final double height;
  final Color playedColor;
  final Color bufferedColor;
  final Color backgroundColor;
  final bool enabled;

  void _seek(BuildContext context, Offset localPosition) {
    final duration = controller.value.duration;
    if (!enabled || duration == Duration.zero) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || box.size.width <= 0) return;
    final fraction = (localPosition.dx / box.size.width).clamp(0.0, 1.0);
    controller.seekTo(duration * fraction);
  }

  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    final durationMs = value.duration.inMilliseconds;
    final positionFraction = durationMs <= 0
        ? 0.0
        : (value.position.inMilliseconds / durationMs).clamp(0.0, 1.0);
    final bufferedFraction = durationMs <= 0 || value.buffered.isEmpty
        ? 0.0
        : (value.buffered.last.end.inMilliseconds / durationMs).clamp(0.0, 1.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => _seek(context, details.localPosition),
      onHorizontalDragStart: (details) => _seek(context, details.localPosition),
      onHorizontalDragUpdate: (details) =>
          _seek(context, details.localPosition),
      child: SizedBox(
        height: height,
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: enabled ? 4 : 2,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: backgroundColor),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: bufferedFraction,
                    child: ColoredBox(color: bufferedColor),
                  ),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: positionFraction,
                    child: ColoredBox(color: playedColor),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _speedOptions = [0.5, 1.0, 1.5, 2.0, 3.0];

String _formatSpeed(double value) {
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}

class _FastForwardMark extends StatefulWidget {
  const _FastForwardMark();

  @override
  State<_FastForwardMark> createState() => _FastForwardMarkState();
}

class _FastForwardMarkState extends State<_FastForwardMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          size: const Size(42, 28),
          painter: _FastForwardPainter(_controller.value),
        );
      },
    );
  }
}

class _FastForwardPainter extends CustomPainter {
  const _FastForwardPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final alpha = (0.25 + 0.25 * i + 0.35 * progress).clamp(0.0, 1.0);
      final paint = Paint()
        ..style = PaintingStyle.fill
        ..color = Colors.white.withValues(alpha: alpha);
      final offset = (i * 11.0 + progress * 8) % 33;
      final path = Path()
        ..moveTo(offset, 4)
        ..lineTo(offset + 12, size.height / 2)
        ..lineTo(offset, size.height - 4)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FastForwardPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

String _formatDuration(Duration value) {
  final totalSeconds = value.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
