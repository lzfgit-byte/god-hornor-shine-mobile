import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../app_settings.dart';
import '../models.dart';

class GhsApi {
  GhsApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Uint8List> _imageCache = {};
  AppSettings _settings = const AppSettings(
    serverUrl: AppSettings.defaultServerUrl,
    websocketUrl: AppSettings.defaultWebsocketUrl,
    requestTimeoutSeconds: AppSettings.defaultRequestTimeoutSeconds,
    comicImageTimeoutSeconds: AppSettings.defaultComicImageTimeoutSeconds,
  );

  AppSettings get settings => _settings;

  void applySettings(AppSettings settings) {
    _settings = settings;
    _imageCache.clear();
  }

  Uri _uri(String path, [Map<String, String>? params]) {
    final base = _settings.serverUrl.replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base$path').replace(queryParameters: params);
  }

  Future<dynamic> _getJson(String path, [Map<String, String>? params]) async {
    final response = await _get(path, params);
    final body = utf8.decode(response.bodyBytes).trim();
    if (body.isEmpty) return null;
    return jsonDecode(body);
  }

  Future<dynamic> _getJsonNoTimeout(
    String path, [
    Map<String, String>? params,
  ]) async {
    final response = await _getNoTimeout(path, params);
    final body = utf8.decode(response.bodyBytes).trim();
    if (body.isEmpty) return null;
    return jsonDecode(body);
  }

  Future<http.Response> _get(String path, [Map<String, String>? params]) async {
    final response = await _client
        .get(
          _uri(path, params),
          headers: const {'Accept': 'application/json, text/plain, */*'},
        )
        .timeout(_settings.requestTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.reasonPhrase}');
    }
    return response;
  }

  Future<http.Response> _getNoTimeout(
    String path, [
    Map<String, String>? params,
  ]) async {
    final response = await _client.get(
      _uri(path, params),
      headers: const {'Accept': 'application/json, text/plain, */*'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.reasonPhrase}');
    }
    return response;
  }

  Future<List<WebConfig>> listAllWebConfigs() async {
    final json = await _getJson('/listAllWebConfigs');
    final list = json is Map ? json['value'] : json;
    return (list as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => WebConfig.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<WebConfig> getCurrentWebConfig(String webKey) async {
    final json = await _getJson('/getCurrentWebConfig', {'webKey': webKey});
    return WebConfig.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<PageData> getPage(String webKey) async {
    final json = await _getJson('/getPage', {'webKey': webKey});
    return PageData.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<void> setCurrentKey(String webKey) async {
    await _getJson('/setCurrentKeyExp', {'key': webKey});
  }

  Future<PageData> loadPage(String url) async {
    return loadPageCancelable(url);
  }

  Future<PageData> loadPageCancelable(
    String url, {
    GhsRequestCancel? cancel,
  }) async {
    final json = await _getJsonCancelable(
      '/loadPage',
      {'url': url},
      cancel: cancel,
      timeout: _settings.requestTimeout,
    );
    return PageData.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<String> search(String text, GhsItem? item) async {
    final params = <String, String>{'search': text};
    if (item != null) {
      params.addAll(item.toQuery());
    }
    final json = await _getJson('/search', params);
    return '$json';
  }

  Future<DetailData> getDetailPage(GhsItem item) async {
    final json = await getDetailPageCancelable(item);
    return json;
  }

  Future<DetailData> getDetailPageCancelable(
    GhsItem item, {
    GhsRequestCancel? cancel,
  }) async {
    final json = await _getJsonCancelable(
      '/getDetailPage',
      item.toDetailQuery(),
      cancel: cancel,
      timeout: _settings.requestTimeout,
    );
    return DetailData.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<bool> isCollect(GhsItem item) async {
    final json = await _getJson('/isCollect', item.toQuery());
    return json == true || '$json' == 'true';
  }

  Future<void> saveCollect(GhsItem item) async {
    await _get('/saveCollect', item.toQuery());
  }

  Future<void> cancelCollect(GhsItem item) async {
    await _get('/cancelCollect', item.toQuery());
  }

  Future<List<GhsItem>> listCollect(String webKey) async {
    return _entityList('/listCollect', {'webKey': webKey});
  }

  Future<List<GhsItem>> listHistory() async {
    return _entityList('/listHistory');
  }

  Future<List<GhsItem>> _entityList(
    String path, [
    Map<String, String>? params,
  ]) async {
    final json = await _getJson(path, params);
    return (json as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((entity) => jsonDecode('${entity['value'] ?? '{}'}'))
        .whereType<Map>()
        .map((item) => GhsItem.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> clearHtmlCache() =>
      _getJson('/cacheSuffixClean', {'fileSuffix': 'html'});

  Future<Uint8List> imageBytes(String url, {Duration? timeout}) async {
    final key = url.trim();
    if (key.isEmpty) {
      return Uint8List(0);
    }
    final cached = _imageCache[key];
    if (cached != null) {
      return cached;
    }
    if (_isBase64Image(key)) {
      final bytes = base64Decode(_normalizeBase64Image(key));
      _imageCache[key] = bytes;
      return bytes;
    }
    final response = await _client
        .get(_uri('/getImage', {'url': key}))
        .timeout(timeout ?? _settings.requestTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Image HTTP ${response.statusCode}');
    }
    final body = _normalizeBase64Image(utf8.decode(response.bodyBytes));
    final bytes = base64Decode(body);
    _imageCache[key] = bytes;
    return bytes;
  }

  String videoProxy(String url) => _uri('/videoProxy', {'url': url}).toString();

  Future<List<ComicContent>> getContent(String url) async {
    final json = await _getJson('/getContent', {'url': url});
    return (json as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => ComicContent.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<List<ComicImageItem>> getComicImages(String url) async {
    final json = await _getJsonNoTimeout('/getComicIImages', {'url': url});
    return (json as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => ComicImageItem.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> updateCurrentComic(double value) async {
    await _getJson('/updateCurrentComic', {'per': '$value'});
  }

  Future<ComicHistoryInfo?> getCurrentContentUrl() async {
    final json = await _getJson('/getCurrentContentUrl');
    if (json is! Map) return null;
    return ComicHistoryInfo.fromJson(Map<String, dynamic>.from(json));
  }

  Future<List<AnalysisDetailItem>> getAnalysisDetail(AnalysisItem item) async {
    final json = await _getJson('/getAnalysisDetail', item.toQuery());
    return (json as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(
          (item) =>
              AnalysisDetailItem.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList();
  }

  Future<List<DetailItem>> getAnalysisVideoDetail(
    AnalysisDetailItem item,
  ) async {
    final json = await _getJson('/getAnalysisVideoDetail', item.toQuery());
    return (json as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => DetailItem.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<ComicHistoryInfo?> getSeriesCurrentContent() async {
    final json = await _getJson('/getSeriesCurrentContent');
    if (json is! Map) return null;
    return ComicHistoryInfo.fromJson(Map<String, dynamic>.from(json));
  }

  Future<dynamic> _getJsonCancelable(
    String path,
    Map<String, String> params, {
    required Duration timeout,
    GhsRequestCancel? cancel,
  }) async {
    final response = await _getCancelable(
      path,
      params,
      timeout: timeout,
      cancel: cancel,
    );
    final body = utf8.decode(response.bodyBytes).trim();
    if (body.isEmpty) return null;
    return jsonDecode(body);
  }

  Future<http.Response> _getCancelable(
    String path,
    Map<String, String> params, {
    required Duration timeout,
    GhsRequestCancel? cancel,
  }) async {
    final timeoutTimer = Timer(timeout, () => cancel?.cancel());
    try {
      final request = http.AbortableRequest(
        'GET',
        _uri(path, params),
        abortTrigger: cancel?.future,
      );
      request.headers.addAll(const {
        'Accept': 'application/json, text/plain, */*',
      });
      final streamed = await _client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(
        streamed,
      ).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          'HTTP ${response.statusCode}: ${response.reasonPhrase}',
        );
      }
      return response;
    } on TimeoutException {
      cancel?.cancel();
      rethrow;
    } finally {
      timeoutTimer.cancel();
    }
  }
}

class GhsRequestCancel {
  final Completer<void> _completer = Completer<void>();

  Future<void> get future => _completer.future;
  bool get isCanceled => _completer.isCompleted;

  void cancel() {
    if (!_completer.isCompleted) {
      _completer.complete();
    }
  }
}

bool _isBase64Image(String value) {
  final lower = value.trimLeft().toLowerCase();
  return lower.startsWith('data:image/') || lower.startsWith('image/');
}

String _normalizeBase64Image(String value) {
  var body = value.trim();

  if (body.length >= 2 && body.startsWith('"') && body.endsWith('"')) {
    try {
      body = jsonDecode(body) as String;
    } catch (_) {
      body = body.substring(1, body.length - 1);
    }
  }

  body = body.trim();
  final comma = body.indexOf(',');
  if (comma >= 0) {
    body = body.substring(comma + 1);
  } else {
    final marker = body.indexOf('base64');
    if (marker >= 0) {
      body = body.substring(marker + 'base64'.length);
    }
  }

  body = body.trim();
  while (body.startsWith(',') || body.startsWith(':')) {
    body = body.substring(1).trimLeft();
  }

  return body.replaceAll(RegExp(r'\s+'), '');
}
