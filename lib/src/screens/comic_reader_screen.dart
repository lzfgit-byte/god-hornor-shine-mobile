import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import '../widgets/comments_sheet.dart';
import 'image_viewer_screen.dart';

class ComicReaderScreen extends StatefulWidget {
  const ComicReaderScreen({
    super.key,
    required this.api,
    required this.title,
    required this.url,
  });

  final GhsApi api;
  final String title;
  final String url;

  @override
  State<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen> {
  static const _keepPreviousChapters = 1;
  static const _keepNextChapters = 2;
  static const _debugLogsEnabled = kDebugMode;

  final _scrollController = ScrollController();
  final _viewportKey = GlobalKey();
  final _contentsSheetTick = ValueNotifier<int>(0);
  List<ComicContent> _contents = [];
  List<ComicImageItem> _images = [];
  List<ComicContent> _imageContents = [];
  final List<_ComicImageRange> _imageRanges = [];
  final Map<String, ComicContent> _imageUrlToContent = {};
  final Map<int, GlobalKey> _imageViewportKeys = {};
  ComicContent? _active;
  bool _loading = true;
  bool _preloadNext = false;
  bool _preferDirectImages = false;
  String? _preloadingUrl;
  String? _preloadFailedUrl;
  bool _nearBottom = false;
  bool _actionsVisible = false;
  Timer? _preloadTimer;
  int _preloadSeq = 0;
  final Set<String> _loadedContentUrls = {};
  final Map<int, double> _imageHeights = {};
  final Map<String, Uint8List> _imageBytes = {};
  final Map<String, int> _imageLoadingUrls = {};
  final Set<String> _imageFailedUrls = {};
  final Set<String> _proxyLoadedImageUrls = {};
  final Set<String> _imageEnsureQueuedUrls = {};
  int _imageLoadSeq = 0;
  bool _imageLoaderRunning = false;
  int? _pendingImageLoadStart;
  double _lastScrollOffset = 0;
  bool _scrollingForward = true;
  bool _visibleSyncScheduled = false;
  int? _visibleImageIndex;
  DateTime? _lastScrollDebugAt;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _boot();
  }

  @override
  void dispose() {
    _preloadTimer?.cancel();
    _contentsSheetTick.dispose();
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    _captureScrollOffset();
    _logScrollTrace('controllerScroll offset=$_lastScrollOffset');
    _scheduleVisibleContentSync();
    _saveProgress();
    _syncNearBottom();
  }

  void _captureScrollOffset([double? value]) {
    final offset =
        value ?? (_scrollController.hasClients ? _scrollController.offset : 0);
    _scrollingForward = offset >= _lastScrollOffset;
    _lastScrollOffset = offset;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    _captureScrollOffset(notification.metrics.pixels);
    _logScrollTrace(
      'scrollNotification type=${notification.runtimeType}, '
      'pixels=${notification.metrics.pixels}, '
      'max=${notification.metrics.maxScrollExtent}',
    );
    _scheduleVisibleContentSync(
      force: notification is ScrollUpdateNotification,
    );
    _saveProgress();
    _syncNearBottom();
    return false;
  }

  bool _handleScrollMetricsNotification(
    ScrollMetricsNotification notification,
  ) {
    if (notification.metrics.axis != Axis.vertical) return false;
    _captureScrollOffset(notification.metrics.pixels);
    _logScrollTrace(
      'metricsNotification pixels=${notification.metrics.pixels}, '
      'max=${notification.metrics.maxScrollExtent}',
    );
    _scheduleVisibleContentSync(force: true);
    _syncNearBottom();
    return false;
  }

  void _scheduleVisibleContentSync({bool force = false}) {
    if (_visibleSyncScheduled && !force) {
      _logScrollTrace('scheduleVisibleSync skipped alreadyScheduled=true');
      return;
    }
    _logScrollTrace('scheduleVisibleSync force=$force');
    _visibleSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleSyncScheduled = false;
      if (!mounted) return;
      _logScrollTrace('visibleSync frame fired force=$force');
      _syncActiveContentFromScroll();
      if (!force) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _logScrollTrace('visibleSync second frame fired');
        _syncActiveContentFromScroll();
      });
    });
  }

  void _scheduleRepeatedVisibleContentSync({int times = 4}) {
    void tick(int left) {
      if (left <= 0 || !mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncActiveContentFromScroll();
        tick(left - 1);
      });
    }

    tick(times);
  }

  void _toggleActions(TapUpDetails details) {
    final width = MediaQuery.sizeOf(context).width;
    final x = details.localPosition.dx;
    if (x < width * 0.25 || x > width * 0.75) return;
    setState(() => _actionsVisible = !_actionsVisible);
  }

  String _contentKey(ComicContent content) => content.url.trim();

  bool _sameContent(ComicContent a, ComicContent b) {
    return _contentKey(a) == _contentKey(b);
  }

  bool _sameContentUrl(ComicContent content, String? url) {
    return _contentKey(content) == (url ?? '').trim();
  }

  String _imageKey(String url) => url.trim();

  String get _chapterProgressLabel {
    final active = _active;
    if (active == null || _images.isEmpty) return '';
    final range = _imageRangeForContent(active);
    if (range == null) return '';
    final total = range.end - range.start;
    if (total <= 0) return '';
    final visibleIndex = (_visibleImageIndex ?? range.start).clamp(
      range.start,
      range.end - 1,
    );
    final current = visibleIndex - range.start + 1;
    final percent = (current / total * 100).round().clamp(0, 100);
    return '$current/$total · $percent%';
  }

  _ComicImageRange? _imageRangeForContent(ComicContent content) {
    for (final range in _imageRanges) {
      if (_sameContent(range.content, content)) return range;
    }
    final start = _imageContents.indexWhere(
      (owner) => _sameContent(owner, content),
    );
    if (start < 0) return null;
    final end =
        _imageContents.lastIndexWhere((owner) => _sameContent(owner, content)) +
        1;
    if (end <= start) return null;
    return _ComicImageRange(start, end, content);
  }

  void _saveProgress() {
    if (!_scrollController.hasClients || _active == null) return;
    final activeOffset =
        _scrollController.offset - _contentStartOffset(_active!);
    widget.api.updateCurrentComic(activeOffset < 0 ? 0 : activeOffset);
  }

  void _syncNearBottom() {
    if (!_scrollController.hasClients || _images.isEmpty) return;
    final position = _scrollController.position;
    final next = position.extentAfter < 96;
    if (next != _nearBottom && mounted) {
      setState(() => _nearBottom = next);
    }
  }

  void _syncActiveContentFromScroll() {
    if (!_scrollController.hasClients) {
      _logScrollTrace('sync skipped: scrollController has no clients');
      return;
    }
    if (_images.isEmpty) {
      _logScrollTrace('sync skipped: images empty');
      return;
    }
    _repairImageContentsIfNeeded();
    if (_imageContents.length != _images.length) {
      _logComicReader(
        'sync skipped: image/content length mismatch '
        'images=${_images.length}, contents=${_imageContents.length}',
      );
      return;
    }
    final visible = _visibleImageContent();
    final owner = visible.content ?? _contentAtScrollPosition();
    final active = _active;
    final shouldUpdate = active == null || !_sameContent(owner, active);
    final visibleIndexChanged =
        visible.index != null && visible.index != _visibleImageIndex;
    _logVisibleContentDecision(visible, owner, active, shouldUpdate);
    if (!shouldUpdate) {
      if (visibleIndexChanged && mounted) {
        setState(() => _visibleImageIndex = visible.index);
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _active = owner;
      _visibleImageIndex = visible.index;
      _nearBottom = false;
      _preloadingUrl = null;
      _preloadFailedUrl = null;
    });
    _notifyContentsSheet();
    _trimImageWindow();
    _schedulePreloadNext();
  }

  void _repairImageContentsIfNeeded() {
    if (_imageContents.length == _images.length) return;
    _repairImageRangesIfNeeded();
    final repaired = <ComicContent>[];
    for (var i = 0; i < _images.length; i++) {
      final ranged = _contentForImageRangeIndex(i);
      final mapped = _imageUrlToContent[_imageKey(_images[i].url)];
      final existing = i < _imageContents.length ? _imageContents[i] : null;
      final inferred = i >= _imageContents.length && repaired.isNotEmpty
          ? _contentAfter(repaired.last)
          : null;
      final content = ranged ?? mapped ?? existing ?? inferred;
      if (content == null) break;
      repaired.add(content);
    }
    if (repaired.length != _images.length) {
      _logComicReader(
        'repair image contents failed images=${_images.length}, '
        'oldContents=${_imageContents.length}, repaired=${repaired.length}, '
        'ranges=${_imageRanges.map((range) => range.label).join('|')}',
      );
      return;
    }
    _logComicReader(
      'repair image contents images=${_images.length}, '
      'oldContents=${_imageContents.length}',
    );
    _imageContents = repaired;
    _rebuildImageRangesFromContents();
    _rebuildImageUrlMappingFromContents();
    _syncLoadedContentState();
    _notifyContentsSheet();
  }

  ComicContent? _contentAfter(ComicContent content) {
    final index = _contents.indexWhere((item) => _sameContent(item, content));
    if (index < 0 || index + 1 >= _contents.length) return null;
    return _contents[index + 1];
  }

  ComicContent? _contentBefore(ComicContent content) {
    final index = _contents.indexWhere((item) => _sameContent(item, content));
    if (index <= 0) return null;
    return _contents[index - 1];
  }

  void _repairImageRangesIfNeeded() {
    if (_imageRanges.isEmpty && _imageContents.isNotEmpty) {
      _rebuildImageRangesFromContents();
    }
    if (_imageRanges.isEmpty || _images.isEmpty) return;

    final first = _imageRanges.first;
    if (first.start > 0) {
      final before = _contentBefore(first.content);
      if (before != null) {
        _imageRanges.insert(0, _ComicImageRange(0, first.start, before));
      }
    }

    final last = _imageRanges.last;
    if (last.end < _images.length) {
      final after = _contentAfter(last.content);
      if (after != null) {
        _imageRanges.add(_ComicImageRange(last.end, _images.length, after));
      }
    }

    _imageRanges.sort((a, b) => a.start.compareTo(b.start));
  }

  void _rebuildImageRangesFromContents() {
    _imageRanges.clear();
    if (_imageContents.isEmpty) return;
    var start = 0;
    var content = _imageContents.first;
    for (var i = 1; i < _imageContents.length; i++) {
      if (_sameContent(_imageContents[i], content)) continue;
      _imageRanges.add(_ComicImageRange(start, i, content));
      start = i;
      content = _imageContents[i];
    }
    _imageRanges.add(_ComicImageRange(start, _imageContents.length, content));
  }

  void _rebuildImageUrlMappingFromContents() {
    for (var i = 0; i < _images.length && i < _imageContents.length; i++) {
      _imageUrlToContent[_imageKey(_images[i].url)] = _imageContents[i];
    }
  }

  void _syncLoadedContentState() {
    for (final content in _imageContents) {
      _loadedContentUrls.add(_contentKey(content));
    }
    final preloading = _preloadingUrl;
    if (preloading != null && _loadedContentUrls.contains(preloading)) {
      _preloadingUrl = null;
    }
    final failed = _preloadFailedUrl;
    if (failed != null && _loadedContentUrls.contains(failed)) {
      _preloadFailedUrl = null;
    }
  }

  void _notifyContentsSheet() {
    if (!mounted) return;
    _contentsSheetTick.value++;
  }

  bool get _shouldTrimReadChapters => false;

  void _trimImageWindow() {
    if (!_shouldTrimReadChapters) return;
    final active = _active;
    if (active == null || _images.isEmpty || _contents.isEmpty) return;
    final activeIndex = _contents.indexWhere(
      (item) => _sameContent(item, active),
    );
    if (activeIndex < 0) return;

    final minContentIndex = (activeIndex - _keepPreviousChapters).clamp(
      0,
      _contents.length - 1,
    );
    final maxContentIndex = (activeIndex + _keepNextChapters).clamp(
      0,
      _contents.length - 1,
    );
    final keepKeys = <String>{
      for (var i = minContentIndex; i <= maxContentIndex; i++)
        _contentKey(_contents[i]),
    };

    final firstKeepIndex = _imageContents.indexWhere(
      (content) => keepKeys.contains(_contentKey(content)),
    );
    if (firstKeepIndex <= 0) {
      _trimTrailingImages(keepKeys);
      return;
    }

    final anchor = _captureScrollAnchor();
    final removedHeight = _imageOffsetAtIndex(firstKeepIndex);
    final oldOffset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    final oldCount = _images.length;
    final keptImages = _images.sublist(firstKeepIndex);
    final keptContents = _imageContents.sublist(firstKeepIndex);

    setState(() {
      _images = keptImages;
      _imageContents = keptContents;
      _reindexImageHeights(firstKeepIndex);
      _reindexViewportKeys(firstKeepIndex);
      _reindexImageRanges(firstKeepIndex);
      _dropImageStateOutsideWindow(keepKeys);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreScrollAnchor(anchor, fallbackOffset: oldOffset - removedHeight);
      _scheduleVisibleContentSync(force: true);
    });
    _logComicReader(
      'trim image window removed=${oldCount - _images.length}, '
      'kept=${_images.length}',
    );
  }

  _ScrollAnchor? _captureScrollAnchor() {
    if (!_scrollController.hasClients) return null;
    final viewportObject = _viewportKey.currentContext?.findRenderObject();
    if (viewportObject is! RenderBox || !viewportObject.hasSize) return null;
    final viewportTop = viewportObject.localToGlobal(Offset.zero).dy;
    final viewportBottom = viewportTop + viewportObject.size.height;

    _ScrollAnchor? best;
    for (var i = 0; i < _images.length; i++) {
      final key = _imageViewportKeys[i];
      final renderObject = key?.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final top = renderObject.localToGlobal(Offset.zero).dy;
      final bottom = top + renderObject.size.height;
      if (bottom <= viewportTop || top >= viewportBottom) continue;

      final topInViewport = top - viewportTop;
      final offsetInsideImage =
          (_scrollController.offset - _imageOffsetAtIndex(i)).clamp(
            0.0,
            renderObject.size.height,
          );
      final candidate = _ScrollAnchor(
        url: _images[i].url,
        topInViewport: topInViewport,
        offsetInsideImage: offsetInsideImage,
      );
      if (best == null) {
        best = candidate;
        continue;
      }
      final bestCrossesTop = best.topInViewport <= 0;
      final candidateCrossesTop = candidate.topInViewport <= 0;
      if (candidateCrossesTop && !bestCrossesTop) {
        best = candidate;
      } else if (candidateCrossesTop == bestCrossesTop &&
          candidate.topInViewport.abs() < best.topInViewport.abs()) {
        best = candidate;
      }
    }
    return best;
  }

  void _restoreScrollAnchor(
    _ScrollAnchor? anchor, {
    required double fallbackOffset,
  }) {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;

    void jump(double target) {
      final next = target.clamp(0.0, max);
      _scrollController.jumpTo(next);
      _lastScrollOffset = next;
    }

    if (anchor == null) {
      jump(fallbackOffset);
      return;
    }

    final newIndex = _images.indexWhere((item) => item.url == anchor.url);
    if (newIndex < 0) {
      jump(fallbackOffset);
      return;
    }

    final viewportObject = _viewportKey.currentContext?.findRenderObject();
    final key = _imageViewportKeys[newIndex];
    final renderObject = key?.currentContext?.findRenderObject();
    if (viewportObject is RenderBox &&
        viewportObject.hasSize &&
        renderObject is RenderBox &&
        renderObject.hasSize) {
      final viewportTop = viewportObject.localToGlobal(Offset.zero).dy;
      final currentTop = renderObject.localToGlobal(Offset.zero).dy;
      final currentTopInViewport = currentTop - viewportTop;
      jump(
        _scrollController.offset + currentTopInViewport - anchor.topInViewport,
      );
      return;
    }

    jump(_imageOffsetAtIndex(newIndex) + anchor.offsetInsideImage);
  }

  void _trimTrailingImages(Set<String> keepKeys) {
    final lastKeepIndex = _imageContents.lastIndexWhere(
      (content) => keepKeys.contains(_contentKey(content)),
    );
    if (lastKeepIndex < 0 || lastKeepIndex >= _images.length - 1) {
      _dropImageStateOutsideWindow(keepKeys);
      return;
    }
    final oldCount = _images.length;
    setState(() {
      _images = _images.sublist(0, lastKeepIndex + 1);
      _imageContents = _imageContents.sublist(0, lastKeepIndex + 1);
      _imageHeights.removeWhere((index, _) => index > lastKeepIndex);
      _imageViewportKeys.removeWhere((index, _) => index > lastKeepIndex);
      _trimImageRangesAfter(lastKeepIndex);
      _dropImageStateOutsideWindow(keepKeys);
    });
    _logComicReader(
      'trim trailing image window removed=${oldCount - _images.length}, '
      'kept=${_images.length}',
    );
  }

  void _reindexImageHeights(int removedCount) {
    final entries = _imageHeights.entries
        .where((entry) => entry.key >= removedCount)
        .map((entry) => MapEntry(entry.key - removedCount, entry.value))
        .toList();
    _imageHeights
      ..clear()
      ..addEntries(entries);
  }

  void _reindexViewportKeys(int removedCount) {
    final entries = _imageViewportKeys.entries
        .where((entry) => entry.key >= removedCount)
        .map((entry) => MapEntry(entry.key - removedCount, entry.value))
        .toList();
    _imageViewportKeys
      ..clear()
      ..addEntries(entries);
  }

  void _reindexImageRanges(int removedCount) {
    final ranges = <_ComicImageRange>[];
    for (final range in _imageRanges) {
      if (range.end <= removedCount) continue;
      ranges.add(
        _ComicImageRange(
          range.start - removedCount,
          range.end - removedCount,
          range.content,
        ),
      );
    }
    _imageRanges
      ..clear()
      ..addAll(ranges);
  }

  void _trimImageRangesAfter(int lastIndex) {
    final ranges = <_ComicImageRange>[];
    for (final range in _imageRanges) {
      if (range.start > lastIndex) continue;
      ranges.add(
        _ComicImageRange(
          range.start,
          range.end > lastIndex + 1 ? lastIndex + 1 : range.end,
          range.content,
        ),
      );
    }
    _imageRanges
      ..clear()
      ..addAll(ranges);
  }

  void _dropImageStateOutsideWindow(Set<String> keepKeys) {
    bool shouldDropUrl(String url) {
      final content = _imageUrlToContent[_imageKey(url)];
      if (content == null) return false;
      return !keepKeys.contains(_contentKey(content));
    }

    _imageBytes.removeWhere((url, _) => shouldDropUrl(url));
    _imageLoadingUrls.removeWhere((url, _) => shouldDropUrl(url));
    _imageFailedUrls.removeWhere(shouldDropUrl);
    _proxyLoadedImageUrls.removeWhere(shouldDropUrl);
    _imageEnsureQueuedUrls.removeWhere(shouldDropUrl);
    _imageUrlToContent.removeWhere((_, content) {
      return !keepKeys.contains(_contentKey(content));
    });
    _loadedContentUrls.removeWhere((key) => !keepKeys.contains(key));
  }

  ({ComicContent? content, String? imageUrl, int? index})
  _visibleImageContent() {
    final viewportObject = _viewportKey.currentContext?.findRenderObject();
    if (viewportObject is! RenderBox || !viewportObject.hasSize) {
      return (content: null, imageUrl: null, index: null);
    }
    final viewportTop = viewportObject.localToGlobal(Offset.zero).dy;
    final viewportBottom = viewportTop + viewportObject.size.height;
    var bestPosition = _scrollingForward
        ? double.negativeInfinity
        : double.infinity;
    String? activeUrl;
    int? activeIndex;

    for (var i = 0; i < _images.length; i++) {
      final key = _imageViewportKeys[i];
      final renderObject = key?.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final top = renderObject.localToGlobal(Offset.zero).dy;
      final bottom = top + renderObject.size.height;
      if (bottom <= viewportTop || top >= viewportBottom) continue;

      final position = _scrollingForward ? bottom : top;
      final better = _scrollingForward
          ? position > bestPosition
          : position < bestPosition;
      if (better) {
        bestPosition = position;
        activeUrl = _images[i].url;
        activeIndex = i;
      }
    }

    if (activeUrl == null) {
      return (content: null, imageUrl: null, index: null);
    }
    final content = activeIndex == null
        ? _imageUrlToContent[_imageKey(activeUrl)]
        : _contentForVisibleImage(activeIndex, activeUrl);
    if (content != null) {
      _imageUrlToContent[_imageKey(activeUrl)] = content;
    }
    return (content: content, imageUrl: activeUrl, index: activeIndex);
  }

  ComicContent? _contentForVisibleImage(int index, String url) {
    final ranged = _contentForImageRangeIndex(index);
    if (ranged != null) return ranged;
    final mapped = _imageUrlToContent[_imageKey(url)];
    if (mapped != null) return mapped;
    if (index >= 0 && index < _imageContents.length) {
      return _imageContents[index];
    }
    return _contentForImageIndex(index);
  }

  void _logVisibleContentDecision(
    ({ComicContent? content, String? imageUrl, int? index}) visible,
    ComicContent owner,
    ComicContent? active,
    bool shouldUpdate,
  ) {
    if (!_debugLogsEnabled) return;
    final imageUrl = visible.imageUrl ?? '-';
    final imageIndex = visible.index == null ? '-' : '${visible.index}';
    final mappedTitle = visible.content?.title ?? '-';
    final ownerTitle = owner.title;
    final activeTitle = active?.title ?? '-';
    _logComicReader(
      'visibleIndex=$imageIndex, visibleImage=$imageUrl, mappedChapter=$mappedTitle, '
      'targetChapter=$ownerTitle, currentChapter=$activeTitle, '
      'updateTitleAndCatalog=$shouldUpdate, images=${_images.length}, '
      'contents=${_imageContents.length}, mappings=${_imageUrlToContent.length}, '
      'ranges=${_imageRanges.map((range) => range.label).join('|')}',
    );
  }

  void _logComicReader(String message) {
    if (!_debugLogsEnabled) return;
    debugPrint('[ComicReader] $message');
  }

  void _logScrollTrace(String message) {
    if (!_debugLogsEnabled) return;
    final now = DateTime.now();
    final last = _lastScrollDebugAt;
    if (last != null && now.difference(last).inMilliseconds < 250) return;
    _lastScrollDebugAt = now;
    debugPrint('[ComicReader][scroll] $message');
  }

  ComicContent _contentAtScrollPosition() {
    final position = _scrollController.position;
    final viewportTop = position.pixels;
    final viewportBottom = viewportTop + position.viewportDimension;
    final fallbackHeight = position.viewportDimension;
    var offset = 0.0;
    var bestIndex = -1;
    var bestVisibleHeight = 0.0;

    for (var i = 0; i < _images.length; i++) {
      final height = _imageHeights[i] ?? fallbackHeight;
      final imageTop = offset;
      final imageBottom = imageTop + height;
      final visibleTop = imageTop > viewportTop ? imageTop : viewportTop;
      final visibleBottom = imageBottom < viewportBottom
          ? imageBottom
          : viewportBottom;
      final visibleHeight = visibleBottom - visibleTop;
      if (visibleHeight > bestVisibleHeight) {
        bestVisibleHeight = visibleHeight;
        bestIndex = i;
      }
      offset = imageBottom;
      if (imageTop > viewportBottom) {
        break;
      }
    }

    if (bestIndex >= 0) {
      final content = _contentForImageIndex(bestIndex);
      if (content != null) return content;
    }

    final probeOffset = viewportTop + position.viewportDimension * 0.5;
    final probeIndex = _imageIndexAtOffset(probeOffset);
    if (probeIndex >= 0) {
      final content = _contentForImageIndex(probeIndex);
      if (content != null) return content;
    }

    return _active ?? _imageContents.first;
  }

  ComicContent? _contentForImageIndex(int index) {
    if (index < 0 || index >= _images.length) return null;
    final ranged = _contentForImageRangeIndex(index);
    if (ranged != null) return ranged;
    final mapped = _imageUrlToContent[_imageKey(_images[index].url)];
    if (mapped != null) return mapped;
    if (index < _imageContents.length) return _imageContents[index];
    return _active;
  }

  ComicContent? _contentForImageRangeIndex(int index) {
    for (final range in _imageRanges) {
      if (range.contains(index)) return range.content;
    }
    return null;
  }

  int _imageIndexAtOffset(double targetOffset) {
    final fallbackHeight = _scrollController.position.viewportDimension;
    var offset = 0.0;
    for (var i = 0; i < _images.length; i++) {
      final height = _imageHeights[i] ?? fallbackHeight;
      if (targetOffset < offset + height) return i;
      offset += height;
    }
    return _images.length - 1;
  }

  double _imageOffsetAtIndex(int index) {
    final fallbackHeight = _scrollController.position.viewportDimension;
    var cursor = 0.0;
    for (var i = 0; i < index && i < _images.length; i++) {
      final height = _imageHeights[i] ?? fallbackHeight;
      cursor += height;
    }
    return cursor;
  }

  double _contentStartOffset(ComicContent content) {
    final firstIndex = _imageContents.indexWhere(
      (owner) => _sameContent(owner, content),
    );
    if (firstIndex <= 0) return 0;
    return _imageOffsetAtIndex(firstIndex);
  }

  Future<void> _boot() async {
    try {
      final contents = await widget.api.getContent(widget.url);
      final history = await widget.api.getCurrentContentUrl();
      if (!mounted) return;
      setState(() => _contents = contents);
      if (contents.isNotEmpty) {
        final historyIndex = contents.indexWhere(
          (item) => item.url == history?.contentUrl,
        );
        await _loadContent(
          historyIndex >= 0 ? contents[historyIndex] : contents.first,
          initialScroll: history?.currentImage ?? 0,
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadContent(
    ComicContent content, {
    double initialScroll = 0,
  }) async {
    _preloadSeq++;
    _preloadTimer?.cancel();
    setState(() {
      _loading = true;
      _active = content;
      _images = [];
      _imageContents = [];
      _imageRanges.clear();
      _imageUrlToContent.clear();
      _imageViewportKeys.clear();
      _loadedContentUrls
        ..clear()
        ..add(_contentKey(content));
      _imageHeights.clear();
      _imageBytes.clear();
      _imageLoadingUrls.clear();
      _imageFailedUrls.clear();
      _proxyLoadedImageUrls.clear();
      _imageEnsureQueuedUrls.clear();
      _pendingImageLoadStart = null;
      _visibleImageIndex = null;
      _nearBottom = false;
      _preloadingUrl = null;
      _preloadFailedUrl = null;
    });
    final images = await widget.api.getComicImages(content.url);
    if (!mounted) return;
    setState(() {
      _images = images;
      _imageContents = List<ComicContent>.filled(images.length, content);
      _visibleImageIndex = images.isEmpty ? null : 0;
      _mapImagesToContent(images, content);
      _imageRanges
        ..clear()
        ..add(_ComicImageRange(0, images.length, content));
      _loading = false;
    });
    _startSequentialImageLoading(interrupt: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      _scrollController.jumpTo(initialScroll.clamp(0, max));
      _syncNearBottom();
      _scheduleVisibleContentSync(force: true);
    });
    _schedulePreloadNext();
  }

  void _startSequentialImageLoading({
    int startIndex = 0,
    bool interrupt = false,
  }) {
    if (_imageLoaderRunning && !interrupt) {
      final pending = _pendingImageLoadStart;
      _pendingImageLoadStart = pending == null || startIndex < pending
          ? startIndex
          : pending;
      return;
    }
    final seq = ++_imageLoadSeq;
    _imageLoaderRunning = true;
    final restartUrls = _images.skip(startIndex).map((item) => item.url);
    if (_imageLoadingUrls.isNotEmpty) {
      setState(() {
        for (final url in restartUrls) {
          _imageLoadingUrls.remove(url);
        }
      });
    }
    unawaited(_loadImagesSequentially(seq, startIndex));
  }

  void _mapImagesToContent(List<ComicImageItem> images, ComicContent content) {
    for (final image in images) {
      _imageUrlToContent[_imageKey(image.url)] = content;
    }
  }

  void _markImageRangeAsContent(
    int startIndex,
    int count,
    ComicContent content,
  ) {
    final end = (startIndex + count).clamp(0, _imageContents.length);
    for (var i = startIndex; i < end; i++) {
      _imageContents[i] = content;
      _imageUrlToContent[_imageKey(_images[i].url)] = content;
    }
    _imageRanges.removeWhere(
      (range) => range.start < end && startIndex < range.end,
    );
    _imageRanges.add(_ComicImageRange(startIndex, end, content));
    _imageRanges.sort((a, b) => a.start.compareTo(b.start));
  }

  Future<void> _loadImagesSequentially(int seq, int startIndex) async {
    try {
      for (var i = startIndex; i < _images.length; i++) {
        if (!mounted || seq != _imageLoadSeq) return;
        final url = _images[i].url;
        if (_imageBytes.containsKey(url) ||
            _imageLoadingUrls.containsKey(url)) {
          continue;
        }
        await _loadOneImage(url, seq: seq);
      }
    } finally {
      if (mounted && seq == _imageLoadSeq) {
        _imageLoaderRunning = false;
        final pendingStart = _pendingImageLoadStart;
        _pendingImageLoadStart = null;
        if (pendingStart != null) {
          _startSequentialImageLoading(startIndex: pendingStart);
        }
      }
    }
  }

  Future<void> _loadOneImage(String url, {required int seq}) async {
    if (!mounted || seq != _imageLoadSeq) return;
    setState(() {
      _imageLoadingUrls[url] = seq;
      _imageFailedUrls.remove(url);
    });
    final direct = _shouldLoadDirect(url);
    try {
      final bytes = direct
          ? await _directImageBytes(url)
          : await widget.api.imageBytes(
              url,
              timeout: widget.api.settings.comicImageTimeout,
            );
      if (!mounted) return;
      if (seq != _imageLoadSeq || _imageLoadingUrls[url] != seq) {
        if (_imageLoadingUrls[url] == seq) {
          setState(() => _imageLoadingUrls.remove(url));
        }
        return;
      }
      setState(() {
        _imageBytes[url] = bytes;
        _imageLoadingUrls.remove(url);
        _imageFailedUrls.remove(url);
        _imageEnsureQueuedUrls.remove(url);
        if (!direct) _proxyLoadedImageUrls.add(url);
      });
      if (direct) _enableDirectImages(restartLoading: false);
    } catch (_) {
      if (!mounted) return;
      if (seq != _imageLoadSeq || _imageLoadingUrls[url] != seq) {
        if (_imageLoadingUrls[url] == seq) {
          setState(() => _imageLoadingUrls.remove(url));
        }
        return;
      }
      setState(() {
        _imageLoadingUrls.remove(url);
        _imageFailedUrls.add(url);
        _imageEnsureQueuedUrls.remove(url);
      });
    }
  }

  bool _shouldLoadDirect(String url) {
    return _preferDirectImages && !_proxyLoadedImageUrls.contains(url);
  }

  Future<Uint8List> _directImageBytes(String url) async {
    final response = await http
        .get(Uri.parse(url))
        .timeout(widget.api.settings.comicImageTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Image HTTP ${response.statusCode}');
    }
    return response.bodyBytes;
  }

  void _reloadImage(String url, {bool forceDirect = false}) {
    final index = _images.indexWhere((item) => item.url == url);
    final seq = ++_imageLoadSeq;
    _imageLoaderRunning = true;
    _pendingImageLoadStart = null;
    setState(() {
      _imageBytes.remove(url);
      _imageFailedUrls.remove(url);
      _imageLoadingUrls.remove(url);
      _imageEnsureQueuedUrls.remove(url);
      if (forceDirect) {
        _preferDirectImages = true;
        _proxyLoadedImageUrls.remove(url);
      }
    });
    unawaited(() async {
      await _loadOneImage(url, seq: seq);
      if (!mounted || seq != _imageLoadSeq) return;
      await _loadImagesSequentially(seq, index < 0 ? 0 : index + 1);
    }());
  }

  Future<void> _openImageInBrowser(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片地址无效')));
      }
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开图片链接')));
    }
  }

  void _ensureImageQueued(int index) {
    if (index < 0 || index >= _images.length) return;
    final url = _images[index].url;
    if (_imageBytes.containsKey(url) ||
        _imageLoadingUrls.containsKey(url) ||
        _imageFailedUrls.contains(url) ||
        _imageEnsureQueuedUrls.contains(url)) {
      return;
    }
    _imageEnsureQueuedUrls.add(url);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _imageEnsureQueuedUrls.remove(url);
      if (_imageBytes.containsKey(url) ||
          _imageLoadingUrls.containsKey(url) ||
          _imageFailedUrls.contains(url)) {
        return;
      }
      _startSequentialImageLoading(startIndex: index);
    });
  }

  void _schedulePreloadNext() {
    _preloadTimer?.cancel();
    final next = _nextContent;
    if (!_preloadNext || next == null) return;
    if (_isLoadedContent(next) || _sameContentUrl(next, _preloadingUrl)) {
      return;
    }
    setState(() {
      _preloadingUrl = _contentKey(next);
      _preloadFailedUrl = null;
    });
    final seq = ++_preloadSeq;
    _preloadTimer = Timer(const Duration(milliseconds: 450), () {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && seq == _preloadSeq) {
          unawaited(_preloadNextContent(seq));
        }
      });
    });
  }

  Future<void> _preloadNextContent(int seq) async {
    if (!_preloadNext || _active == null || seq != _preloadSeq) return;
    final next = _nextContent;
    if (next == null) return;
    if (_isLoadedContent(next)) return;
    try {
      final images = await widget.api.getComicImages(next.url);
      if (!mounted || seq != _preloadSeq) return;
      final startIndex = _images.length;
      setState(() {
        _loadedContentUrls.add(_contentKey(next));
        _images.addAll(images);
        _imageContents.addAll(List<ComicContent>.filled(images.length, next));
        _mapImagesToContent(images, next);
        _markImageRangeAsContent(startIndex, images.length, next);
        _preloadingUrl = null;
        _preloadFailedUrl = null;
      });
      _notifyContentsSheet();
      _startSequentialImageLoading(startIndex: startIndex);
      _scheduleRepeatedVisibleContentSync();
    } catch (_) {
      if (!mounted || seq != _preloadSeq) return;
      setState(() {
        _preloadingUrl = null;
        if (!_isLoadedContent(next)) {
          _preloadFailedUrl = _contentKey(next);
        }
      });
      _notifyContentsSheet();
    }
  }

  void _setPreloadNext(bool value) {
    setState(() {
      _preloadNext = value;
      _preloadingUrl = null;
      _preloadFailedUrl = null;
    });
    _notifyContentsSheet();
    _preloadSeq++;
    _preloadTimer?.cancel();
    if (value) {
      _schedulePreloadNext();
    }
  }

  ComicContent? get _nextContent {
    final active = _active;
    if (active == null) return null;
    final index = _contents.indexWhere((item) => _sameContent(item, active));
    if (index < 0 || index + 1 >= _contents.length) return null;
    return _contents[index + 1];
  }

  bool _isLoadedContent(ComicContent item) =>
      _loadedContentUrls.contains(_contentKey(item)) ||
      _imageContents.any((content) => _sameContent(content, item));

  bool _canOpenContent(ComicContent item) {
    if (!_preloadNext) return true;
    if (_isLoadedContent(item)) return true;
    final next = _nextContent;
    if (next != null && _sameContent(item, next)) return false;
    return true;
  }

  void _openContent(ComicContent item) {
    if (!_canOpenContent(item)) return;
    final active = _active;
    if (active != null && _sameContent(item, active) && _loading) return;
    final loadedIndex = _imageContents.indexWhere(
      (content) => _sameContent(content, item),
    );
    if (loadedIndex >= 0) {
      setState(() {
        _active = item;
        _visibleImageIndex = loadedIndex;
        _nearBottom = false;
      });
      _scrollToImage(loadedIndex);
      _schedulePreloadNext();
      return;
    }
    _loadContent(item);
  }

  void _syncActiveContentFromImageUrl(String url) {
    final owner = _imageUrlToContent[_imageKey(url)];
    final active = _active;
    if (owner == null || (active != null && _sameContent(owner, active))) {
      return;
    }
    final index = _images.indexWhere((item) => item.url == url);
    if (!mounted) return;
    setState(() {
      _active = owner;
      if (index >= 0) _visibleImageIndex = index;
      _nearBottom = false;
      _preloadingUrl = null;
      _preloadFailedUrl = null;
    });
    _schedulePreloadNext();
  }

  Future<void> _openImage(int index) async {
    final result = await Navigator.push<ImageViewerResult>(
      context,
      MaterialPageRoute(
        builder: (_) => ImageViewerScreen(
          api: widget.api,
          images: _images
              .map(
                (item) => DetailItem(
                  type: 'image',
                  url: item.url,
                  fullUrl: '',
                  title: '',
                  quality: '',
                  comments: item.comments,
                ),
              )
              .toList(),
          initialIndex: index,
          imageLoader: _loadViewerImageBytes,
        ),
      ),
    );
    if (result == null || !mounted) return;
    _scrollToImage(result.currentIndex, sizes: result.imageSizes);
  }

  Future<Uint8List> _loadViewerImageBytes(String url) {
    if (_shouldLoadDirect(url)) return _directImageBytes(url);
    return widget.api.imageBytes(
      url,
      timeout: widget.api.settings.comicImageTimeout,
    );
  }

  void _scrollToImage(int index, {Map<int, Size> sizes = const {}}) {
    if (!_scrollController.hasClients ||
        _images.isEmpty ||
        index < 0 ||
        index >= _images.length) {
      return;
    }
    final estimatedOffset = _estimateImageOffset(index, sizes);
    final max = _scrollController.position.maxScrollExtent;
    _scrollController.animateTo(
      estimatedOffset.clamp(0, max),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  double _estimateImageOffset(int index, Map<int, Size> sizes) {
    final width = MediaQuery.sizeOf(context).width;
    var fallbackHeight = _scrollController.position.viewportDimension;
    if (sizes.isNotEmpty) {
      final knownHeights = sizes.values
          .where((size) => size.width > 0)
          .map((size) => width * size.height / size.width)
          .toList();
      if (knownHeights.isNotEmpty) {
        fallbackHeight =
            knownHeights.reduce((a, b) => a + b) / knownHeights.length;
      }
    }

    var offset = 0.0;
    for (var i = 0; i < index; i++) {
      final size = sizes[i];
      if (size != null && size.width > 0) {
        offset += width * size.height / size.width;
      } else if (_imageHeights[i] != null) {
        offset += _imageHeights[i]!;
      } else {
        offset += fallbackHeight;
      }
    }
    return offset;
  }

  List<GhsComment> get _comments {
    if (_images.isEmpty) return const [];
    final active = _active;
    if (active == null) return _images.first.comments;
    final index = _imageContents.indexWhere(
      (content) => _sameContent(content, active),
    );
    if (index < 0 || index >= _images.length) return _images.first.comments;
    return _images[index].comments;
  }

  void _showContents() {
    final active = _active;
    final initialIndex = active == null
        ? 0
        : _contents.indexWhere((item) => _sameContent(item, active));
    final initialVisibleIndex = initialIndex > 6 ? initialIndex - 6 : 0;
    final listController = ScrollController(
      initialScrollOffset: initialVisibleIndex * 49.0,
    );
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        var preloadNext = _preloadNext;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return ValueListenableBuilder<int>(
              valueListenable: _contentsSheetTick,
              builder: (context, _, _) => Column(
                children: [
                  Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: SwitchListTile(
                      title: const Text('预加载下一话'),
                      subtitle: const Text('当前章节加载完成后，后台提前请求下一话'),
                      value: preloadNext,
                      onChanged: (value) {
                        setSheetState(() => preloadNext = value);
                        _setPreloadNext(value);
                      },
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.separated(
                      controller: listController,
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: _contents.length,
                      separatorBuilder: (context, index) =>
                          const Divider(height: 1),
                      itemBuilder: (context, index) {
                        if (index < 0) {
                          return SwitchListTile(
                            title: const Text('预加载下一话'),
                            subtitle: const Text('当前章节加载完成后，后台提前请求下一话'),
                            value: preloadNext,
                            onChanged: (value) {
                              setSheetState(() => preloadNext = value);
                              _setPreloadNext(value);
                            },
                          );
                        }
                        final item = _contents[index];
                        final next = _nextContent;
                        final active = _active;
                        final isNext = next != null && _sameContent(item, next);
                        final selected =
                            active != null && _sameContent(item, active);
                        final canOpen =
                            _canOpenContent(item) && !(_loading && selected);
                        return _ComicContentTile(
                          title: item.title,
                          selected: selected,
                          enabled: canOpen,
                          trailing: _buildContentTrailing(item, index, isNext),
                          onTap: canOpen
                              ? () {
                                  Navigator.pop(context);
                                  _openContent(item);
                                }
                              : null,
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _active?.title.isNotEmpty == true
        ? _active!.title
        : widget.title;
    return Scaffold(
      appBar: AppBar(
        title: _ComicReaderAppBarTitle(
          title: title,
          progressLabel: _chapterProgressLabel,
        ),
      ),
      body: Stack(
        children: [
          NotificationListener<ScrollMetricsNotification>(
            onNotification: _handleScrollMetricsNotification,
            child: NotificationListener<ScrollNotification>(
              onNotification: _handleScrollNotification,
              child: GestureDetector(
                key: _viewportKey,
                behavior: HitTestBehavior.translucent,
                onTapUp: _toggleActions,
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: _images.length,
                  itemBuilder: (context, index) {
                    final item = _images[index];
                    final owner = index < _imageContents.length
                        ? _imageContents[index]
                        : _active;
                    final hasImageState =
                        _imageBytes.containsKey(item.url) ||
                        _imageLoadingUrls.containsKey(item.url) ||
                        _imageFailedUrls.contains(item.url);
                    if (!hasImageState) {
                      _ensureImageQueued(index);
                    }
                    return GestureDetector(
                      key: ValueKey('${owner?.url}:${item.url}:$index'),
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: () => _openImage(index),
                      child: _MeasureSize(
                        containerKey: _imageViewportKeys.putIfAbsent(
                          index,
                          GlobalKey.new,
                        ),
                        onChange: (size) {
                          _imageHeights[index] = size.height;
                          _scheduleVisibleContentSync(force: true);
                        },
                        onVisible: () =>
                            _syncActiveContentFromImageUrl(item.url),
                        child: _ComicPageImage(
                          api: widget.api,
                          url: item.url,
                          bytes: _imageBytes[item.url],
                          loading: _imageLoadingUrls.containsKey(item.url),
                          failed: _imageFailedUrls.contains(item.url),
                          onDecodeError: () => _markImageFailed(item.url),
                          onReload: () => _reloadImage(item.url),
                          onDirect: () =>
                              _reloadImage(item.url, forceDirect: true),
                          onOpenInBrowser: () => _openImageInBrowser(item.url),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
      floatingActionButton: _buildFloatingActions(context),
    );
  }

  Widget? _buildFloatingActions(BuildContext context) {
    if (!_actionsVisible &&
        !(!_preloadNext && _nearBottom && _nextContent != null)) {
      return null;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (!_preloadNext && _nearBottom && _nextContent != null) ...[
          _buildNextButton(context),
          const SizedBox(height: 10),
        ],
        if (_actionsVisible) ...[
          FloatingActionButton.small(
            heroTag: 'comic-comments',
            onPressed: _comments.isEmpty
                ? null
                : () => showCommentsSheet(
                    context,
                    api: widget.api,
                    comments: _comments,
                  ),
            child: const Icon(Icons.mode_comment_outlined),
          ),
          const SizedBox(height: 10),
          FloatingActionButton.small(
            heroTag: 'comic-contents',
            onPressed: _showContents,
            child: const Icon(Icons.menu_book_outlined),
          ),
        ],
      ],
    );
  }

  Widget _buildContentTrailing(ComicContent item, int index, bool isNext) {
    if (_preloadNext && _isLoadedContent(item)) {
      return const Icon(Icons.check_circle_outline, size: 18);
    }
    if (_preloadNext && isNext && _sameContentUrl(item, _preloadingUrl)) {
      return const SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (_preloadNext &&
        isNext &&
        !_isLoadedContent(item) &&
        _sameContentUrl(item, _preloadFailedUrl)) {
      return const Icon(Icons.error_outline, size: 18);
    }
    return Text(
      '${index + 1}/${_contents.length}',
      maxLines: 1,
      overflow: TextOverflow.visible,
      softWrap: false,
    );
  }

  Widget _buildNextButton(BuildContext context) {
    final next = _nextContent!;
    final canOpen = _canOpenContent(next);
    final label = _preloadNext && !canOpen
        ? _sameContentUrl(next, _preloadingUrl)
              ? '下一话加载中'
              : '下一话未就绪'
        : '下一话';
    return FloatingActionButton.extended(
      heroTag: 'comic-next-content',
      onPressed: canOpen ? () => _openContent(next) : null,
      icon: _preloadNext && _sameContentUrl(next, _preloadingUrl)
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.skip_next_outlined),
      label: Text(label),
    );
  }

  void _enableDirectImages({bool restartLoading = true}) {
    if (_preferDirectImages || !mounted) return;
    setState(() => _preferDirectImages = true);
    if (restartLoading) _startSequentialImageLoading();
  }

  void _markImageFailed(String url) {
    if (!mounted || _imageFailedUrls.contains(url)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _imageBytes.remove(url);
        _imageLoadingUrls.remove(url);
        _imageEnsureQueuedUrls.remove(url);
        _imageFailedUrls.add(url);
      });
    });
  }
}

class _ComicImageRange {
  const _ComicImageRange(this.start, this.end, this.content);

  final int start;
  final int end;
  final ComicContent content;

  bool contains(int index) => index >= start && index < end;

  String get label => '$start-$end:${content.title}';
}

class _ComicReaderAppBarTitle extends StatelessWidget {
  const _ComicReaderAppBarTitle({
    required this.title,
    required this.progressLabel,
  });

  final String title;
  final String progressLabel;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final progressStyle = textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      height: 1.0,
    );
    if (progressLabel.isEmpty) {
      return Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text(
          progressLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: progressStyle,
        ),
      ],
    );
  }
}

class _ScrollAnchor {
  const _ScrollAnchor({
    required this.url,
    required this.topInViewport,
    required this.offsetInsideImage,
  });

  final String url;
  final double topInViewport;
  final double offsetInsideImage;
}

class _MeasureSize extends StatefulWidget {
  const _MeasureSize({
    required this.child,
    required this.onChange,
    required this.onVisible,
    required this.containerKey,
  });

  final Widget child;
  final ValueChanged<Size> onChange;
  final VoidCallback onVisible;
  final GlobalKey containerKey;

  @override
  State<_MeasureSize> createState() => _MeasureSizeState();
}

class _MeasureSizeState extends State<_MeasureSize> {
  Size? _lastSize;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final size = context.size;
      if (size == null || size == _lastSize) return;
      _lastSize = size;
      widget.onChange(size);
      final renderObject = context.findRenderObject();
      if (renderObject is RenderBox && renderObject.hasSize) {
        final viewportHeight = MediaQuery.sizeOf(context).height;
        final top = renderObject.localToGlobal(Offset.zero).dy;
        final bottom = top + renderObject.size.height;
        if (bottom > 0 && top < viewportHeight) {
          widget.onVisible();
        }
      }
    });
    return KeyedSubtree(key: widget.containerKey, child: widget.child);
  }
}

class _ComicPageImage extends StatelessWidget {
  const _ComicPageImage({
    required this.api,
    required this.url,
    required this.bytes,
    required this.loading,
    required this.failed,
    required this.onDecodeError,
    required this.onReload,
    required this.onDirect,
    required this.onOpenInBrowser,
  });

  final GhsApi api;
  final String url;
  final Uint8List? bytes;
  final bool loading;
  final bool failed;
  final VoidCallback onDecodeError;
  final VoidCallback onReload;
  final VoidCallback onDirect;
  final VoidCallback onOpenInBrowser;

  @override
  Widget build(BuildContext context) {
    final bytes = this.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) {
          onDecodeError();
          return _ComicImageFailed(
            onReload: onReload,
            onDirect: onDirect,
            onOpenInBrowser: onOpenInBrowser,
          );
        },
      );
    }
    if (failed) {
      return _ComicImageFailed(
        onReload: onReload,
        onDirect: onDirect,
        onOpenInBrowser: onOpenInBrowser,
      );
    }
    return _ComicImageLoading(
      active: loading,
      onReload: onReload,
      onOpenInBrowser: onOpenInBrowser,
    );
  }
}

class _ComicImageLoading extends StatelessWidget {
  const _ComicImageLoading({
    required this.active,
    required this.onReload,
    required this.onOpenInBrowser,
  });

  final bool active;
  final VoidCallback onReload;
  final VoidCallback onOpenInBrowser;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 220,
      child: ColoredBox(
        color: const Color(0xfff6f6f6),
        child: Center(
          child: active
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.image_outlined,
                      color: Colors.grey.withValues(alpha: 0.45),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: onReload,
                      onLongPress: onOpenInBrowser,
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('加载图片'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ComicImageFailed extends StatelessWidget {
  const _ComicImageFailed({
    required this.onReload,
    required this.onDirect,
    required this.onOpenInBrowser,
  });

  final VoidCallback onReload;
  final VoidCallback onDirect;
  final VoidCallback onOpenInBrowser;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xfff2f2f2),
      child: SizedBox(
        width: double.infinity,
        height: 220,
        child: Center(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: onReload,
                icon: const Icon(Icons.refresh),
                label: const Text('重新加载'),
              ),
              OutlinedButton.icon(
                onPressed: onDirect,
                icon: const Icon(Icons.image_outlined),
                label: const Text('直接加载'),
              ),
              OutlinedButton.icon(
                onPressed: onOpenInBrowser,
                icon: const Icon(Icons.open_in_browser),
                label: const Text('浏览器打开'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComicContentTile extends StatelessWidget {
  const _ComicContentTile({
    required this.title,
    required this.selected,
    required this.enabled,
    required this.trailing,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final bool enabled;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = enabled
        ? selected
              ? scheme.onPrimaryContainer
              : scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.38);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                if (selected) ...[
                  Icon(Icons.play_arrow_rounded, color: foreground, size: 20),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 48,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: trailing,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
