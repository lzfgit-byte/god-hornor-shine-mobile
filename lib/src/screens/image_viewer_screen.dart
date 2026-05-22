import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

import '../api/ghs_api.dart';
import '../models.dart';

class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({super.key, required this.api, required this.images});

  final GhsApi api;
  final List<DetailItem> images;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final PageController _controller;
  int _current = 0;
  bool _full = false;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _urlFor(DetailItem item) {
    if (_full && item.fullUrl.isNotEmpty) return item.fullUrl;
    return item.url;
  }

  void _jump(int value) {
    if (value < 0 || value >= widget.images.length) return;
    _controller.animateToPage(
      value,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 0.72),
      body: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.images.length,
            onPageChanged: (index) => setState(() => _current = index),
            itemBuilder: (context, index) {
              final item = widget.images[index];
              return FutureBuilder<Uint8List>(
                future: widget.api.imageBytes(_urlFor(item)),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white54,
                        size: 48,
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    );
                  }
                  return PhotoView(
                    imageProvider: MemoryImage(snapshot.data!),
                    backgroundDecoration: const BoxDecoration(
                      color: Colors.transparent,
                    ),
                    minScale: PhotoViewComputedScale.contained,
                    maxScale: PhotoViewComputedScale.covered * 4,
                  );
                },
              );
            },
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                color: Colors.black.withValues(alpha: 0.76),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_current + 1} / ${widget.images.length}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (widget.images.any((item) => item.fullUrl.isNotEmpty))
                      _SmallButton(
                        label: _full ? '全' : '缩',
                        onPressed: () => setState(() => _full = !_full),
                      ),
                    _IconSmallButton(
                      icon: Icons.close,
                      onPressed: () => Navigator.pop(context),
                    ),
                    _IconSmallButton(
                      icon: Icons.chevron_left,
                      onPressed: () => _jump(_current - 1),
                    ),
                    _IconSmallButton(
                      icon: Icons.chevron_right,
                      onPressed: () => _jump(_current + 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(34, 28),
          padding: EdgeInsets.zero,
          textStyle: const TextStyle(fontSize: 12),
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

class _IconSmallButton extends StatelessWidget {
  const _IconSmallButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Icon(icon, color: Colors.white, size: 20),
    );
  }
}
