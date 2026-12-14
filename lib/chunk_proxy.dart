// Proxy HTTP nội bộ (127.0.0.1) cho trình phát.
//
// Máy chủ googlevideo trả 403 cho yêu cầu không giới hạn (Range: bytes=0-), vốn là
// cách mpv/ffmpeg mở luồng. Proxy nhận yêu cầu của mpv rồi tải từ YouTube theo từng
// đoạn nhỏ có giới hạn (&range=a-b) và nối lại thành một luồng liên tục.
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

class ChunkProxy {
  static const _chunk = 4 * 1024 * 1024; // 4 MB mỗi đoạn
  static ChunkProxy? _instance;

  final HttpServer _server;
  final http.Client _http = http.Client();
  final Map<String, _Target> _targets = {};
  int _nextId = 0;

  ChunkProxy._(this._server) {
    _server.listen(_handle);
  }

  static Future<ChunkProxy> get() async {
    return _instance ??= ChunkProxy._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  }

  /// Trả về URL localhost thay cho [url] (tổng dung lượng [length] byte).
  String register(String url, int length, String mime) {
    final id = '${_nextId++}';
    _targets[id] = _Target(url, length, mime);
    if (_targets.length > 50) _targets.remove(_targets.keys.first);
    return 'http://127.0.0.1:${_server.port}/$id';
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    final t = _targets[req.uri.pathSegments.isEmpty ? '' : req.uri.pathSegments.first];
    if (t == null) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    var start = 0;
    var end = t.length - 1;
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final m = range == null ? null : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
    if (m != null) {
      if (m.group(1)!.isNotEmpty) start = int.parse(m.group(1)!);
      if (m.group(2)!.isNotEmpty) end = int.parse(m.group(2)!);
    }
    if (start >= t.length) {
      res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */${t.length}');
      await res.close();
      return;
    }
    if (end >= t.length) end = t.length - 1;

    res.statusCode = m != null ? HttpStatus.partialContent : HttpStatus.ok;
    res.headers
      ..contentType = ContentType.parse(t.mime)
      ..contentLength = end - start + 1
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    if (m != null) res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/${t.length}');
    if (req.method == 'HEAD') {
      await res.close();
      return;
    }

    try {
      var pos = start;
      while (pos <= end) {
        final to = (pos + _chunk - 1) < end ? pos + _chunk - 1 : end;
        final up = await _fetch(t.url, pos, to);
        await res.addStream(up);
        pos = to + 1;
      }
      await res.close();
    } catch (_) {
      // mpv đóng kết nối khi tua — bình thường.
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<Stream<List<int>>> _fetch(String url, int from, int to) async {
    for (var attempt = 0;; attempt++) {
      final r = http.Request('GET', Uri.parse('$url&range=$from-$to'));
      final resp = await _http.send(r);
      if (resp.statusCode == 200 || resp.statusCode == 206) return resp.stream;
      await resp.stream.drain<void>();
      if (attempt >= 2) throw HttpException('upstream ${resp.statusCode}');
    }
  }
}

class _Target {
  final String url;
  final int length;
  final String mime;
  _Target(this.url, this.length, this.mime);
}
