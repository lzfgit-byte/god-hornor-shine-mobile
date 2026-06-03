import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import '../services/video_progress_store.dart';
import '../widgets/comments_sheet.dart';
import '../widgets/hls_player.dart';
import '../widgets/marquee_text.dart';
import '../widgets/series_episode_tile.dart';
import '../widgets/video_controls.dart';

class VideoScreen extends StatefulWidget {
  const VideoScreen({
    super.key,
    required this.api,
    required this.title,
    required this.details,
    this.seriesEpisodes = const [],
    this.seriesGroups = const [],
    this.activeSeriesGroup,
    this.activeSeriesEpisode,
    this.seriesTitle,
    this.onSeriesEpisodeChanged,
  });

  final GhsApi api;
  final String title;
  final List<DetailItem> details;
  final List<AnalysisDetailItem> seriesEpisodes;
  final List<AnalysisItem> seriesGroups;
  final AnalysisItem? activeSeriesGroup;
  final AnalysisDetailItem? activeSeriesEpisode;
  final String? seriesTitle;
  final void Function(
    AnalysisItem? group,
    AnalysisDetailItem episode,
    List<AnalysisDetailItem> episodes,
  )?
  onSeriesEpisodeChanged;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  final _progressStore = const VideoProgressStore();
  VideoPlayerController? _controller;
  VideoPlayerController? _openingController;
  late List<DetailItem> _details;
  late String _title;
  late DetailItem _active;
  late List<AnalysisDetailItem> _seriesEpisodes;
  AnalysisItem? _seriesEpisodesGroup;
  AnalysisItem? _activeSeriesGroup;
  AnalysisDetailItem? _activeSeriesEpisode;
  int _seriesLoadSeq = 0;
  int _playerReloadSeq = 0;
  bool _fullscreen = false;
  bool _leavingAfterError = false;
  bool _resumePromptVisible = false;
  bool _resumePromptHandled = false;
  double _playbackSpeed = 1.0;
  Timer? _progressSaveTimer;
  Timer? _resumePromptTimer;
  VideoProgress? _pendingResumeProgress;
  int _hlsResumeRequestId = 0;
  bool get _isHls =>
      _active.type == 'm3u8' || _active.url.toLowerCase().contains('.m3u8');
  List<GhsComment> get _comments => _active.comments;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _details = widget.details;
    _title = widget.title;
    _seriesEpisodes = widget.seriesEpisodes;
    _activeSeriesGroup =
        widget.activeSeriesGroup ??
        (widget.seriesGroups.isEmpty ? null : widget.seriesGroups.first);
    _seriesEpisodesGroup = _activeSeriesGroup;
    _activeSeriesEpisode = widget.activeSeriesEpisode;
    _active = _bestDetail();
    _load(_active);
  }

  @override
  void dispose() {
    _playerReloadSeq++;
    _seriesLoadSeq++;
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WakelockPlus.disable();
    _progressSaveTimer?.cancel();
    _resumePromptTimer?.cancel();
    _saveCurrentProgress();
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

  DetailItem _bestDetail() {
    if (_details.isEmpty) {
      return DetailItem(
        type: '',
        url: '',
        fullUrl: '',
        title: widget.title,
        quality: '',
        comments: const [],
      );
    }
    final sorted = [..._details]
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
    final reloadSeq = ++_playerReloadSeq;
    _saveCurrentProgress();
    _progressSaveTimer?.cancel();
    _resumePromptTimer?.cancel();
    _pendingResumeProgress = null;
    _resumePromptHandled = false;
    if (mounted) {
      setState(() => _resumePromptVisible = false);
    }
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
    if (!mounted || reloadSeq != _playerReloadSeq) return;
    setState(() {
      _active = item;
      _controller = null;
      _leavingAfterError = false;
      _playbackSpeed = 1.0;
    });
    if (item.url.isEmpty) return;
    _pendingResumeProgress = await _progressStore.read(item.url);
    if (!mounted || reloadSeq != _playerReloadSeq) return;
    if (item.type == 'm3u8' || item.url.toLowerCase().contains('.m3u8')) {
      _maybeShowResumePrompt();
      return;
    }

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.api.videoProxy(item.url)),
    )..addListener(_handleControllerChanged);
    _openingController = controller;
    try {
      await controller.initialize();
      if (!mounted || reloadSeq != _playerReloadSeq) {
        await _disposeStaleController(controller);
        return;
      }
      await controller.setPlaybackSpeed(_playbackSpeed);
      if (!mounted || reloadSeq != _playerReloadSeq) {
        await _disposeStaleController(controller);
        return;
      }
      await controller.play();
      await WakelockPlus.enable();
      if (mounted && reloadSeq == _playerReloadSeq) {
        if (_openingController == controller) _openingController = null;
        setState(() => _controller = controller);
        _maybeShowResumePrompt();
        _startProgressSaving();
      } else {
        controller.removeListener(_handleControllerChanged);
        await controller.dispose();
      }
    } catch (error) {
      await _disposeStaleController(controller);
      if (mounted && reloadSeq == _playerReloadSeq) {
        _handlePlaybackError(error);
      }
    }
  }

  Future<void> _disposeStaleController(VideoPlayerController controller) async {
    if (_openingController == controller) _openingController = null;
    controller.removeListener(_handleControllerChanged);
    await controller.pause();
    await controller.dispose();
  }

  void _saveCurrentProgress() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final value = controller.value;
    unawaited(
      _progressStore.save(
        url: _active.url,
        position: value.position,
        duration: value.duration,
      ),
    );
  }

  void _startProgressSaving() {
    _progressSaveTimer?.cancel();
    _progressSaveTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _saveCurrentProgress(),
    );
  }

  void _handleHlsProgress(
    Duration position,
    Duration duration, {
    required String url,
  }) {
    if (url != _active.url) return;
    unawaited(
      _progressStore.save(url: url, position: position, duration: duration),
    );
  }

  void _maybeShowResumePrompt() {
    if (!mounted || _resumePromptHandled || _pendingResumeProgress == null) {
      return;
    }
    setState(() => _resumePromptVisible = true);
    _resumePromptTimer?.cancel();
    _resumePromptTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() {
        _resumePromptVisible = false;
        _resumePromptHandled = true;
      });
    });
  }

  Future<void> _resumeFromLastProgress() async {
    final progress = _pendingResumeProgress;
    if (progress == null) return;
    _resumePromptTimer?.cancel();
    setState(() {
      _resumePromptVisible = false;
      _resumePromptHandled = true;
    });
    await _controller?.seekTo(progress.position);
  }

  bool _sameAnalysisGroup(AnalysisItem? a, AnalysisItem? b) {
    if (a == null || b == null) return a == b;
    return a.url == b.url;
  }

  Future<void> _loadSeriesEpisode(
    AnalysisDetailItem item, {
    AnalysisItem? group,
  }) async {
    final seq = ++_seriesLoadSeq;
    setState(() {
      _activeSeriesEpisode = item;
      _activeSeriesGroup = group ?? _activeSeriesGroup;
      _title = '${widget.seriesTitle ?? widget.title} ${item.title}'.trim();
    });
    final details = await widget.api.getAnalysisVideoDetail(item);
    if (!mounted || seq != _seriesLoadSeq || details.isEmpty) return;
    setState(() {
      _details = details;
      _title = '${widget.seriesTitle ?? widget.title} ${item.title}'.trim();
    });
    widget.onSeriesEpisodeChanged?.call(
      _activeSeriesGroup,
      item,
      List<AnalysisDetailItem>.unmodifiable(_seriesEpisodes),
    );
    await _load(_bestDetail());
  }

  void _showSeriesPicker() {
    final groups = widget.seriesGroups;
    var selectedGroup =
        _seriesEpisodesGroup ??
        _activeSeriesGroup ??
        (groups.isEmpty ? null : groups.first);
    var episodes = _sameAnalysisGroup(_seriesEpisodesGroup, selectedGroup)
        ? List<AnalysisDetailItem>.from(_seriesEpisodes)
        : <AnalysisDetailItem>[];
    var loading = false;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> selectGroup(AnalysisItem group) async {
              if (_sameAnalysisGroup(group, selectedGroup)) return;
              setSheetState(() {
                selectedGroup = group;
                episodes = [];
                loading = true;
              });
              try {
                final nextEpisodes = await widget.api.getAnalysisDetail(group);
                if (!context.mounted) return;
                setSheetState(() {
                  episodes = nextEpisodes;
                  loading = false;
                });
                if (mounted) {
                  setState(() {
                    _seriesEpisodesGroup = group;
                    _seriesEpisodes = nextEpisodes;
                  });
                }
              } catch (error) {
                if (!context.mounted) return;
                setSheetState(() => loading = false);
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text('剧集加载失败：$error')));
              }
            }

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              minChildSize: 0.42,
              maxChildSize: 0.94,
              builder: (context, scrollController) {
                return SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      if (groups.length > 1)
                        SizedBox(
                          height: 46,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            itemCount: groups.length,
                            separatorBuilder: (context, index) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, index) {
                              final group = groups[index];
                              return ChoiceChip(
                                label: Text(group.title),
                                selected: _sameAnalysisGroup(
                                  group,
                                  selectedGroup,
                                ),
                                onSelected: loading
                                    ? null
                                    : (_) => selectGroup(group),
                              );
                            },
                          ),
                        ),
                      if (loading) const LinearProgressIndicator(minHeight: 2),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (
                                var index = 0;
                                index < episodes.length;
                                index++
                              )
                                SeriesEpisodeTile(
                                  title: _seriesEpisodeTitle(
                                    episodes[index],
                                    index,
                                  ),
                                  selected:
                                      _sameAnalysisGroup(
                                        selectedGroup,
                                        _activeSeriesGroup,
                                      ) &&
                                      episodes[index].url ==
                                          _activeSeriesEpisode?.url,
                                  enabled: !loading,
                                  onTap: () {
                                    Navigator.pop(context);
                                    _loadSeriesEpisode(
                                      episodes[index],
                                      group: selectedGroup,
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  String _seriesEpisodeTitle(AnalysisDetailItem item, int index) {
    final title = item.title.trim();
    return title.isEmpty ? '${index + 1}' : title;
  }

  void _handleControllerChanged() {
    final controller = _controller;
    if (controller == null || !controller.value.hasError) return;
    _handlePlaybackError(
      controller.value.errorDescription ?? '视频播放失败',
      reloadSeq: _playerReloadSeq,
    );
  }

  void _handlePlaybackError(Object error, {int? reloadSeq}) {
    if (reloadSeq != null && reloadSeq != _playerReloadSeq) return;
    if (!mounted || _leavingAfterError) return;
    _leavingAfterError = true;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(_playbackErrorMessage(error))));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.maybePop(context);
    });
  }

  String _playbackErrorMessage(Object error) {
    final text = '$error';
    if (text.contains('Source error') ||
        text.contains('UnrecognizedInputFormatException')) {
      return '视频播放失败：视频源无法识别或暂时不可用';
    }
    return '视频播放失败：$text';
  }

  Future<void> _toggleFullscreen() async {
    if (!_isHls) {
      final controller = _controller;
      if (controller == null || !controller.value.isInitialized) return;
    }

    final next = !_fullscreen;
    if (next) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    if (mounted) setState(() => _fullscreen = next);
  }

  @override
  Widget build(BuildContext context) {
    final player = _buildPlayer();
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _fullscreen) {
          _toggleFullscreen();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black87,
        appBar: _fullscreen
            ? null
            : AppBar(
                backgroundColor: Colors.black87,
                foregroundColor: Colors.white,
                title: MarqueeText(
                  text: _title,
                  style: const TextStyle(color: Colors.white, fontSize: 20),
                ),
                actions: [
                  if (_seriesEpisodes.isNotEmpty ||
                      widget.seriesGroups.isNotEmpty)
                    IconButton(
                      tooltip: '剧集',
                      onPressed: _showSeriesPicker,
                      icon: const Icon(Icons.video_library_outlined),
                    ),
                  CommentsButton(
                    api: widget.api,
                    comments: _comments,
                    color: Colors.white,
                  ),
                ],
              ),
        body: Column(
          children: [
            Expanded(child: player),
            if (!_fullscreen && _details.length > 1)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _details.map((item) {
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
      ),
    );
  }

  Widget _buildPlayer() {
    if (_isHls && _active.url.isNotEmpty) {
      return Stack(
        alignment: Alignment.bottomRight,
        children: [
          HlsPlayer(
            key: ValueKey('$_playerReloadSeq:${_active.url}'),
            sourceUrl: _active.url,
            proxyUrl: widget.api.videoProxy(_active.url),
            isFullscreen: _fullscreen,
            onFullscreen: _toggleFullscreen,
            onError: (error) =>
                _handlePlaybackError(error, reloadSeq: _playerReloadSeq),
            playbackSpeed: _playbackSpeed,
            onPlaybackSpeedChanged: (value) {
              setState(() => _playbackSpeed = value);
            },
            resumePosition: _pendingResumeProgress?.position,
            resumeRequestId: _hlsResumeRequestId,
            onProgressChanged: (position, duration) {
              _handleHlsProgress(position, duration, url: _active.url);
            },
          ),
          _ResumeProgressPrompt(
            visible: _resumePromptVisible,
            progress: _pendingResumeProgress,
            onResume: _resumeHlsFromLastProgress,
          ),
        ],
      );
    }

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
            isFullscreen: _fullscreen,
            onFullscreen: _toggleFullscreen,
            playbackSpeed: _playbackSpeed,
            onPlaybackSpeedChanged: (value) {
              setState(() => _playbackSpeed = value);
            },
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: _ResumeProgressPrompt(
              visible: _resumePromptVisible,
              progress: _pendingResumeProgress,
              onResume: _resumeFromLastProgress,
            ),
          ),
        ],
      ),
    );
    return Center(child: video);
  }

  void _resumeHlsFromLastProgress() {
    if (_pendingResumeProgress == null) return;
    _resumePromptTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _resumePromptVisible = false;
      _resumePromptHandled = true;
      _hlsResumeRequestId++;
    });
  }
}

class _ResumeProgressPrompt extends StatelessWidget {
  const _ResumeProgressPrompt({
    required this.visible,
    required this.progress,
    required this.onResume,
  });

  final bool visible;
  final VideoProgress? progress;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    return SafeArea(
      top: false,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0.2, 0.2),
        duration: const Duration(milliseconds: 160),
        child: AnimatedOpacity(
          opacity: visible && progress != null ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: IgnorePointer(
            ignoring: !visible || progress == null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 54),
              child: Material(
                color: Colors.black.withValues(alpha: 0.74),
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onResume,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.history,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          progress == null
                              ? ''
                              : '跳转到 ${_formatResumeDuration(progress.position)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _formatResumeDuration(Duration value) {
  final hours = value.inHours;
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}
