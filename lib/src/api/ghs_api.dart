import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models.dart';

class GhsApi {
  GhsApi({http.Client? client}) : _client = client ?? http.Client();

  static const String baseUrl = 'http://192.168.31.154:4000';

  final http.Client _client;
  final Map<String, Uint8List> _imageCache = {};

  Uri _uri(String path, [Map<String, String>? params]) {
    return Uri.parse('$baseUrl$path').replace(queryParameters: params);
  }

  Future<dynamic> _getJson(String path, [Map<String, String>? params]) async {
    final response = await _client
        .get(
          _uri(path, params),
          headers: const {'Accept': 'application/json, text/plain, */*'},
        )
        .timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.reasonPhrase}');
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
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

  Future<PageData> loadPage(String url) async {
    final json = await _getJson('/loadPage', {'url': url});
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
    final json = await _getJson('/getDetailPage', item.toQuery());
    return DetailData.fromJson(Map<String, dynamic>.from(json as Map));
  }

  Future<bool> isCollect(GhsItem item) async {
    final json = await _getJson('/isCollect', item.toQuery());
    return json == true || '$json' == 'true';
  }

  Future<void> saveCollect(GhsItem item) async {
    await _getJson('/saveCollect', item.toQuery());
  }

  Future<void> cancelCollect(GhsItem item) async {
    await _getJson('/cancelCollect', item.toQuery());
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

  Future<Uint8List> imageBytes(String url) async {
    if (url.isEmpty) {
      return Uint8List(0);
    }
    final cached = _imageCache[url];
    if (cached != null) {
      return cached;
    }
    final response = await _client
        .get(_uri('/getImage', {'url': url}))
        .timeout(const Duration(seconds: 35));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Image HTTP ${response.statusCode}');
    }
    var body = utf8.decode(response.bodyBytes);
    final comma = body.indexOf(',');
    if (comma >= 0) {
      body = body.substring(comma + 1);
    }
    final bytes = base64Decode(body);
    _imageCache[url] = bytes;
    return bytes;
  }

  String videoProxy(String url) => _uri('/videoProxy', {'url': url}).toString();
}
