class WebConfig {
  WebConfig({
    required this.key,
    required this.name,
    required this.homeUrl,
    required this.favicon,
    required this.imgWidth,
    required this.imgHeight,
  });

  final String key;
  final String name;
  final String homeUrl;
  final String favicon;
  final String imgWidth;
  final String imgHeight;

  factory WebConfig.fromJson(Map<String, dynamic> json) {
    return WebConfig(
      key: '${json['key'] ?? ''}',
      name: '${json['name'] ?? json['key'] ?? ''}'.trim(),
      homeUrl: '${json['homeUrl'] ?? ''}',
      favicon: '${json['favicon'] ?? ''}',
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
      title: '${json['title'] ?? ''}'.trim(),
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

  Map<String, String> toDetailQuery() {
    final result = <String, String>{
      'item[jumpUrl]': jumpUrl,
      'item[title]': title,
      'item[type]': type,
      'item[renderType]': renderType,
    };
    if (!_isBase64Image(coverImg)) {
      result['item[coverImg]'] = coverImg;
    }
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
      title: '${json['title'] ?? ''}'.trim(),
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
      title: '${json['title'] ?? ''}'.trim(),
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
  DetailData({
    required this.detailType,
    required this.details,
    required this.analysis,
  });

  final String detailType;
  final List<DetailItem> details;
  final List<AnalysisItem> analysis;

  factory DetailData.fromJson(Map<String, dynamic> json) {
    return DetailData(
      detailType: '${json['detailType'] ?? ''}',
      details: (json['details'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => DetailItem.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      analysis: (json['analysis'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => AnalysisItem.fromJson(Map<String, dynamic>.from(item)))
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
    required this.comments,
  });

  final String type;
  final String url;
  final String fullUrl;
  final String title;
  final String quality;
  final List<GhsComment> comments;

  factory DetailItem.fromJson(Map<String, dynamic> json) {
    return DetailItem(
      type: '${json['type'] ?? ''}',
      url: '${json['url'] ?? ''}',
      fullUrl: '${json['fullUrl'] ?? ''}',
      title: '${json['title'] ?? ''}'.trim(),
      quality: '${json['quality'] ?? json['name'] ?? ''}'.trim(),
      comments: (json['comments'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => GhsComment.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
    );
  }
}

class GhsComment {
  GhsComment({
    required this.datetime,
    required this.comment,
    required this.image,
  });

  final String datetime;
  final String comment;
  final String image;

  factory GhsComment.fromJson(Map<String, dynamic> json) {
    return GhsComment(
      datetime: '${json['datetime'] ?? ''}'.trim(),
      comment: '${json['comment'] ?? ''}'.trim(),
      image: '${json['image'] ?? ''}',
    );
  }
}

class ComicContent {
  ComicContent({
    required this.title,
    required this.url,
    required this.isCurrent,
  });

  final String title;
  final String url;
  final bool isCurrent;

  factory ComicContent.fromJson(Map<String, dynamic> json) {
    return ComicContent(
      title: '${json['title'] ?? ''}'.trim(),
      url: '${json['url'] ?? ''}',
      isCurrent: json['isCurrent'] == true,
    );
  }
}

class ComicImageItem {
  ComicImageItem({required this.url, required this.comments});

  final String url;
  final List<GhsComment> comments;

  factory ComicImageItem.fromJson(Map<String, dynamic> json) {
    final extra = json['extra'];
    return ComicImageItem(
      url: '${json['url'] ?? ''}',
      comments: (extra as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => GhsComment.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
    );
  }
}

class AnalysisItem {
  AnalysisItem({required this.url, required this.title, required this.total});

  final String url;
  final String title;
  final int total;

  factory AnalysisItem.fromJson(Map<String, dynamic> json) {
    return AnalysisItem(
      url: '${json['url'] ?? ''}',
      title: '${json['title'] ?? ''}'.trim(),
      total: int.tryParse('${json['total'] ?? 0}') ?? 0,
    );
  }

  Map<String, String> toQuery() {
    return {'item[url]': url, 'item[title]': title, 'item[total]': '$total'};
  }
}

class AnalysisDetailItem {
  AnalysisDetailItem({required this.url, required this.title});

  final String url;
  final String title;

  factory AnalysisDetailItem.fromJson(Map<String, dynamic> json) {
    return AnalysisDetailItem(
      url: '${json['url'] ?? ''}',
      title: '${json['title'] ?? ''}'.trim(),
    );
  }

  Map<String, String> toQuery() {
    return {'item[url]': url, 'item[title]': title};
  }
}

class ComicHistoryInfo {
  ComicHistoryInfo({
    required this.detailUrl,
    required this.contentUrl,
    required this.currentImage,
  });

  final String detailUrl;
  final String contentUrl;
  final double currentImage;

  factory ComicHistoryInfo.fromJson(Map<String, dynamic> json) {
    return ComicHistoryInfo(
      detailUrl: '${json['detailUrl'] ?? ''}',
      contentUrl: '${json['contentUrl'] ?? ''}',
      currentImage: double.tryParse('${json['currentImage'] ?? 0}') ?? 0,
    );
  }
}

int _readPx(String value, int fallback) {
  final match = RegExp(r'\d+').firstMatch(value);
  return int.tryParse(match?.group(0) ?? '') ?? fallback;
}

bool _isBase64Image(String value) {
  final text = value.trimLeft().toLowerCase();
  return text.startsWith('data:image/') || text.startsWith('ata:image/');
}
