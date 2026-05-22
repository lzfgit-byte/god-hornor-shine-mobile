import 'package:flutter/material.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import 'marquee_text.dart';
import 'proxy_image.dart';

class ItemCard extends StatefulWidget {
  const ItemCard({
    super.key,
    required this.api,
    required this.item,
    required this.onOpen,
    this.onCollectChanged,
    this.initialCollected = false,
  });

  final GhsApi api;
  final GhsItem item;
  final VoidCallback onOpen;
  final ValueChanged<bool>? onCollectChanged;
  final bool initialCollected;

  @override
  State<ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<ItemCard> {
  bool _collected = false;

  @override
  void initState() {
    super.initState();
    _collected = widget.initialCollected;
    _loadCollect();
  }

  @override
  void didUpdateWidget(covariant ItemCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.jumpUrl != widget.item.jumpUrl) {
      _loadCollect();
    }
  }

  Future<void> _loadCollect() async {
    try {
      final value = await widget.api.isCollect(widget.item);
      if (mounted) setState(() => _collected = value);
    } catch (_) {}
  }

  Future<void> _toggleCollect() async {
    final nextValue = !_collected;
    setState(() => _collected = nextValue);

    try {
      if (nextValue) {
        await widget.api.saveCollect(widget.item);
      } else {
        await widget.api.cancelCollect(widget.item);
      }
      widget.onCollectChanged?.call(nextValue);
    } catch (_) {
      if (mounted) {
        setState(() => _collected = !nextValue);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tags = widget.item.tags
        .where((tag) => tag.title.trim().isNotEmpty)
        .take(4)
        .toList();
    return Card(
      margin: const EdgeInsets.all(5),
      elevation: 1,
      color: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: widget.onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                    ),
                    child: ProxyImage(
                      api: widget.api,
                      url: widget.item.coverImg,
                      fit: BoxFit.contain,
                    ),
                  ),
                  if (tags.isNotEmpty)
                    Positioned(
                      left: 4,
                      right: 4,
                      top: 4,
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        alignment: WrapAlignment.start,
                        children: tags
                            .map((tag) => _TagBadge(label: tag.title))
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 34,
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: MarqueeText(
                        text: widget.item.title,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    onPressed: _toggleCollect,
                    icon: Icon(
                      _collected ? Icons.star : Icons.star_border,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagBadge extends StatelessWidget {
  const _TagBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final text = label.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 78),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 10),
          ),
        ),
      ),
    );
  }
}
