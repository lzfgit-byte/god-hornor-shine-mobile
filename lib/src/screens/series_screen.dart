import 'package:flutter/material.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import '../widgets/series_episode_tile.dart';
import 'video_screen.dart';

class SeriesScreen extends StatefulWidget {
  const SeriesScreen({
    super.key,
    required this.api,
    required this.title,
    required this.detail,
  });

  final GhsApi api;
  final String title;
  final DetailData detail;

  @override
  State<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends State<SeriesScreen> {
  AnalysisItem? _activeGroup;
  AnalysisDetailItem? _activeEpisode;
  ComicHistoryInfo? _history;
  List<AnalysisDetailItem> _episodes = [];
  AnalysisItem? _prefetchedGroup;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    _history = await widget.api.getSeriesCurrentContent();
    if (!mounted || widget.detail.analysis.isEmpty) return;
    final group = await _findHistoryGroup() ?? widget.detail.analysis.first;
    if (!mounted) return;
    await _loadGroup(group);
  }

  Future<AnalysisItem?> _findHistoryGroup() async {
    final contentUrl = _history?.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty) return null;
    for (final group in widget.detail.analysis) {
      final episodes = await widget.api.getAnalysisDetail(group);
      final found = episodes.any((item) => item.url == contentUrl);
      if (found) {
        _episodes = episodes;
        _prefetchedGroup = group;
        return group;
      }
    }
    return null;
  }

  Future<void> _loadGroup(AnalysisItem item) async {
    setState(() {
      _activeGroup = item;
      _loading = true;
      if (_prefetchedGroup?.url != item.url) {
        _episodes = [];
      }
    });
    final episodes = _prefetchedGroup?.url == item.url
        ? _episodes
        : _episodes.isEmpty
        ? await widget.api.getAnalysisDetail(item)
        : _episodes;
    _prefetchedGroup = null;
    if (!mounted) return;
    setState(() {
      _episodes = episodes;
      _syncHistoryEpisode();
      _loading = false;
    });
  }

  void _syncHistoryEpisode() {
    final contentUrl = _history?.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty || _episodes.isEmpty) return;
    final index = _episodes.indexWhere((item) => item.url == contentUrl);
    if (index >= 0) {
      _activeEpisode = _episodes[index];
    }
  }

  Future<void> _play(AnalysisDetailItem item) async {
    setState(() => _loading = true);
    try {
      final details = await widget.api.getAnalysisVideoDetail(item);
      if (!mounted) return;
      setState(() => _activeEpisode = item);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => VideoScreen(
            api: widget.api,
            title: '${widget.title} ${item.title}',
            details: details,
            seriesTitle: widget.title,
            seriesEpisodes: _episodes,
            seriesGroups: widget.detail.analysis,
            activeSeriesGroup: _activeGroup,
            activeSeriesEpisode: item,
            onSeriesEpisodeChanged: (group, episode, episodes) {
              if (!mounted) return;
              setState(() {
                _activeGroup = group ?? _activeGroup;
                _activeEpisode = episode;
                if (episodes.isNotEmpty) {
                  _episodes = List<AnalysisDetailItem>.from(episodes);
                }
              });
            },
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          if (widget.detail.analysis.length > 1)
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: widget.detail.analysis.length,
                separatorBuilder: (context, index) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final item = widget.detail.analysis[index];
                  return ChoiceChip(
                    label: Text(item.title),
                    selected: item.url == _activeGroup?.url,
                    onSelected: (_) => _loadGroup(item),
                  );
                },
              ),
            ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var index = 0; index < _episodes.length; index++)
                    SeriesEpisodeTile(
                      title: _episodeTitle(_episodes[index], index),
                      selected: _episodes[index].url == _activeEpisode?.url,
                      enabled: !_loading,
                      onTap: () => _play(_episodes[index]),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _episodeTitle(AnalysisDetailItem item, int index) {
    final title = item.title.trim();
    return title.isEmpty ? '${index + 1}' : title;
  }
}
