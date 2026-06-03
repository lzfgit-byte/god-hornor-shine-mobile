import 'dart:async';

import 'package:flutter/material.dart';

import '../app_settings.dart';
import '../api/ghs_api.dart';
import '../models.dart';
import '../services/app_cache_service.dart';
import '../services/ws_message_service.dart';
import '../widgets/item_card.dart';
import '../widgets/menu_icon.dart';
import 'comic_reader_screen.dart';
import 'image_viewer_screen.dart';
import 'series_screen.dart';
import 'video_screen.dart';
import 'ws_log_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.wsService,
    required this.onSettingsChanged,
  });

  final WsMessageService wsService;
  final ValueChanged<AppSettings> onSettingsChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _api = GhsApi();
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  List<WebConfig> _configs = [];
  WebConfig? _config;
  PageData _page = PageData(
    items: const [],
    pagination: const [],
    tags: const [],
  );
  List<GhsItem> _secondaryItems = [];
  AppSettings _settings = const AppSettings(
    serverUrl: AppSettings.defaultServerUrl,
    websocketUrl: AppSettings.defaultWebsocketUrl,
    requestTimeoutSeconds: AppSettings.defaultRequestTimeoutSeconds,
    comicImageTimeoutSeconds: AppSettings.defaultComicImageTimeoutSeconds,
  );
  int _tab = 0;
  bool _loading = true;
  bool _loadingNextPage = false;
  bool _twoColumnLayout = false;
  int? _requestCountdown;
  bool _requestTimedOut = false;
  String _requestMessage = '正在加载';
  Timer? _requestCountdownTimer;
  GhsRequestCancel? _requestCancel;
  String? _error;

  String get _webKey => _config?.key ?? 'hentaiWord';

  String get _menuLabel {
    final name = _config?.name.trim();
    return name == null || name.isEmpty ? '菜单' : name;
  }

  String get _menuIconUrl => _config?.favicon ?? '';

  String get _paginationLabel {
    for (final item in _page.pagination) {
      final title = item.title.trim();
      if (item.isCurrent && title.isNotEmpty) return title;
    }
    return '分页';
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _init();
  }

  Future<void> _init() async {
    final settings = await AppSettings.load();
    if (!mounted) return;
    _api.applySettings(settings);
    setState(() => _settings = settings);
    await _boot();
  }

  @override
  void dispose() {
    _requestCountdownTimer?.cancel();
    _requestCancel?.cancel();
    _scrollController.removeListener(_handleScroll);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (_tab != 0 || _loading || _loadingNextPage) return;
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0 || position.extentAfter > 260) return;
    final next = _nextPaginationItem();
    if (next != null) _loadNextPage(next.url);
  }

  PaginationItem? _nextPaginationItem() {
    final currentIndex = _page.pagination.lastIndexWhere(
      (item) => item.isCurrent,
    );
    if (currentIndex < 0 || currentIndex + 1 >= _page.pagination.length) {
      return null;
    }
    final item = _page.pagination[currentIndex + 1];
    if (item.url.trim().isEmpty || item.title == '...') return null;
    return item;
  }

  Future<void> _loadNextPage(String url) async {
    setState(() => _loadingNextPage = true);
    try {
      final nextPage = await _api.loadPageCancelable(url.trim());
      if (!mounted) return;
      setState(() {
        _page = PageData(
          items: [..._page.items, ...nextPage.items],
          pagination: nextPage.pagination,
          tags: nextPage.tags.isEmpty ? _page.tags : nextPage.tags,
        );
      });
    } catch (error) {
      _toast('$error');
    } finally {
      if (mounted) setState(() => _loadingNextPage = false);
    }
  }

  Future<void> _boot() async {
    await _guarded(() async {
      _configs = await _api.listAllWebConfigs();
      _config = _configs.firstWhere(
        (item) => item.key == 'hentaiWord',
        orElse: () => _configs.first,
      );
      await _loadHome();
    });
  }

  Future<void> _saveSettings(AppSettings settings) async {
    await settings.save();
    _api.applySettings(settings);
    widget.onSettingsChanged(settings);
    if (!mounted) return;
    setState(() => _settings = settings);
    Navigator.maybePop(context);
    await _boot();
  }

  Future<void> _guarded(Future<void> Function() task) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await task();
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadHome() async {
    _resetPageForLoading();
    final homeUrl = _config?.homeUrl.trim() ?? '';
    if (homeUrl.isEmpty) {
      _page = await _api.getPage(_webKey);
    } else {
      await _api.setCurrentKey(_webKey);
      _page = await _api.loadPageCancelable(homeUrl);
    }
    _secondaryItems = [];
    _tab = 0;
    _jumpTop();
  }

  void _resetPageForLoading() {
    final emptyPage = PageData(
      items: const [],
      pagination: const [],
      tags: _page.tags,
    );
    if (mounted) {
      setState(() {
        _page = emptyPage;
        _secondaryItems = [];
        _tab = 0;
      });
    } else {
      _page = emptyPage;
      _secondaryItems = [];
      _tab = 0;
    }
  }

  Future<void> _loadUrl(String url) async {
    if (url.trim().isEmpty) return;
    await _runCancelablePageRequest(
      message: '正在加载页面',
      task: (cancel) async {
        _resetPageForLoading();
        _page = await _api.loadPageCancelable(url.trim(), cancel: cancel);
      },
      onSuccess: () {
        _tab = 0;
        _jumpTop();
      },
    );
  }

  Future<void> _search() async {
    final text = _searchController.text.trim();
    if (text.isEmpty) return;
    await _runCancelablePageRequest(
      message: '正在搜索',
      task: (cancel) async {
        final url = await _api.search(
          text,
          _page.items.isEmpty ? null : _page.items.first,
        );
        if (cancel.isCanceled) return;
        _resetPageForLoading();
        _page = await _api.loadPageCancelable(url, cancel: cancel);
      },
      onSuccess: () {
        _tab = 0;
        _jumpTop();
      },
    );
  }

  Future<void> _openDetail(GhsItem item) async {
    final cancel = _showRequestCountdown('正在加载详情');
    try {
      final detail = await _api.getDetailPageCancelable(item, cancel: cancel);
      if (!mounted) return;
      _hideRequestCountdown();
      if (detail.detailType == 'image') {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ImageViewerScreen(api: _api, images: detail.details),
          ),
        );
      } else if (detail.detailType == 'mp4' || detail.detailType == 'm3u8') {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => VideoScreen(
              api: _api,
              title: item.title,
              details: detail.details,
            ),
          ),
        );
      } else if (detail.detailType == 'comic') {
        final url = detail.details.isEmpty ? '' : detail.details.first.url;
        if (url.isEmpty) {
          _toast('漫画目录地址为空');
          return;
        }
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ComicReaderScreen(api: _api, title: item.title, url: url),
          ),
        );
      } else if (detail.detailType == 'series') {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                SeriesScreen(api: _api, title: item.title, detail: detail),
          ),
        );
      } else {
        _toast('暂不支持的详情类型：${detail.detailType}');
      }
    } catch (error) {
      if (!mounted) return;
      _hideRequestCountdown();
      if (_isRequestTimeout(error)) {
        _toast('详情请求超时');
      } else if (cancel.isCanceled) {
        _toast('已取消详情请求');
      } else {
        _toast('$error');
      }
    }
  }

  Future<void> _runCancelablePageRequest({
    required String message,
    required Future<void> Function(GhsRequestCancel cancel) task,
    required VoidCallback onSuccess,
  }) async {
    final cancel = _showRequestCountdown(message);
    try {
      await task(cancel);
      if (!mounted || cancel.isCanceled) return;
      _hideRequestCountdown();
      onSuccess();
    } catch (error) {
      if (!mounted) return;
      _hideRequestCountdown();
      if (_isRequestTimeout(error)) {
        _toast('页面请求超时');
      } else if (cancel.isCanceled) {
        _toast('已取消页面请求');
      } else {
        _toast('$error');
      }
    }
  }

  GhsRequestCancel _showRequestCountdown(String message) {
    _requestCountdownTimer?.cancel();
    _requestCancel?.cancel();
    final cancel = GhsRequestCancel();
    _requestCancel = cancel;
    setState(() {
      _requestCountdown = _settings.requestTimeoutSeconds;
      _requestTimedOut = false;
      _requestMessage = message;
    });
    _requestCountdownTimer = Timer.periodic(const Duration(seconds: 1), (
      timer,
    ) {
      final current = _requestCountdown;
      if (!mounted || current == null) {
        timer.cancel();
        return;
      }
      if (current <= 1) {
        _requestTimedOut = true;
        cancel.cancel();
        _hideRequestCountdown();
        timer.cancel();
        return;
      }
      setState(() => _requestCountdown = current - 1);
    });
    return cancel;
  }

  void _hideRequestCountdown() {
    _requestCountdownTimer?.cancel();
    _requestCountdownTimer = null;
    _requestCancel = null;
    if (mounted && _requestCountdown != null) {
      setState(() => _requestCountdown = null);
    }
  }

  void _cancelRequest() {
    _requestCancel?.cancel();
    _hideRequestCountdown();
  }

  bool _isRequestTimeout(Object error) {
    return _requestTimedOut || error is TimeoutException;
  }

  Future<void> _selectTab(int index) async {
    setState(() {
      _tab = index;
      if (index == 1 || index == 2) {
        _secondaryItems = [];
      }
    });
    _jumpTop(animate: false);
    if (index == 1) {
      await _guarded(
        () async => _secondaryItems = await _api.listCollect(_webKey),
      );
    } else if (index == 2) {
      await _guarded(() async => _secondaryItems = await _api.listHistory());
    }
    _jumpTop(animate: false);
  }

  void _removeCollectedItem(GhsItem item) {
    setState(() {
      _secondaryItems = _secondaryItems
          .where((current) => current.jumpUrl != item.jumpUrl)
          .toList();
    });
    _syncCollects(removedItem: item);
  }

  Future<void> _syncCollects({GhsItem? removedItem}) async {
    try {
      if (removedItem != null) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final items = await _api.listCollect(_webKey);
      if (mounted && _tab == 1) {
        if (removedItem != null &&
            items.any((item) => item.jumpUrl == removedItem.jumpUrl)) {
          return;
        }
        setState(() => _secondaryItems = items);
      }
    } catch (_) {}
  }

  Future<void> _refreshCache() async {
    await _guarded(() async {
      await _api.clearHtmlCache();
      await _loadHome();
    });
  }

  void _jumpTop({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        if (animate) {
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        } else {
          _scrollController.jumpTo(0);
        }
      }
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      drawerEdgeDragWidth: 72,
      drawer: _SettingsDrawer(
        settings: _settings,
        wsService: widget.wsService,
        onSave: _saveSettings,
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _TopBar(
                  api: _api,
                  controller: _searchController,
                  menuLabel: _menuLabel,
                  menuIconUrl: _menuIconUrl,
                  paginationLabel: _paginationLabel,
                  onSettings: () => _scaffoldKey.currentState?.openDrawer(),
                  onSearch: _search,
                  onMenu: _showMenu,
                  onPagination: _showPagination,
                  showLayoutToggle: _tab != 3,
                  twoColumnLayout: _twoColumnLayout,
                  onToggleLayout: _toggleLayout,
                ),
                Expanded(child: _buildBody()),
              ],
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_requestCountdown != null)
              _DetailCountdownOverlay(
                message: _requestMessage,
                seconds: _requestCountdown!,
                onCancel: _cancelRequest,
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        mini: true,
        onPressed: _refreshCache,
        child: const Icon(Icons.refresh),
      ),
      bottomNavigationBar: NavigationBar(
        height: 58,
        selectedIndex: _tab,
        onDestinationSelected: _selectTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.search),
            selectedIcon: Icon(Icons.star),
            label: '收藏',
          ),
          NavigationDestination(
            icon: Icon(Icons.group_outlined),
            selectedIcon: Icon(Icons.history),
            label: '历史',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.sell),
            label: '标签',
          ),
        ],
      ),
    );
  }

  void _toggleLayout() {
    setState(() => _twoColumnLayout = !_twoColumnLayout);
  }

  Widget _buildBody() {
    if (_error != null && _page.items.isEmpty && _secondaryItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off, size: 42, color: Colors.grey),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _boot, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (_tab == 3) {
      return _TagsView(
        controller: _scrollController,
        tags: _page.tags,
        onTap: (tag) => _loadUrl(tag.url),
      );
    }
    final items = _tab == 0 ? _page.items : _secondaryItems;
    if (!_loading && items.isEmpty) {
      return const Center(
        child: Text('暂无数据', style: TextStyle(color: Colors.grey)),
      );
    }
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(5, 4, 5, 72),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _twoColumnLayout ? 2 : 1,
        mainAxisSpacing: _twoColumnLayout ? 2 : 8,
        crossAxisSpacing: _twoColumnLayout ? 2 : 0,
        childAspectRatio: _cardAspectRatio(twoColumn: _twoColumnLayout),
      ),
      itemCount: items.length + (_loadingNextPage && _tab == 0 ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return const Center(
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        final item = items[index];
        return ItemCard(
          key: ValueKey(item.jumpUrl),
          api: _api,
          item: item,
          initialCollected: _tab == 1,
          onOpen: () => _openDetail(item),
          onCollectChanged: (collected) {
            if (_tab == 1 && !collected) {
              _removeCollectedItem(item);
            }
          },
        );
      },
    );
  }

  double _cardAspectRatio({required bool twoColumn}) {
    final config = _config;
    final imageRatio = config == null
        ? 220 / 147
        : config.pixelWidth / config.pixelHeight;
    if (twoColumn) return imageRatio / 1.24;
    return imageRatio / 1.08;
  }

  void _showMenu() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return _SiteMenuSheet(
          api: _api,
          configs: _configs,
          currentKey: _webKey,
          onSelect: (item) async {
            Navigator.pop(context);
            await _guarded(() async {
              _config = item;
              await _loadHome();
            });
          },
        );
      },
    );
  }

  void _showPagination() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: _page.pagination.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final item = _page.pagination[index];
            return ListTile(
              dense: true,
              title: Center(child: Text(item.title)),
              selected: item.isCurrent,
              enabled: item.url.isNotEmpty,
              onTap: item.url.isEmpty
                  ? null
                  : () {
                      Navigator.pop(context);
                      _loadUrl(item.url);
                    },
            );
          },
        );
      },
    );
  }
}

class _SiteMenuSheet extends StatefulWidget {
  const _SiteMenuSheet({
    required this.api,
    required this.configs,
    required this.currentKey,
    required this.onSelect,
  });

  final GhsApi api;
  final List<WebConfig> configs;
  final String currentKey;
  final Future<void> Function(WebConfig item) onSelect;

  @override
  State<_SiteMenuSheet> createState() => _SiteMenuSheetState();
}

class _SiteMenuSheetState extends State<_SiteMenuSheet> {
  final _controller = TextEditingController();
  String _keyword = '';

  List<WebConfig> get _filteredConfigs {
    final keyword = _keyword.trim().toLowerCase();
    if (keyword.isEmpty) return widget.configs;
    return widget.configs.where((item) {
      return item.name.toLowerCase().contains(keyword) ||
          item.key.toLowerCase().contains(keyword);
    }).toList();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final items = _filteredConfigs;
    final currentName = widget.configs
        .where((item) => item.key == widget.currentKey)
        .map((item) => item.name)
        .firstOrNull;

    return FractionallySizedBox(
      heightFactor: 0.86,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('选择站点', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 3),
                        Text(
                          '共 ${widget.configs.length} 个站点'
                          '${currentName == null ? '' : ' · 当前 $currentName'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 42,
                child: TextField(
                  controller: _controller,
                  onChanged: (value) => setState(() => _keyword = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: '搜索站点',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: _keyword.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '清空',
                            onPressed: () {
                              _controller.clear();
                              setState(() => _keyword = '');
                            },
                            icon: const Icon(Icons.close, size: 18),
                          ),
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    filled: true,
                    fillColor: colors.surfaceContainerHighest.withValues(
                      alpha: 0.55,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          '没有匹配的站点',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final crossAxisCount = constraints.maxWidth >= 620
                              ? 3
                              : 2;
                          return GridView.builder(
                            padding: const EdgeInsets.only(bottom: 8),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 2.85,
                                ),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];
                              return _SiteMenuTile(
                                api: widget.api,
                                item: item,
                                selected: item.key == widget.currentKey,
                                onTap: () => widget.onSelect(item),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SiteMenuTile extends StatelessWidget {
  const _SiteMenuTile({
    required this.api,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final GhsApi api;
  final WebConfig item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final borderColor = selected ? colors.primary : colors.outlineVariant;
    final backgroundColor = selected
        ? colors.primaryContainer.withValues(alpha: 0.55)
        : colors.surfaceContainerLow;
    final foregroundColor = selected
        ? colors.onPrimaryContainer
        : colors.onSurface;

    return Material(
      color: backgroundColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 28,
                child: Center(
                  child: MenuIcon(api: api, url: item.favicon),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foregroundColor,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    height: 1.15,
                  ),
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 6),
                Icon(Icons.check_circle, size: 18, color: colors.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailCountdownOverlay extends StatelessWidget {
  const _DetailCountdownOverlay({
    required this.message,
    required this.seconds,
    required this.onCancel,
  });

  final String message;
  final int seconds;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.38),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 18,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(
                    dimension: 30,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '$message $seconds 秒',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: onCancel,
                    icon: const Icon(Icons.close),
                    label: const Text('取消'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsDrawer extends StatefulWidget {
  const _SettingsDrawer({
    required this.settings,
    required this.wsService,
    required this.onSave,
  });

  final AppSettings settings;
  final WsMessageService wsService;
  final ValueChanged<AppSettings> onSave;

  @override
  State<_SettingsDrawer> createState() => _SettingsDrawerState();
}

class _SettingsDrawerState extends State<_SettingsDrawer> {
  final _cacheService = AppCacheService();
  late final TextEditingController _serverController;
  late final TextEditingController _websocketController;
  late final TextEditingController _timeoutController;
  late final TextEditingController _comicImageTimeoutController;
  AppCacheInfo? _cacheInfo;
  bool _cacheBusy = false;

  @override
  void initState() {
    super.initState();
    _serverController = TextEditingController(text: widget.settings.serverUrl);
    _websocketController = TextEditingController(
      text: widget.settings.websocketUrl,
    );
    _timeoutController = TextEditingController(
      text: '${widget.settings.requestTimeoutSeconds}',
    );
    _comicImageTimeoutController = TextEditingController(
      text: '${widget.settings.comicImageTimeoutSeconds}',
    );
    _refreshCacheInfo();
  }

  @override
  void dispose() {
    _serverController.dispose();
    _websocketController.dispose();
    _timeoutController.dispose();
    _comicImageTimeoutController.dispose();
    super.dispose();
  }

  void _save() {
    final server = _serverController.text.trim();
    final websocket = _websocketController.text.trim();
    final timeout = int.tryParse(_timeoutController.text.trim());
    final comicImageTimeout = int.tryParse(
      _comicImageTimeoutController.text.trim(),
    );
    if (server.isEmpty || Uri.tryParse(server)?.hasScheme != true) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入有效的后台地址')));
      return;
    }
    if (websocket.isEmpty || Uri.tryParse(websocket)?.hasScheme != true) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入有效的 WS 地址')));
      return;
    }
    widget.onSave(
      AppSettings(
        serverUrl: server,
        websocketUrl: websocket,
        requestTimeoutSeconds:
            (timeout ?? AppSettings.defaultRequestTimeoutSeconds).clamp(5, 180),
        comicImageTimeoutSeconds:
            (comicImageTimeout ?? AppSettings.defaultComicImageTimeoutSeconds)
                .clamp(3, 120),
      ),
    );
  }

  void _reset() {
    setState(() {
      _serverController.text = AppSettings.defaultServerUrl;
      _websocketController.text = AppSettings.defaultWebsocketUrl;
      _timeoutController.text = '${AppSettings.defaultRequestTimeoutSeconds}';
      _comicImageTimeoutController.text =
          '${AppSettings.defaultComicImageTimeoutSeconds}';
    });
  }

  Future<void> _refreshCacheInfo() async {
    setState(() => _cacheBusy = true);
    final info = await _cacheService.inspect();
    if (!mounted) return;
    setState(() {
      _cacheInfo = info;
      _cacheBusy = false;
    });
  }

  Future<void> _clearCache() async {
    setState(() => _cacheBusy = true);
    await _cacheService.clear();
    final info = await _cacheService.inspect();
    if (!mounted) return;
    setState(() {
      _cacheInfo = info;
      _cacheBusy = false;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('缓存已清理')));
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Text('应用配置', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 18),
            TextField(
              controller: _serverController,
              decoration: const InputDecoration(
                labelText: '后台 Server 地址',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _websocketController,
              decoration: const InputDecoration(
                labelText: '后台 WS 地址',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _timeoutController,
              decoration: const InputDecoration(
                labelText: '请求时长限制（秒）',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _comicImageTimeoutController,
              decoration: const InputDecoration(
                labelText: '漫画图片加载超时（秒）',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('保存'),
            ),
            TextButton.icon(
              onPressed: _reset,
              icon: const Icon(Icons.restart_alt),
              label: const Text('恢复默认'),
            ),
            const Divider(height: 28),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cleaning_services_outlined),
              title: const Text('清理 App 缓存'),
              subtitle: Text(
                _cacheInfo == null
                    ? '正在计算缓存占用'
                    : '${_formatBytes(_cacheInfo!.bytes)} · 播放记录 ${_cacheInfo!.playbackRecordCount} 条',
              ),
              trailing: _cacheBusy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TextButton(onPressed: _clearCache, child: const Text('清理')),
              onTap: _cacheBusy ? null : _refreshCacheInfo,
            ),
            const Divider(height: 28),
            AnimatedBuilder(
              animation: widget.wsService,
              builder: (context, _) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    widget.wsService.connected
                        ? Icons.wifi_tethering
                        : Icons.wifi_tethering_off,
                  ),
                  title: const Text('后台消息'),
                  subtitle: Text(
                    widget.wsService.connected ? 'WS 已连接' : 'WS 未连接',
                  ),
                  trailing: Badge.count(
                    count: widget.wsService.messages.length,
                    isLabelVisible: widget.wsService.messages.isNotEmpty,
                    child: const Icon(Icons.chevron_right),
                  ),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => WsLogScreen(service: widget.wsService),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  return '${(mb / 1024).toStringAsFixed(1)} GB';
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.api,
    required this.controller,
    required this.menuLabel,
    required this.menuIconUrl,
    required this.paginationLabel,
    required this.onSettings,
    required this.onSearch,
    required this.onMenu,
    required this.onPagination,
    required this.showLayoutToggle,
    required this.twoColumnLayout,
    required this.onToggleLayout,
  });

  final GhsApi api;
  final TextEditingController controller;
  final String menuLabel;
  final String menuIconUrl;
  final String paginationLabel;
  final VoidCallback onSettings;
  final VoidCallback onSearch;
  final VoidCallback onMenu;
  final VoidCallback onPagination;
  final bool showLayoutToggle;
  final bool twoColumnLayout;
  final VoidCallback onToggleLayout;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          IconButton(
            tooltip: '配置',
            visualDensity: VisualDensity.compact,
            onPressed: onSettings,
            icon: const Icon(Icons.settings_outlined, size: 20),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.zero,
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: controller,
                  onSubmitted: (_) => onSearch(),
                  textAlignVertical: TextAlignVertical.center,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '请输入',
                    prefixIcon: Icon(Icons.search, size: 18),
                    prefixIconConstraints: BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                  ),
                ),
              ),
            ),
          ),
          _MenuTopBarButton(
            api: api,
            label: menuLabel,
            iconUrl: menuIconUrl,
            onPressed: onMenu,
          ),
          if (showLayoutToggle)
            IconButton(
              tooltip: twoColumnLayout ? '切换单列' : '切换双列',
              visualDensity: VisualDensity.compact,
              onPressed: onToggleLayout,
              icon: Icon(
                twoColumnLayout
                    ? Icons.view_stream_outlined
                    : Icons.grid_view_outlined,
                size: 20,
              ),
            ),
          _TopBarButton(label: paginationLabel, onPressed: onPagination),
        ],
      ),
    );
  }
}

class _MenuTopBarButton extends StatelessWidget {
  const _MenuTopBarButton({
    required this.api,
    required this.label,
    required this.iconUrl,
    required this.onPressed,
  });

  final GhsApi api;
  final String label;
  final String iconUrl;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 112),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MenuIcon(api: api, url: iconUrl),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBarButton extends StatelessWidget {
  const _TopBarButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 84),
      child: TextButton(
        onPressed: onPressed,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _TagsView extends StatelessWidget {
  const _TagsView({
    required this.controller,
    required this.tags,
    required this.onTap,
  });

  final ScrollController controller;
  final List<GhsTagInfo> tags;
  final ValueChanged<GhsTagInfo> onTap;

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) {
      return const Center(
        child: Text('暂无标签', style: TextStyle(color: Colors.grey)),
      );
    }
    return SingleChildScrollView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 72),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: tags.map((tag) {
          final title = tag.title.trim();
          if (tag.url.isEmpty || title.isEmpty || title.startsWith('---')) {
            return const SizedBox.shrink();
          }
          return ActionChip(
            label: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            onPressed: () => onTap(tag),
            backgroundColor: const Color(0xfffff7e8),
            labelStyle: const TextStyle(color: Color(0xffb26a00), fontSize: 12),
            side: const BorderSide(color: Color(0xffffe0a3)),
          );
        }).toList(),
      ),
    );
  }
}
