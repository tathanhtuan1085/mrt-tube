// Tìm kiếm YouTube qua InnerTube API (không cần API key, không quảng cáo).
import 'dart:convert';

import 'package:http/http.dart' as http;

class VideoItem {
  final String id;
  final String title;
  final String channel;
  final String duration;
  final String views;
  final String published;
  final bool isLive;

  VideoItem({
    required this.id,
    required this.title,
    required this.channel,
    this.duration = '',
    this.views = '',
    this.published = '',
    this.isLive = false,
  });

  String get thumb => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'channel': channel,
        'duration': duration,
        'views': views,
        'published': published,
        'isLive': isLive,
      };

  factory VideoItem.fromJson(Map<String, dynamic> j) => VideoItem(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        channel: j['channel'] as String? ?? '',
        duration: j['duration'] as String? ?? '',
        views: j['views'] as String? ?? '',
        published: j['published'] as String? ?? '',
        isLive: j['isLive'] as bool? ?? false,
      );
}

class SearchPage {
  final List<VideoItem> items;
  final String? continuation;
  SearchPage(this.items, this.continuation);
}

class YtSearch {
  static const _url = 'https://www.youtube.com/youtubei/v1/search?prettyPrint=false';
  final http.Client _http;
  YtSearch([http.Client? client]) : _http = client ?? http.Client();

  Map<String, dynamic> get _context => {
        'client': {
          'clientName': 'WEB',
          'clientVersion': '2.20251120.01.00',
          'hl': 'vi',
          'gl': 'VN',
        }
      };

  /// [query] để tìm mới, hoặc [continuation] để tải trang tiếp theo.
  Future<SearchPage> search({String? query, String? continuation, bool recent = false}) async {
    final body = <String, dynamic>{'context': _context};
    if (continuation != null) {
      body['continuation'] = continuation;
    } else {
      body['query'] = query;
      // Bộ lọc của YouTube: chỉ video; [recent] = chỉ video đăng trong tháng này.
      body['params'] = recent ? 'EgQIBBAB' : 'EgIQAQ%3D%3D';
    }
    final res = await _http.post(Uri.parse(_url),
        headers: {
          'Content-Type': 'application/json',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36',
        },
        body: jsonEncode(body));
    if (res.statusCode != 200) {
      throw Exception('Tìm kiếm lỗi HTTP ${res.statusCode}');
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    final items = <VideoItem>[];
    String? next;
    _walk(json, (node) {
      final vr = node['videoRenderer'];
      if (vr is Map) {
        final v = _parseVideo(vr);
        if (v != null) items.add(v);
      }
      final lv = node['lockupViewModel'];
      if (lv is Map) {
        final v = _parseLockup(lv);
        if (v != null) items.add(v);
      }
      final cr = node['continuationItemRenderer'];
      if (cr is Map) {
        final t = _dig(cr, ['continuationEndpoint', 'continuationCommand', 'token']);
        if (t is String) next = t;
      }
    });
    return SearchPage(items, next);
  }

  /// Video liên quan / gợi ý tiếp theo cho [videoId] (giống cột "Tiếp theo" trên YouTube).
  Future<List<VideoItem>> related(String videoId) async {
    final res = await _http.post(Uri.parse('https://www.youtube.com/youtubei/v1/next?prettyPrint=false'),
        headers: {
          'Content-Type': 'application/json',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36',
        },
        body: jsonEncode({'context': _context, 'videoId': videoId}));
    if (res.statusCode != 200) throw Exception('Gợi ý lỗi HTTP ${res.statusCode}');
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    final items = <VideoItem>[];
    final seen = <String>{videoId};
    _walk(json, (node) {
      VideoItem? v;
      if (node['lockupViewModel'] is Map) v = _parseLockup(node['lockupViewModel'] as Map);
      if (node['compactVideoRenderer'] is Map) v = _parseVideo(node['compactVideoRenderer'] as Map);
      if (v != null && v.title.isNotEmpty && seen.add(v.id)) items.add(v);
    });
    return items;
  }

  /// Định dạng mới của YouTube (2025+): lockupViewModel.
  VideoItem? _parseLockup(Map lv) {
    if (lv['contentType'] != 'LOCKUP_CONTENT_TYPE_VIDEO') return null;
    final id = lv['contentId'];
    if (id is! String || id.length != 11) return null;
    final meta = _dig(lv, ['metadata', 'lockupMetadataViewModel']);
    final title = _dig(meta, ['title', 'content']);
    final rows = (_dig(meta, ['metadata', 'contentMetadataViewModel', 'metadataRows']) as List?) ?? const [];
    List<String> parts(int i) => i < rows.length
        ? (((rows[i] as Map)['metadataParts'] as List?) ?? const [])
            .map((p) => (_dig(p, ['text', 'content']) ?? '').toString())
            .where((t) => t.isNotEmpty)
            .toList()
        : const [];
    final r0 = parts(0), r1 = parts(1);
    String duration = '';
    bool live = false;
    _walk(lv['contentImage'], (n) {
      final b = n['thumbnailBadgeViewModel'];
      if (b is Map && duration.isEmpty) {
        duration = (b['text'] ?? '').toString();
        live = (b['badgeStyle'] ?? '').toString().contains('LIVE');
      }
    });
    return VideoItem(
      id: id,
      title: title is String ? title : '',
      channel: r0.isNotEmpty ? r0.first : '',
      views: r1.isNotEmpty ? r1.first : '',
      published: r1.length > 1 ? r1[1] : '',
      duration: live ? '' : duration,
      isLive: live,
    );
  }

  VideoItem? _parseVideo(Map vr) {
    final id = vr['videoId'];
    if (id is! String) return null;
    final badges = (vr['badges'] as List?) ?? const [];
    final live = badges.any((b) =>
            _dig(b, ['metadataBadgeRenderer', 'style']) == 'BADGE_STYLE_TYPE_LIVE_NOW') ||
        vr['lengthText'] == null && vr['viewCountText']?['runs'] != null;
    return VideoItem(
      id: id,
      title: _text(vr['title']),
      channel: _text(vr['ownerText'] ?? vr['longBylineText']),
      duration: _text(vr['lengthText']),
      views: _text(vr['shortViewCountText'] ?? vr['viewCountText']),
      published: _text(vr['publishedTimeText']),
      isLive: live,
    );
  }

  static String _text(dynamic t) {
    if (t is! Map) return '';
    if (t['simpleText'] is String) return t['simpleText'] as String;
    final runs = t['runs'];
    if (runs is List) {
      return runs.map((r) => r is Map ? (r['text'] ?? '') : '').join();
    }
    return '';
  }

  static dynamic _dig(dynamic m, List<String> path) {
    dynamic cur = m;
    for (final k in path) {
      if (cur is Map) {
        cur = cur[k];
      } else {
        return null;
      }
    }
    return cur;
  }

  static void _walk(dynamic node, void Function(Map) visit) {
    if (node is Map) {
      visit(node);
      for (final v in node.values) {
        _walk(v, visit);
      }
    } else if (node is List) {
      for (final v in node) {
        _walk(v, visit);
      }
    }
  }

  void close() => _http.close();
}
