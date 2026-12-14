// Chế độ "trình phát gốc": lấy luồng video gốc từ YouTube, không qua trình phát của YouTube
// nên chắc chắn không có quảng cáo.
//
// Lưu ý (đã kiểm tra 11/2026): luồng tách riêng HD (video-only / audio-only) bị YouTube
// trả 403 sau ~9 MB nếu không có PO token, nên chế độ này dùng luồng gộp sẵn (muxed,
// tối đa 360p) — xem trọn vẹn được. Muốn HD thì dùng chế độ WebView.
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'chunk_proxy.dart';

class PlayableSource {
  final String url;
  final String label; // ví dụ "360p" hoặc "Trực tiếp"
  final bool isLive;
  PlayableSource(this.url, this.label, {this.isLive = false});
}

class StreamResolver {
  final YoutubeExplode _yt = YoutubeExplode();

  Future<Video> info(String id) => _yt.videos.get(id);

  Future<PlayableSource> resolve(String id, {bool live = false}) async {
    if (live) {
      return PlayableSource(
          await _yt.videos.streams.getHttpLiveStreamUrl(VideoId(id)), 'Trực tiếp', isLive: true);
    }
    final m = await _yt.videos.streams.getManifest(id);
    if (m.muxed.isNotEmpty) {
      final mx = m.muxed.withHighestBitrate();
      // Proxy chia nhỏ yêu cầu thành các đoạn có giới hạn (googlevideo từ chối Range: bytes=0-).
      final url = (await ChunkProxy.get())
          .register(mx.url.toString(), mx.size.totalBytes, 'video/${mx.container.name}');
      return PlayableSource(url, mx.qualityLabel);
    }
    if (m.hls.isNotEmpty) {
      return PlayableSource(m.hls.first.url.toString(), 'HLS', isLive: true);
    }
    throw Exception('Không có luồng phát gốc cho video này — hãy dùng chế độ HD.');
  }

  void close() => _yt.close();
}
