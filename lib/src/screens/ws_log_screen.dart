import 'package:flutter/material.dart';

import '../services/ws_message_service.dart';

class WsLogScreen extends StatelessWidget {
  const WsLogScreen({super.key, required this.service});

  final WsMessageService service;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('后台消息'),
        actions: [
          IconButton(
            tooltip: '清空',
            onPressed: service.clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: service,
        builder: (context, _) {
          final messages = service.messages;
          if (messages.isEmpty) {
            return const Center(child: Text('暂无消息'));
          }
          return ListView.separated(
            reverse: true,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            itemCount: messages.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              return _WsMessageTile(
                message: messages[messages.length - 1 - index],
              );
            },
          );
        },
      ),
    );
  }
}

class _WsMessageTile extends StatelessWidget {
  const _WsMessageTile({required this.message});

  final WsMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (message.type) {
      'error' => scheme.errorContainer,
      'success' => Colors.green.shade100,
      'warning' => Colors.orange.shade100,
      _ => scheme.surfaceContainerHighest,
    };
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    message.displayTitle,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  _timeText(message.time),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(message.displayMessage),
            if (message.percentage != null) ...[
              const SizedBox(height: 6),
              Text(
                '进度：${message.percentage!.clamp(0, 100).toStringAsFixed(0)}%',
              ),
            ],
            const SizedBox(height: 6),
            Text(
              message.category,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }

  String _timeText(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}
