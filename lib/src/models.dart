class WebConfig {
  WebConfig({
    required this.key,
    required this.name,
    required this.homeUrl,
    required this.imgWidth,
    required this.imgHeight,
  });

  final String key;
  final String name;
  final String homeUrl;
  final String imgWidth;
  final String imgHeight;

  factory WebConfig.fromJson(Map<String, dynamic> json) {
    return WebConfig(
      key: '${json['key'] ?? ''}',
      name: '${json['name'] ?? json['key'] ?? ''}',
      homeUrl: '${json['homeUrl'] ?? ''}',
      imgWidth: '${json['imgWidth'] ?? '220px'}',
      imgHeight: '${json['imgHeight'] ?? '147px'}',
    );
  }

  int get pixelWidth => _readPx(imgWidth, 220);
  int get pixelHeight => _readPx(imgHeight, 147);
}

class GhsItem {
  GhsItem({
    required this.jumpUrl,
    required this.title,
    required this.coverImg,
    required this.type,
    required this.renderType,
    required this.tags,
  });

  final String jumpUrl;
  final String title;
  final String coverImg;
  final String type;
  final String renderType;
  final List<GhsTagInfo> tags;

  factory GhsItem.fromJson(Map<String, dynamic> json) {
    return GhsItem(
      jumpUrl: '${json['jumpUrl'] ?? ''}',
      title: '${json['title'] ?? ''}',
      coverImg: '${json['coverImg'] ?? ''}',
      type: '${json['type'] ?? ''}',
      renderType: '${json['renderType'] ?? 'normal'}',
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((tag) => GhsTagInfo.fromJson(Map<String, dynamic>.from(tag)))
          .toList(),
    );
  }

  Map<String, String> toQuery() {
    final result = <String, String>{
      'item[jumpUrl]': jumpUrl,
      'item[title]': title,
      'item[coverImg]': coverImg,
      'item[type]': type,
      'item[renderType]': renderType,
    };
    for (var i = 0; i < tags.length; i++) {
      result['item[tags][$i][title]'] = tags[i].title;
    }
    return result;
  }
}

class GhsTagInfo {
  GhsTagInfo({required this.title, required this.url});

  final String title;
  final String url;

  factory GhsTagInfo.fromJson(Map<String, dynamic> json) {
    return GhsTagInfo(
      title: '${json['title'] ?? ''}',
      url: '${json['url'] ?? ''}',
    );
  }
}

class PaginationItem {
  PaginationItem({
    required this.title,
    required this.url,
    required this.isCurrent,
  });

  final String title;
  final String url;
  final bool isCurrent;

  factory PaginationItem.fromJson(Map<String, dynamic> json) {
    return PaginationItem(
      title: '${json['title'] ?? ''}',
      url: '${json['url'] ?? ''}',
      isCurrent: json['isCurrent'] == true,
    );
  }
}

class PageData {
  PageData({required this.items, required this.pagination, required this.tags});

  final List<GhsItem> items;
  final List<PaginationItem> pagination;
  final List<GhsTagInfo> tags;

  factory PageData.fromJson(Map<String, dynamic> json) {
    return PageData(
      items: (json['items'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => GhsItem.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      pagination: (json['pagination'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(
            (item) => PaginationItem.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((tag) => GhsTagInfo.fromJson(Map<String, dynamic>.from(tag)))
          .toList(),
    );
  }
}

class DetailData {
  DetailData({required this.detailType, required this.details});

  final String detailType;
  final List<DetailItem> details;

  factory DetailData.fromJson(Map<String, dynamic> json) {
    return DetailData(
      detailType: '${json['detailType'] ?? ''}',
      details: (json['details'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => DetailItem.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
    );
  }
}

class DetailItem {
  DetailItem({
    required this.type,
    required this.url,
    required this.fullUrl,
    required this.title,
    required this.quality,
  });

  final String type;
  final String url;
  final String fullUrl;
  final String title;
  final String quality;

  factory DetailItem.fromJson(Map<String, dynamic> json) {
    return DetailItem(
      type: '${json['type'] ?? ''}',
      url: '${json['url'] ?? ''}',
      fullUrl: '${json['fullUrl'] ?? ''}',
      title: '${json['title'] ?? ''}',
      quality: '${json['quality'] ?? json['name'] ?? ''}',
    );
  }
}

int _readPx(String value, int fallback) {
  final match = RegExp(r'\d+').firstMatch(value);
  return int.tryParse(match?.group(0) ?? '') ?? fallback;
}
