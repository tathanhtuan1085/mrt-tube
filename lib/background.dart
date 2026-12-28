// Phát nền trên Android: dịch vụ foreground + thông báo điều khiển (màn hình khoá, tai nghe,
// nút trên vô-lăng/màn hình ô tô qua Bluetooth). Giữ app sống khi tắt màn hình / mở app khác.
//
// Khi nơi khác phát âm thanh ngắn (chỉ đường, âm xi-nhan, thông báo) nhạc vẫn chạy, không bị
// dừng như YouTube: xem AudioFocus.kt.
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';

import 'diag.dart';
import 'tv.dart';

/// Thứ đang phát (trình phát gốc hoặc WebView) đăng ký các hàm điều khiển vào đây.
class PlaybackTarget {
  final Future<void> Function() play;
  final Future<void> Function() pause;
  final Future<void> Function(Duration) seek;
  PlaybackTarget({required this.play, required this.pause, required this.seek});
}

class BgAudio extends BaseAudioHandler with SeekHandler {
  static BgAudio? _instance;
  static BgAudio? get instance => _instance;
  PlaybackTarget? _target;

  /// Nút "bài tiếp" (thông báo, tai nghe, vô-lăng ô tô) → trang phát chuyển sang bài gợi ý.
  static Future<void> Function()? onNext;

  static Future<void> init() async {
    if (!Platform.isAndroid) return; // Windows: app desktop vốn đã chạy nền được.
    try {
      _instance = await AudioService.init(
        builder: () => BgAudio(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.adfree.adfree_tube.playback',
          androidNotificationChannelName: 'Đang phát',
          androidNotificationOngoing: false,
          // Giữ dịch vụ foreground cả khi tạm dừng → bấm phát lại từ thông báo không bị Android chặn.
          androidStopForegroundOnPause: false,
        ),
      );
    } catch (_) {
      _instance = null;
    }
    // Cuộc gọi đến → tạm dừng, gọi xong → phát tiếp (xem AudioFocus.kt).
    var resume = false;
    const MethodChannel('mrt/focus').setMethodCallHandler((c) async {
      if (c.method == 'log') Diag.add('${c.arguments}');
      if (c.method == 'mic') Tv.mic.add(null);
      if (c.method == 'query') Tv.onQuery('${c.arguments}');
      final h = _instance;
      if (h == null || c.method != 'call') return;
      Diag.add(c.arguments == true ? 'Cuộc gọi: tạm dừng' : 'Hết cuộc gọi: phát tiếp');
      if (c.arguments == true) {
        resume = h.playbackState.value.playing;
        if (resume) await h.pause();
      } else if (resume) {
        resume = false;
        await h.play();
      }
    });
  }

  /// Màn hình đang sáng? Không hỏi được thì coi như sáng.
  static Future<bool> screenOn() async {
    if (!Platform.isAndroid) return true;
    try {
      return await const MethodChannel('mrt/focus').invokeMethod<bool>('screenOn') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Gắn trình phát hiện tại và hiện thông báo.
  static void attach(PlaybackTarget t, {required String id, required String title, required String artist}) {
    final h = _instance;
    if (h == null) return;
    h._target = t;
    h.mediaItem.add(MediaItem(
      id: id,
      title: title.isEmpty ? 'MrT Tube' : title,
      artist: artist,
      artUri: id.length == 11 ? Uri.parse('https://i.ytimg.com/vi/$id/hqdefault.jpg') : null, // đài: không có ảnh YouTube
    ));
  }

  static void detach(PlaybackTarget t) {
    final h = _instance;
    if (h == null || h._target != t) return;
    h._target = null;
    h.playbackState.add(PlaybackState(processingState: AudioProcessingState.idle, playing: false));
  }

  /// Cập nhật trạng thái lên thông báo.
  static void report({required bool playing, Duration position = Duration.zero, Duration? duration, bool buffering = false}) {
    final h = _instance;
    if (h == null || h._target == null) return;
    // Bỏ qua cập nhật không đổi gì (vị trí chạy đúng như dự kiến): đỡ gọi sang Android mỗi giây.
    final last = h.playbackState.value;
    final expected = last.playing
        ? last.updatePosition + DateTime.now().difference(last.updateTime)
        : last.updatePosition;
    if (last.playing == playing &&
        (last.processingState == AudioProcessingState.buffering) == buffering &&
        last.processingState != AudioProcessingState.idle &&
        (duration == null || duration == Duration.zero || h.mediaItem.value?.duration == duration) &&
        (position - expected).inMilliseconds.abs() < 2000) {
      return;
    }
    if (duration != null && duration > Duration.zero && h.mediaItem.value?.duration != duration) {
      h.mediaItem.add(h.mediaItem.value?.copyWith(duration: duration));
    }
    h.playbackState.add(PlaybackState(
      controls: [
        MediaControl.rewind,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward, MediaAction.skipToNext, MediaAction.playFromSearch},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: buffering ? AudioProcessingState.buffering : AudioProcessingState.ready,
      playing: playing,
      updatePosition: position,
    ));
  }

  @override
  Future<void> play() async {
    Diag.add('Nhận lệnh PHÁT (xe / tai nghe / thông báo)');
    await _target?.play();
  }

  @override
  Future<void> pause() async {
    Diag.add('Nhận lệnh DỪNG (xe / tai nghe / thông báo)');
    await _target?.pause();
  }

  @override
  Future<void> seek(Duration position) async => _target?.seek(position);
  @override
  Future<void> rewind() async => _target?.seek(playbackState.value.position - const Duration(seconds: 10));
  @override
  Future<void> fastForward() async => _target?.seek(playbackState.value.position + const Duration(seconds: 10));
  /// "Hey Google, mở … " trong lúc app đang phát → tìm bài đó trong app.
  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async => Tv.onQuery(query);
  @override
  Future<void> skipToNext() async => onNext?.call();
  @override
  Future<void> stop() async {
    Diag.add('Nhận lệnh TẮT (xe / thông báo)');
    await _target?.pause();
    await super.stop();
  }
}
