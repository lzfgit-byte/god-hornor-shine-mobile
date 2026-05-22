import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import '../widgets/comments_sheet.dart';

class ImageViewerResult {
  const ImageViewerResult({
    required this.currentIndex,
    required this.imageSizes,
  });

  final int currentIndex;
  final Map<int, Size> imageSizes;
}

class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({
    super.key,
    required this.api,
    required this.images,
    this.initialIndex = 0,
    this.imageLoader,
  });

  final GhsApi api;
  final List<DetailItem> images;
  final int initialIndex;
  final Future<Uint8List> Function(String url)? imageLoader;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final PageController _controller;
  int _current = 0;
  bool _full = false;
  late Future<Uint8List> _imageFuture;
  final Map<int, Size> _imageSizes = {};

  @override
  void initState() {
    super.initState();
    _current = widget.initialIndex.clamp(0, widget.images.length - 1);
    _controller = PageController(initialPage: _current);
    _imageFuture = _loadImage(widget.images[_current], index: _current);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _close() {
    Navigator.pop(
      context,
      ImageViewerResult(currentIndex: _current, imageSizes: _imageSizes),
    );
  }

  DetailItem get _currentImage => widget.images[_current];

  bool get _currentHasFull => _currentImage.fullUrl.isNotEmpty;

  String _urlFor(DetailItem item, {bool? full}) {
    final useFull = full ?? _full;
    if (useFull && item.fullUrl.isNotEmpty) return item.fullUrl;
    return item.url;
  }

  Future<Uint8List> _loadImage(
    DetailItem item, {
    bool? full,
    int? index,
  }) async {
    final url = _urlFor(item, full: full);
    final bytes = await _loadBytes(url);
    if (index != null) unawaited(_recordImageSize(index, bytes));
    return bytes;
  }

  Future<Uint8List> _loadImageWithLoadingFrame(String url, int index) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final bytes = await _loadBytes(url);
    unawaited(_recordImageSize(index, bytes));
    return bytes;
  }

  Future<Uint8List> _loadBytes(String url) {
    final loader = widget.imageLoader;
    if (loader != null) return loader(url);
    return widget.api.imageBytes(url);
  }

  Future<void> _recordImageSize(int index, Uint8List bytes) async {
    if (_imageSizes.containsKey(index)) return;
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    _imageSizes[index] = Size(image.width.toDouble(), image.height.toDouble());
    image.dispose();
  }

  void _switchQuality(bool full) {
    final nextUrl = _urlFor(_currentImage, full: full);
    setState(() {
      _full = full;
      _imageFuture = _loadImageWithLoadingFrame(nextUrl, _current);
    });
  }

  List<Widget> _qualityButtons() {
    if (!_currentHasFull) {
      return const [_SmallButton(label: '缩', selected: true, onPressed: null)];
    }
    return [
      _SmallButton(
        label: '缩',
        selected: !_full,
        onPressed: _full ? () => _switchQuality(false) : null,
      ),
      _SmallButton(
        label: '全',
        selected: _full,
        onPressed: _full ? null : () => _switchQuality(true),
      ),
    ];
  }

  void _jump(int value) {
    if (value < 0 || value >= widget.images.length) return;
    _controller.animateToPage(
      value,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  void _jumpLoop(int offset) {
    final count = widget.images.length;
    if (count <= 1) return;
    final next = (_current + offset) % count;
    _controller.animateToPage(
      next < 0 ? next + count : next,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  void _handleImageTap(TapUpDetails details) {
    final width = MediaQuery.sizeOf(context).width;
    if (details.localPosition.dx >= width / 2) {
      _jumpLoop(1);
    } else {
      _jumpLoop(-1);
    }
  }

  Future<void> _showJumpDialog() async {
    final value = await showDialog<int>(
      context: context,
      builder: (context) =>
          _ImageJumpDialog(current: _current + 1, total: widget.images.length),
    );
    if (value == null) return;
    final index = value.clamp(1, widget.images.length) - 1;
    _jump(index);
  }

  void _handlePageChanged(int index) {
    setState(() {
      _current = index;
      if (!_currentHasFull) _full = false;
      _imageFuture = _loadImageWithLoadingFrame(_urlFor(_currentImage), index);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black.withValues(alpha: 0.72),
        body: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.images.length,
              onPageChanged: _handlePageChanged,
              itemBuilder: (context, index) {
                final item = widget.images[index];
                final isCurrent = index == _current;
                final url = isCurrent
                    ? _urlFor(item)
                    : _urlFor(item, full: false);
                return FutureBuilder<Uint8List>(
                  key: ValueKey(
                    '$url|$index|${isCurrent ? 'current' : 'preload'}',
                  ),
                  future: isCurrent
                      ? _imageFuture.then((bytes) {
                          unawaited(_recordImageSize(index, bytes));
                          return bytes;
                        })
                      : _loadImage(item, full: false, index: index),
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
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (snapshot.hasData)
                          PhotoViewGestureDetectorScope(
                            axis: Axis.horizontal,
                            child: PhotoView(
                              imageProvider: MemoryImage(snapshot.data!),
                              backgroundDecoration: const BoxDecoration(
                                color: Colors.transparent,
                              ),
                              minScale: PhotoViewComputedScale.contained,
                              maxScale: PhotoViewComputedScale.covered * 4,
                              enablePanAlways: true,
                              gestureDetectorBehavior: HitTestBehavior.opaque,
                              onTapUp: (_, details, _) =>
                                  _handleImageTap(details),
                            ),
                          ),
                        if (!snapshot.hasData) const _ImageLoadingOverlay(),
                      ],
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
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white70,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _showJumpDialog,
                            child: Text(
                              '${_current + 1} / ${widget.images.length}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                      ..._qualityButtons(),
                      CommentsButton(
                        api: widget.api,
                        comments: _currentImage.comments,
                        color: Colors.white,
                      ),
                      _IconSmallButton(icon: Icons.close, onPressed: _close),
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
      ),
    );
  }
}

class _ImageJumpDialog extends StatefulWidget {
  const _ImageJumpDialog({required this.current, required this.total});

  final int current;
  final int total;

  @override
  State<_ImageJumpDialog> createState() => _ImageJumpDialogState();
}

class _ImageJumpDialogState extends State<_ImageJumpDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.current}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(context, int.tryParse(_controller.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('跳转图片'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          hintText: '1 - ${widget.total}',
          labelText: '图片序号',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('跳转')),
      ],
    );
  }
}

class _ImageLoadingOverlay extends StatelessWidget {
  const _ImageLoadingOverlay();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black45,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Padding(
            padding: EdgeInsets.all(14),
            child: SizedBox.square(
              dimension: 26,
              child: CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 2.4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: selected ? Colors.grey.shade600 : Colors.blue,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade600,
          disabledForegroundColor: Colors.white,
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
