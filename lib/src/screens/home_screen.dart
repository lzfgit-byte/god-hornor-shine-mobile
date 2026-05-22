import 'package:flutter/material.dart';

import '../api/ghs_api.dart';
import '../models.dart';
import '../widgets/item_card.dart';
import 'image_viewer_screen.dart';
import 'video_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _api = GhsApi();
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
  int _tab = 0;
  bool _loading = true;
  String? _error;

  String get _webKey => _config?.key ?? 'hentaiWord';

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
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
    _page = await _api.getPage(_webKey);
    _secondaryItems = [];
    _tab = 0;
    _jumpTop();
  }

  Future<void> _loadUrl(String url) async {
    if (url.trim().isEmpty) return;
    await _guarded(() async {
      _page = await _api.loadPage(url.trim());
      _tab = 0;
      _jumpTop();
    });
  }

  Future<void> _search() async {
    final text = _searchController.text.trim();
    if (text.isEmpty) return;
    await _guarded(() async {
      final url = await _api.search(
        text,
        _page.items.isEmpty ? null : _page.items.first,
      );
      _page = await _api.loadPage(url);
      _tab = 0;
      _jumpTop();
    });
  }

  Future<void> _openDetail(GhsItem item) async {
    await _guardedOverlay(() async {
      final detail = await _api.getDetailPage(item);
      if (!mounted) return;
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
      } else {
        _toast('暂不支持的详情类型：${detail.detailType}');
      }
    });
  }

  Future<void> _guardedOverlay(Future<void> Function() task) async {
    setState(() => _loading = true);
    try {
      await task();
    } catch (error) {
      _toast('$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectTab(int index) async {
    setState(() => _tab = index);
    if (index == 1) {
      await _guarded(
        () async => _secondaryItems = await _api.listCollect(_webKey),
      );
    } else if (index == 2) {
      await _guarded(() async => _secondaryItems = await _api.listHistory());
    }
  }

  Future<void> _refreshCache() async {
    await _guarded(() async {
      await _api.clearHtmlCache();
      await _loadHome();
    });
  }

  void _jumpTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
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
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _TopBar(
                  controller: _searchController,
                  onSearch: _search,
                  onMenu: _showMenu,
                  onPagination: _showPagination,
                ),
                Expanded(child: _buildBody()),
              ],
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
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
      return _TagsView(tags: _page.tags, onTap: (tag) => _loadUrl(tag.url));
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
        crossAxisCount: 2,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
        childAspectRatio: _cardAspectRatio(),
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return ItemCard(
          api: _api,
          item: item,
          showRemove: _tab == 1,
          onOpen: () => _openDetail(item),
          onCollectChanged: () {
            if (_tab == 1) _selectTab(1);
          },
        );
      },
    );
  }

  double _cardAspectRatio() {
    final config = _config;
    if (config == null) return 0.78;
    final imageRatio = config.pixelWidth / config.pixelHeight;
    return imageRatio / 1.24;
  }

  void _showMenu() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: _configs.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final item = _configs[index];
            return ListTile(
              dense: true,
              leading: const Icon(Icons.image_outlined),
              title: Text(item.name),
              selected: item.key == _webKey,
              onTap: () async {
                Navigator.pop(context);
                await _guarded(() async {
                  _config = item;
                  await _loadHome();
                });
              },
            );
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

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.controller,
    required this.onSearch,
    required this.onMenu,
    required this.onPagination,
  });

  final TextEditingController controller;
  final VoidCallback onSearch;
  final VoidCallback onMenu;
  final VoidCallback onPagination;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: TextField(
                controller: controller,
                onSubmitted: (_) => onSearch(),
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '请输入',
                  prefixIcon: Icon(Icons.search, size: 18),
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
          TextButton(onPressed: onMenu, child: const Text('菜单')),
          TextButton(onPressed: onPagination, child: const Text('分页')),
        ],
      ),
    );
  }
}

class _TagsView extends StatelessWidget {
  const _TagsView({required this.tags, required this.onTap});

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
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: tags.map((tag) {
          if (tag.url.isEmpty || tag.title.startsWith('---')) {
            return const SizedBox.shrink();
          }
          return ActionChip(
            label: Text(
              tag.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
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
