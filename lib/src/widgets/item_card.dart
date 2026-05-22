import 'package:flutter/material.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import 'proxy_image.dart';

class ItemCard extends StatefulWidget {
  const ItemCard({
    super.key,
    required this.api,
    required this.item,
    required this.onOpen,
    this.onCollectChanged,
    this.showRemove = false,
  });

  final GhsApi api;
  final GhsItem item;
  final VoidCallback onOpen;
  final VoidCallback? onCollectChanged;
  final bool showRemove;

  @override
  State<ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<ItemCard> {
  bool _collected = false;

  @override
  void initState() {
    super.initState();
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
    if (widget.showRemove || _collected) {
      await widget.api.cancelCollect(widget.item);
    } else {
      await widget.api.saveCollect(widget.item);
    }
    await _loadCollect();
    widget.onCollectChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final tags = widget.item.tags;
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
                  Positioned(
                    right: 4,
                    top: 4,
                    child: Wrap(
                      spacing: 4,
                      children: [
                        if (tags.isEmpty && widget.item.type != 'video')
                          const SizedBox.shrink(),
                        ...tags.map((tag) => _TagBadge(label: tag.title)),
                      ],
                    ),
                  ),
                  if (widget.showRemove)
                    Positioned(
                      right: 2,
                      top: 2,
                      child: IconButton.filledTonal(
                        visualDensity: VisualDensity.compact,
                        onPressed: _toggleCollect,
                        icon: const Icon(Icons.close, size: 16),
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
                      child: Text(
                        widget.item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
    if (label.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 10),
        ),
      ),
    );
  }
}
