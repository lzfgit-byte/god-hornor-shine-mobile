import 'dart:async';

import 'package:flutter/material.dart';

class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    this.style,
    this.pause = const Duration(milliseconds: 900),
    this.speed = 28,
  });

  final String text;
  final TextStyle? style;
  final Duration pause;
  final double speed;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> {
  final _controller = ScrollController();
  Timer? _timer;

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _timer?.cancel();
      if (_controller.hasClients) _controller.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _startIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final max = _controller.position.maxScrollExtent;
      if (max <= 0 || _timer != null) return;
      _timer = Timer(widget.pause, () => _scrollLoop(max));
    });
  }

  Future<void> _scrollLoop(double max) async {
    while (mounted && _controller.hasClients && max > 0) {
      await _controller.animateTo(
        max,
        duration: Duration(milliseconds: (max / widget.speed * 1000).round()),
        curve: Curves.linear,
      );
      if (!mounted) return;
      await Future<void>.delayed(widget.pause);
      if (!_controller.hasClients) return;
      _controller.jumpTo(0);
      await Future<void>.delayed(widget.pause);
      if (!_controller.hasClients) return;
      max = _controller.position.maxScrollExtent;
    }
  }

  @override
  Widget build(BuildContext context) {
    _startIfNeeded();
    return ClipRect(
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Text(
          widget.text,
          maxLines: 1,
          softWrap: false,
          style: widget.style,
        ),
      ),
    );
  }
}
