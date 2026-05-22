import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../api/ghs_api.dart';
import '../models.dart';

class VideoScreen extends StatefulWidget {
  const VideoScreen({
    super.key,
    required this.api,
    required this.title,
    required this.details,
  });

  final GhsApi api;
  final String title;
  final List<DetailItem> details;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  VideoPlayerController? _controller;
  late DetailItem _active;

  @override
  void initState() {
    super.initState();
    _active = _bestDetail();
    _load(_active);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  DetailItem _bestDetail() {
    if (widget.details.isEmpty) {
      return DetailItem(
        type: '',
        url: '',
        fullUrl: '',
        title: widget.title,
        quality: '',
      );
    }
    final sorted = [...widget.details]
      ..sort((a, b) {
        final aq =
            int.tryParse(
              RegExp(r'\d+').firstMatch(a.quality)?.group(0) ?? '',
            ) ??
            0;
        final bq =
            int.tryParse(
              RegExp(r'\d+').firstMatch(b.quality)?.group(0) ?? '',
            ) ??
            0;
        return bq.compareTo(aq);
      });
    return sorted.first;
  }

  Future<void> _load(DetailItem item) async {
    await _controller?.dispose();
    setState(() {
      _active = item;
      _controller = null;
    });
    if (item.url.isEmpty) return;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.api.videoProxy(item.url)),
    );
    await controller.initialize();
    await controller.play();
    if (mounted) setState(() => _controller = controller);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black87,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: controller == null || !controller.value.isInitialized
                  ? const CircularProgressIndicator(color: Colors.white)
                  : AspectRatio(
                      aspectRatio: controller.value.aspectRatio == 0
                          ? 16 / 9
                          : controller.value.aspectRatio,
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          VideoPlayer(controller),
                          _Controls(controller: controller),
                          VideoProgressIndicator(
                            controller,
                            allowScrubbing: true,
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          if (widget.details.length > 1)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.details.map((item) {
                    final label = item.quality.isEmpty
                        ? item.type
                        : item.quality;
                    return ChoiceChip(
                      label: Text(label),
                      selected: item.url == _active.url,
                      onSelected: (_) => _load(item),
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Controls extends StatefulWidget {
  const _Controls({required this.controller});

  final VideoPlayerController controller;

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        if (widget.controller.value.isPlaying) {
          await widget.controller.pause();
        } else {
          await widget.controller.play();
        }
        setState(() {});
      },
      child: Center(
        child: AnimatedOpacity(
          opacity: widget.controller.value.isPlaying ? 0 : 1,
          duration: const Duration(milliseconds: 150),
          child: const Icon(
            Icons.play_circle_fill,
            color: Colors.white70,
            size: 56,
          ),
        ),
      ),
    );
  }
}
