import 'dart:async';

import 'package:flutter/material.dart';

import '../services/system_dynamic_island.dart';
import '../services/ws_message_service.dart';

class WsDynamicIslandOverlay extends StatefulWidget {
  const WsDynamicIslandOverlay({
    super.key,
    required this.service,
    required this.child,
  });

  final WsMessageService service;
  final Widget child;

  @override
  State<WsDynamicIslandOverlay> createState() => _WsDynamicIslandOverlayState();
}

class _WsDynamicIslandOverlayState extends State<WsDynamicIslandOverlay> {
  Timer? _timer;
  WsMessage? _visibleMessage;
  int? _handledSequence;
  int _visibleToken = 0;

  @override
  void initState() {
    super.initState();
    widget.service.addListener(_handleMessageChanged);
  }

  @override
  void didUpdateWidget(covariant WsDynamicIslandOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service == widget.service) return;
    oldWidget.service.removeListener(_handleMessageChanged);
    widget.service.addListener(_handleMessageChanged);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.service.removeListener(_handleMessageChanged);
    super.dispose();
  }

  void _handleMessageChanged() {
    final message = widget.service.latestPageMessage;
    if (message == null || _handledSequence == message.sequence) return;
    _handledSequence = message.sequence;
    unawaited(_showSystemOrFallback(message));
  }

  Future<void> _showSystemOrFallback(WsMessage message) async {
    if (await SystemDynamicIsland.show(message)) return;
    if (!mounted || _handledSequence != message.sequence) return;
    _timer?.cancel();
    setState(() {
      _visibleMessage = message;
      _visibleToken++;
    });
    final token = _visibleToken;
    _timer = Timer(const Duration(seconds: 2), () {
      if (mounted && _visibleToken == token) {
        setState(() => _visibleMessage = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        Positioned(
          left: 44,
          right: 44,
          top: MediaQuery.paddingOf(context).top + 8,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _visibleMessage == null ? 0 : 1,
              duration: const Duration(milliseconds: 160),
              child: AnimatedSlide(
                offset: _visibleMessage == null
                    ? const Offset(0, -0.15)
                    : Offset.zero,
                duration: const Duration(milliseconds: 160),
                child: _WsDynamicIslandCard(message: _visibleMessage),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WsDynamicIslandCard extends StatelessWidget {
  const _WsDynamicIslandCard({required this.message});

  final WsMessage? message;

  @override
  Widget build(BuildContext context) {
    final current = message;
    final color = current == null
        ? Colors.transparent
        : _colorFor(context, current);
    final body = current == null ? '' : _bodyFor(current);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Material(
          color: Colors.transparent,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _colorFor(BuildContext context, WsMessage message) {
    final scheme = Theme.of(context).colorScheme;
    return switch (message.type) {
      'error' => scheme.error,
      'success' => Colors.green.shade600,
      'warning' => Colors.orange.shade700,
      'info' => Colors.blue.shade600,
      _ => switch (message.category) {
        'progress' => Colors.purple.shade500,
        'notify' => Colors.teal.shade600,
        'step' => Colors.indigo.shade500,
        _ => scheme.primary,
      },
    };
  }

  String _bodyFor(WsMessage message) {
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
