import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit/media_kit.dart' as mk show NativePlayer;
import 'package:media_kit_video/media_kit_video.dart';

import 'adblock_js.dart';
import 'background.dart';
import 'diag.dart';
import 'eq.dart';
import 'playlist_ui.dart';
import 'store.dart';
import 'streams.dart';
import 'tv.dart';
import 'video_card.dart';
import 'voice.dart';
import 'yt_search.dart';

class PlayerPage extends StatefulWidget {
  final VideoItem item;

  /// Danh sách phát (vd. Yêu thích): hết bài / "Bài tiếp" đi theo danh sách này thay vì gợi ý.
  final List<VideoItem>? queue;
  final String queueName;

  /// Nhóm nhạc trên trang chủ đã mở bài này (giúp đoán thể loại để chỉnh âm).
  final String? group;
  const PlayerPage({super.key, required this.item, this.queue, this.queueName = 'Yêu thích', this.group});
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late PlayMode _mode = Store.mode;
  late VideoItem _item = widget.item;
  final _resolver = StreamResolver();
  final _search = YtSearch();
  List<VideoItem> _related = [];
  bool _relatedLoading = true;
  bool _autoNext = Store.autoNext;
  final _played = <String>{};
  late bool _fav = Store.isFavorite(widget.item.id);
  bool _eqAuto = Store.eqAuto;
  bool _audioOnly = Store.audioOnly;

  /// Vị trí bắt đầu phát của bài hiện tại (nghe tiếp chỗ đang dừng / đổi chế độ phát).
  Duration? _startAt;
  DateTime _lastSave = DateTime(0);

  int _eqLevel = Store.eqLevel;
  bool _car = Store.speakerCar;
  /// Thể loại chọn tay: chỉ cho bài đang nghe; sang bài khác lại tự đoán theo tên bài.
  Genre? _eqPick;
  // Nhóm trên trang chủ chỉ dùng để đoán cho bài mở đầu tiên; bài sau đoán theo tên bài.
  Genre get _guess =>
      Eq.detect(_item.title, hint: _item.id == widget.item.id || widget.queue != null ? Eq.fromGroup(widget.group) : null);
  Genre get _genre => _eqPick ?? _guess;
  List<double> get _eq => _eqAuto ? Eq.gains(_genre, _eqLevel, car: _car) : Eq.flat;

  /// Bảng chỉnh âm: bật/tắt, chọn thể loại (hoặc tự đoán), mức Nhẹ / Vừa / Mạnh.
  void _eqSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true, // màn hình thấp (ô tô): cuộn được, không bị cắt mất phần dưới
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        void upd(VoidCallback f) {
          setState(f);
          set(() {});
        }

        Widget pick(String label, Genre? g, {bool off = false}) {
          final sel = off ? !_eqAuto : _eqAuto && _eqPick == g;
          return ChoiceChip(
            label: Text(label),
            selected: sel,
            onSelected: (_) => upd(() {
              Store.eqAuto = _eqAuto = !off;
              if (!off) _eqPick = g;
            }),
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(
                    child: Text('Kiểu âm thanh', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                TextButton.icon(
                  icon: const Icon(Icons.receipt_long, size: 18),
                  label: const Text('Nhật ký lỗi'),
                  onPressed: () => Diag.show(ctx),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 4, children: [
                pick('Tự động (${Eq.names[_guess]})', null),
                for (final g in Genre.values) pick(Eq.names[g]!, g),
                pick('Tắt', null, off: true),
              ]),
              const SizedBox(height: 16),
              const Text('Mức chỉnh', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: [for (var i = 0; i < 3; i++) ButtonSegment(value: i, label: Text(Eq.levelNames[i]))],
                selected: {_eqLevel},
                onSelectionChanged: _eqAuto ? (s) => upd(() => Store.eqLevel = _eqLevel = s.first) : null,
              ),
              const SizedBox(height: 16),
              const Text('Nghe bằng', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Điện thoại / tai nghe')),
                  ButtonSegment(value: true, label: Text('Loa xe / có sub')),
                ],
                selected: {_car},
                onSelectionChanged: (s) => upd(() => Store.speakerCar = _car = s.first),
              ),
              const SizedBox(height: 8),
              Text('Chọn tay chỉ áp dụng cho bài đang nghe; bài sau lại tự động theo nhạc.\n'
                  'Loa ô tô / loa có sub: chọn "Loa xe / có sub" để trầm gọn, không bị ù, bụp.',
                  style: Theme.of(ctx).textTheme.bodySmall),
            ]),
          ),
        );
      }),
    );
  }

  static const _qName = {
    'highres': '4K', 'hd2160': '4K', 'hd1440': '1440p', 'hd1080': '1080p', 'hd720': '720p',
    'large': '480p', 'medium': '360p', 'small': '240p', 'tiny': '144p',
  };
  String _tvQuality = Store.tvQuality;

  Future<void> _qualitySheet() async {
    final q = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Chất lượng hình'), children: [
        for (final (id, name) in const [
          ('auto', 'Tự động (cao nhất mạng và TV chạy mượt)'),
          ('hd1080', '1080p — nét nhất'),
          ('hd720', '720p'),
          ('large', '480p'),
          ('medium', '360p — mạng yếu'),
        ])
          ListTile(
            autofocus: id == _tvQuality,
            focusColor: Colors.redAccent.withValues(alpha: 0.45), // thấy rõ dòng đang chọn
            leading: Icon(id == _tvQuality ? Icons.radio_button_checked : Icons.radio_button_off),
            title: Text(name),
            onTap: () => Navigator.pop(ctx, id),
          ),
      ]),
    );
    if (q == null || !mounted) return;
    Store.tvQuality = q;
    setState(() => _tvQuality = q);
  }

  /// Toàn màn hình: tự bật sau vài giây không thao tác; Back / phím remote / nút thu nhỏ để thoát.
  /// TV: mở bài là toàn màn hình ngay như YouTube; ▼ hoặc Back để hiện danh sách.
  bool _full = Tv.on;
  bool _immersive = false;

  /// Mở bài thì chờ 5 giây rồi tự phát (bấm Play / Tạm dừng trước đó thì theo người dùng).
  bool _autoPlay = false;
  Timer? _autoTimer;
  final _autoLeft = ValueNotifier<int>(0);

  /// Đếm ngược 5 giây rồi tự phát; thử lại vài lần nếu trình phát chưa tải xong.
  void _scheduleAutoStart() {
    _autoTimer?.cancel();
    final id = _item.id;
    var tick = 0;
    _autoLeft.value = 5;
    _autoTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _item.id != id) return t.cancel();
      tick++;
      if (tick < 5) {
        _autoLeft.value = 5 - tick;
        return;
      }
      _autoLeft.value = 0;
      if (_seek.playing.value || tick > 40) return t.cancel(); // đã phát / chờ quá lâu
      _autoPlay = true;
      if (tick % 2 == 1) _seek.play?.call();
    });
  }

  void _cancelAutoStart() {
    _autoTimer?.cancel();
    _autoLeft.value = 0;
  }

  /// Khung hiện video trong trang YouTube (null = cả màn hình).
  Size? _box;
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    BgAudio.onNext = _playNext;
    HardwareKeyboard.instance.addHandler(_onKey);
    _micSub; // tạo sẵn (late)
    _seek.progress.addListener(_onProgress);
    Store.eqGenre = null; // bản 1.1.6–1.1.8 lưu thể loại chọn tay mãi → bỏ, về tự động
    _seek.playing.value = false; // mở bài: 5 giây sau tự phát
    _poke();
    _start();
    _scheduleAutoStart();
  }

  /// Lưu vị trí đang nghe (mỗi 5 giây) để lần sau mở lại nghe tiếp.
  void _onProgress({bool force = false}) {
    final (pos, dur) = _seek.progress.value;
    if (dur == Duration.zero || _item.isLive || _seek.id != _item.id) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSave) < const Duration(seconds: 5)) return;
    _lastSave = now;
    Store.savePosition(_item.id, pos, dur);
  }

  /// Có thao tác → hẹn giờ phóng toàn màn hình lại từ đầu.
  void _poke() {
    _idle?.cancel();
    _showCtrl();
    // Không tự phóng toàn màn hình nữa: luôn ở chế độ thường.
  }

  /// Tìm bằng giọng nói ngay khi đang nghe: về trang chủ với từ khoá vừa nói.
  Future<void> _voice() async {
    final messenger = ScaffoldMessenger.of(context);
    // Dừng nhạc khi nghe giọng nói (đỡ ồn, micro nghe rõ hơn); huỷ / không nghe rõ thì phát lại.
    final wasPlaying = _seek.playing.value || (_autoTimer?.isActive ?? false);
    _cancelAutoStart();
    if (_seek.playing.value) {
      _seek.playing.value = false;
      await _seek.pause?.call();
    }
    void resume() {
      if (!mounted || !wasPlaying) return;
      _autoPlay = true;
      _seek.playing.value = true;
      _seek.play?.call();
    }

    try {
      if (!mounted) return;
      final text = await Voice.listen(context);
      if (!mounted) return;
      if (text == null || text == '') resume();
      if (text == '') return;
      if (text == null) {
        messenger.showSnackBar(const SnackBar(content: Text('Không nghe rõ, bấm micro và nói lại nhé.')));
        return;
      }
      Navigator.of(context).pop(text);
    } on PlatformException catch (e) {
      resume();
      messenger.showSnackBar(SnackBar(
          content: Text(e.code == 'denied'
              ? 'Cần cho phép MrT Tube dùng micro để tìm bằng giọng nói.'
              : 'Thiết bị này chưa hỗ trợ tìm bằng giọng nói.')));
    }
  }

  /// Toàn màn hình dạng cửa sổ: video phủ hết vùng app nhưng vẫn giữ thanh trạng thái
  /// (giờ, ngày, pin) của máy.
  void _setFull(bool v, {bool toList = false}) {
    if (!mounted || v == _full) return;
    setState(() => _full = v);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: v ? Colors.black : Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ));
    if (!v) _poke();
    if (Tv.on && !v) {
      // Remote cần có chỗ đang chọn: danh sách gợi ý (▼) hoặc khung video (Back).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_full) (toList && _firstTile.context != null ? _firstTile : _videoFocus).requestFocus();
      });
    }
  }

  final _videoFocus = FocusNode();
  final _firstTile = FocusNode();

  /// Thanh tua: hiện khi chạm / bấm phím, tự ẩn sau vài giây.
  final _seek = SeekCtl();
  bool _ctrl = true;
  Timer? _ctrlHide;
  void _showCtrl() {
    _ctrlHide?.cancel();
    if (!_ctrl && mounted) setState(() => _ctrl = true);
    _ctrlHide = Timer(const Duration(seconds: 4), () {
      // Đang tạm dừng thì giữ thanh điều khiển để bấm phát lại.
      if (mounted && _seek.playing.value) setState(() => _ctrl = false);
    });
  }

  Timer? _seekCommit;
  int _rep = 0;
  DateTime _repAt = DateTime(0);

  /// Remote ◀ ▶: mỗi lần bấm 10 giây; giữ phím thì tua nhanh dần (bài dài), thả ra mới tải.
  void _seekKey(int dir, {required bool repeat}) {
    final now = DateTime.now();
    if (!repeat) {
      _rep = 0;
    } else {
      if (now.difference(_repAt) < const Duration(milliseconds: 120)) return;
      _rep++;
    }
    _repAt = now;
    final long = _seek.progress.value.$2 > const Duration(minutes: 10);
    _seekBy(dir * (!long || _rep < 8 ? 10 : _rep < 20 ? 30 : 60), wait: true);
  }

  /// [wait]: bấm liên tiếp thì gộp lại, chỉ tua video một lần khi ngừng bấm.
  void _seekBy(int sec, {bool wait = false}) {
    final (pos, dur) = _seek.progress.value;
    if (wait && dur == Duration.zero) return;
    var t = pos + Duration(seconds: sec);
    if (t < Duration.zero) t = Duration.zero;
    if (dur > Duration.zero && t > dur) t = dur - const Duration(seconds: 1);
    _seek.progress.value = (t, dur);
    _seekCommit?.cancel();
    if (wait) {
      _seek.hold = DateTime.now().add(const Duration(milliseconds: 1500));
      _seekCommit = Timer(const Duration(milliseconds: 400), () => _seek.seek?.call(t));
    } else {
      _seek.seek?.call(t);
    }
    _showCtrl();
  }

  DateTime _lastToggle = DateTime(0);

  /// Tạm dừng / phát tiếp (bỏ qua lần bấm lặp do một phím được báo hai lần).
  void _togglePlay() {
    final now = DateTime.now();
    if (now.difference(_lastToggle) < const Duration(milliseconds: 350)) return;
    _lastToggle = now;
    _cancelAutoStart(); // người dùng đã tự bấm
    final playing = _seek.playing.value;
    _seek.playing.value = !playing;
    if (!playing) _autoPlay = true; // đã bấm phát → đổi chế độ HD/Gốc vẫn phát tiếp
    (playing ? _seek.pause : _seek.play)?.call();
    _poke();
  }

  /// Phím remote khi trình phát giữ focus (WebView) hoặc khi đang toàn màn hình.
  bool _remoteKey(String key) {
    if (_full && (key == 'ArrowLeft' || key == 'ArrowRight')) {
      _seekKey(key == 'ArrowLeft' ? -1 : 1, repeat: false);
      return true;
    } else if (_full && key == 'Enter') {
      _togglePlay();
      return true;
    } else if (_full) {
      _setFull(false, toList: key == 'ArrowDown');
    } else {
      _poke();
    }
    return false;
  }

  /// Các bài vừa nghe trong lần mở này (nút ⏮ trên remote).
  final _back = <VideoItem>[];
  void _playPrev() {
    if (_seek.progress.value.$1 > const Duration(seconds: 5) || _back.isEmpty) {
      _seekBy(-_seek.progress.value.$1.inSeconds);
    } else {
      _play(_back.removeLast(), remember: false);
    }
  }

  static final _digits = [
    LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9,
  ];

  /// Nút micro trên remote khi đang xem.
  late final StreamSubscription<void> _micSub = Tv.mic.stream.listen((_) => _micPressed());
  void _micPressed() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true || !Voice.supported) return;
    _setFull(false);
    _voice();
  }

  /// Phím riêng của remote TV (dùng được cả khi toàn màn hình lẫn khi đang ở danh sách).
  bool _mediaKey(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.mediaPlay) {
      if (!_seek.playing.value) _togglePlay();
    } else if (k == LogicalKeyboardKey.mediaPause || k == LogicalKeyboardKey.mediaStop) {
      if (_seek.playing.value) _togglePlay();
    } else if (k == LogicalKeyboardKey.mediaTrackNext || k == LogicalKeyboardKey.channelUp) {
      _playNext();
    } else if (k == LogicalKeyboardKey.mediaTrackPrevious || k == LogicalKeyboardKey.channelDown) {
      _playPrev();
    } else if (k == LogicalKeyboardKey.browserSearch) {
      _micPressed();
    } else if (k == LogicalKeyboardKey.info) {
      _showCtrl();
    } else {
      return false;
    }
    return true;
  }

  bool _onKey(KeyEvent e) {
    if (e is KeyUpEvent || !mounted) return false;
    // Đang mở bảng chọn / hộp thoại đè lên → để phím cho bảng đó.
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final k = e.logicalKey, repeat = e is KeyRepeatEvent;
    final back = k == LogicalKeyboardKey.mediaRewind || k == LogicalKeyboardKey.mediaSkipBackward;
    final fwd = k == LogicalKeyboardKey.mediaFastForward || k == LogicalKeyboardKey.mediaSkipForward;
    if (back || fwd || (_full && (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight))) {
      _seekKey(back || k == LogicalKeyboardKey.arrowLeft ? -1 : 1, repeat: repeat); // ◀ ▶ ⏪ ⏩
      return true;
    }
    if (repeat) return false;
    if (_mediaKey(k)) return true;
    if (Tv.on && _full) {
      final n = _digits.indexOf(k);
      final dur = _seek.progress.value.$2;
      if (n >= 0 && dur > Duration.zero) {
        _seekBy((dur * (n / 10) - _seek.progress.value.$1).inSeconds, wait: true); // 0–9: tới 0%–90% bài
        return true;
      }
      if (k == LogicalKeyboardKey.arrowUp) {
        _showCtrl(); // ▲: hiện tên bài + thanh tua
        return true;
      }
    }
    if (k == LogicalKeyboardKey.mediaPlayPause ||
        (_full && (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter))) {
      _togglePlay(); // remote: OK khi toàn màn hình, hoặc phím ⏯
      return true;
    }
    final nav =
        k == LogicalKeyboardKey.arrowUp ||
        k == LogicalKeyboardKey.arrowDown ||
        k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.arrowRight ||
        k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.escape;
    if (_full && nav) {
      _setFull(false, toList: k == LogicalKeyboardKey.arrowDown); // ▼: hiện danh sách
      return true;
    }
    if (Tv.on && nav) {
      // Không có gì đang được chọn → bắt đầu từ khung video.
      final f = FocusManager.instance.primaryFocus;
      if (f == null || f is FocusScopeNode) _videoFocus.requestFocus();
    }
    _poke();
    return false;
  }

  void _start() {
    _played.add(_item.id);
    _fav = Store.isFavorite(_item.id);
    _startAt = _item.isLive ? null : Store.resumeAt(_item.id);
    if (_startAt != null) {
      final at = _startAt!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 6),
            persist: false, // tự ẩn dù có nút bấm
            content: Text('Nghe tiếp từ ${_fmt(at)}'),
            action: SnackBarAction(label: 'Nghe từ đầu', onPressed: () => _seek.seek?.call(Duration.zero)),
          ));
      });
    }
    _loadInfo();
    _loadRelated();
  }

  /// Chuyển sang bài khác ngay trong trang (bấm gợi ý, hết bài, nút "bài tiếp").
  /// [auto] = phát ngay (hết bài / bài tiếp). Bấm chọn bài → 5 giây sau tự phát.
  void _play(VideoItem v, {bool auto = true, bool remember = true}) {
    if (v.id == _item.id) return;
    if (remember) _back.add(_item);
    _seekCommit?.cancel();
    _seek.hold = DateTime(0);
    _onProgress(force: true); // lưu chỗ đang nghe của bài cũ
    _autoPlay = auto;
    _eqPick = null; // bài mới → âm thanh tự đoán lại theo bài
    _seek.playing.value = auto;
    if (auto) {
      _cancelAutoStart();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _scheduleAutoStart(); });
    }
    _seek.progress.value = (Duration.zero, Duration.zero);
    _poke();
    setState(() {
      _item = v;
      _related = [];
    });
    if (Tv.on && !auto) _setFull(true); // chọn bài trong danh sách → xem toàn màn hình
    _start();
  }

  Future<void> _playNext() async {
    final q = widget.queue;
    if (q != null && q.isNotEmpty) {
      final i = q.indexWhere((v) => v.id == _item.id);
      _play(q[(i + 1) % q.length]);
      return;
    }
    final next =
        _related.where((v) => !_played.contains(v.id) && !v.isLive).firstOrNull ??
        _related.where((v) => !v.isLive).firstOrNull;
    if (next != null) _play(next);
  }

  /// Chế độ Gốc không lấy được luồng (YouTube chặn) → tự chuyển sang HD, phát tiếp đúng chỗ.
  void _nativeFailed() {
    if (!mounted || _mode == PlayMode.hd) return;
    Store.mode = PlayMode.hd; // lần sau mở thẳng HD
    final (pos, _) = _seek.progress.value;
    setState(() {
      _startAt = pos > const Duration(seconds: 3) ? pos : _startAt;
      _mode = PlayMode.hd;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Chế độ Gốc đang bị YouTube chặn — đã chuyển sang HD.')));
  }

  void _onEnded() {
    Store.savePosition(_item.id, Duration.zero, Duration.zero); // nghe hết → lần sau nghe từ đầu
    if (_autoNext && mounted) _playNext();
  }

  Future<void> _loadInfo() async {
    final id = _item.id;
    try {
      final v = await _resolver.info(id);
      if (!mounted || _item.id != id) return;
      setState(() {
        _item = VideoItem(
          id: id,
          title: v.title,
          channel: v.author,
          duration: _item.duration,
          views: _item.views.isNotEmpty ? _item.views : '${v.engagement.viewCount} lượt xem',
          published: _item.published,
          isLive: v.isLive || _item.isLive,
        );
      });
    } catch (_) {}
    if (_item.id == id) Store.addHistory(_item);
  }

  Future<void> _loadRelated() async {
    final id = _item.id;
    setState(() => _relatedLoading = true);
    try {
      final r = await _search.related(id);
      if (mounted && _item.id == id) setState(() => _related = r);
    } catch (_) {
    } finally {
      if (mounted && _item.id == id) setState(() => _relatedLoading = false);
    }
  }

  @override
  void dispose() {
    _onProgress(force: true);
    _seek.progress.removeListener(_onProgress);
    _idle?.cancel();
    _ctrlHide?.cancel();
    _autoTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _micSub.cancel();
    _seekCommit?.cancel();
    _videoFocus.dispose();
    _firstTile.dispose();
    if (_full) SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent));
    if (_immersive) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (BgAudio.onNext == _playNext) BgAudio.onNext = null;
    _resolver.close();
    _search.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final narrow = size.width < 600;
    final wide = size.width >= 900;
    // Điện thoại quay ngang → video tự toàn màn hình (ẩn thanh trạng thái); quay dọc lại → bình thường.
    // TV cũng chỉ cao 540 điểm nhưng không phải điện thoại.
    final autoFull = !Tv.on && size.width > size.height && size.shortestSide < 600;
    final full = _full || autoFull;
    if (autoFull != _immersive) {
      _immersive = autoFull;
      SystemChrome.setEnabledSystemUIMode(autoFull ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    }

    final player = _mode == PlayMode.hd
        ? WebPlayer(
            key: ValueKey('web${_item.id}'),
            videoId: _item.id,
            title: _item.title,
            channel: _item.channel,
            onEnded: _onEnded,
            onNavigated: (id) => _play(VideoItem(id: id, title: '', channel: '')),
            seek: _seek,
            onKey: _remoteKey,
            start: _startAt,
            eq: _eq,
            autoplay: _autoPlay,
            box: _box,
            audioOnly: _audioOnly,
            phone: !Tv.on && size.shortestSide < 600,
            tvQuality: _tvQuality,
          )
        : NativePlayer(
            key: ValueKey('native${_item.id}'),
            item: _item,
            resolver: _resolver,
            onEnded: _onEnded,
            seek: _seek,
            start: _startAt,
            eq: _eq,
            autoplay: _autoPlay,
            onFailed: _nativeFailed,
          );

    final info = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!Tv.on) Text( // TV: tên bài đã có ở thanh trên
            _item.title.isEmpty ? 'Đang tải…' : _item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            [_item.channel, _item.views].where((s) => s.isNotEmpty).join(' • '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                avatar: const Icon(Icons.queue_music, size: 18),
                label: const Text('Tự phát bài tiếp'),
                selected: _autoNext,
                onSelected: (v) {
                  Store.autoNext = v;
                  setState(() => _autoNext = v);
                },
              ),
              ValueListenableBuilder<bool>(
                valueListenable: _seek.playing,
                builder: (_, playing, _) => ActionChip(
                  avatar: Icon(playing ? Icons.pause : Icons.play_arrow, size: 18),
                  label: Text(playing ? 'Tạm dừng' : 'Phát tiếp'),
                  onPressed: _togglePlay,
                ),
              ),
              FilterChip(
                avatar: Icon(_fav ? Icons.favorite : Icons.favorite_border, size: 18, color: Colors.pinkAccent),
                label: Text(_fav ? 'Đã thích' : 'Yêu thích'),
                selected: _fav,
                showCheckmark: false,
                onSelected: _item.title.isEmpty ? null : (_) => setState(() => _fav = Store.toggleFavorite(_item)),
              ),
              ActionChip(
                avatar: const Icon(Icons.playlist_add, size: 18),
                label: const Text('Thêm vào playlist'),
                onPressed: _item.title.isEmpty ? null : () => addToPlaylist(context, _item),
              ),
              ActionChip(
                avatar: const Icon(Icons.skip_next, size: 18),
                label: const Text('Bài tiếp'),
                onPressed: _related.isEmpty && (widget.queue?.isEmpty ?? true) ? null : _playNext,
              ),
              FilterChip(
                avatar: const Icon(Icons.headphones, size: 18),
                label: const Text('Chỉ nghe'),
                tooltip: 'Tắt hình cho đỡ tốn pin',
                selected: _audioOnly,
                onSelected: _mode == PlayMode.hd
                    ? (v) {
                        Store.audioOnly = v;
                        setState(() => _audioOnly = v);
                      }
                    : null,
              ),
              if (Tv.on && _mode == PlayMode.hd)
                ValueListenableBuilder<String>(
                  valueListenable: _seek.quality,
                  builder: (_, q, _) => ActionChip(
                    avatar: const Icon(Icons.high_quality, size: 18),
                    label: Text(_tvQuality == 'auto'
                        ? 'Hình: Tự động${_qName[q] == null ? '' : ' (${_qName[q]})'}'
                        : 'Hình: ${_qName[_tvQuality]}'),
                    onPressed: _audioOnly ? null : _qualitySheet,
                  ),
                ),
              FilterChip(
                // Biểu tượng ô tô = đang ở chế độ loa xe / có sub. Chữ ngắn để vừa một hàng.
                avatar: Icon(_car ? Icons.directions_car : Icons.equalizer, size: 18),
                label: Text(_eqAuto ? 'Âm thanh: ${Eq.names[_genre]}${_eqPick == null ? '' : ' (tay)'} · ${Eq.levelNames[_eqLevel]}' : 'Chỉnh âm: tắt'),
                selected: _eqAuto,
                showCheckmark: false,
                onSelected: (_) => _eqSheet(),
              ),
            ],
          ),
        ],
      ),
    );

    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
    );
    Widget relatedHeader() =>
        header(widget.queue != null && widget.queue!.isNotEmpty ? '${widget.queueName} (${widget.queue!.length} bài)' : 'Danh sách gợi ý');

    final queue = widget.queue;
    List<Widget> relatedTiles() => [
      if (queue != null && queue.isNotEmpty) ...[
        for (final (i, v) in queue.indexed)
          v.id == _item.id
              ? Container(
                  color: Colors.white10,
                  child: VideoTile(item: v, node: i == 0 ? _firstTile : null, onTap: () => Tv.on ? _setFull(true) : null))
              : VideoTile(item: v, node: i == 0 ? _firstTile : null, onTap: () => _play(v, auto: false)),
        header('Danh sách gợi ý'),
      ],
      if (_relatedLoading && _related.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (!_relatedLoading && _related.isEmpty)
        const Padding(padding: EdgeInsets.all(16), child: Text('Không tải được gợi ý.')),
      for (final (i, v) in _related.indexed)
        VideoTile(
          item: v,
          node: i == 0 && (queue?.isEmpty ?? true) ? _firstTile : null,
          onTap: () => _play(v, auto: false),
        ),
    ];

    // Trình phát luôn ở cùng một vị trí trong cây widget (chỉ đổi kích thước) → đổi
    // toàn màn hình / thu nhỏ không làm tải lại video.
    final body = LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final sideW = wide ? (isTvLayout(context) ? 300.0 : w >= 1300 ? 440.0 : 360.0) : 0.0;
        final pw = w - sideW;
        final phNormal = (pw * 9 / 16).clamp(0.0, h * (Tv.on ? 0.66 : wide ? 0.8 : 0.5)); // TV: chừa chỗ cho hàng nút
        // HD: trang YouTube luôn to bằng cả vùng app (thu nhỏ trang làm YouTube tưởng máy xoay
        // ngang → khởi động lại trình phát liên tục, tiếng khựng). Video chỉ hiện ở khung trên,
        // danh sách / nút nằm đè phần dưới.
        // (Đã thử: thu nhỏ trang + báo "cầm dọc" vẫn khựng → trang phải to bằng cả vùng app.)
        final hdFull = _mode == PlayMode.hd;
        final nb = full || !hdFull ? null : Size(pw, phNormal);
        if (nb != _box) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() => _box = nb); });
        final bg = Theme.of(context).scaffoldBackgroundColor;
        Widget paper(Widget c) => hdFull ? ColoredBox(color: bg, child: c) : c;
        final normal = wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: phNormal),
                        Expanded(child: paper(SizedBox(width: double.infinity, child: SingleChildScrollView(child: info)))),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: sideW,
                    child: paper(ListView(padding: const EdgeInsets.only(bottom: 130), children: [relatedHeader(), ...relatedTiles()])),
                  ),
                ],
              )
            : Column(
                children: [
                  SizedBox(height: phNormal),
                  Expanded(
                    child: paper(ListView(padding: const EdgeInsets.only(bottom: 130), children: [info, relatedHeader(), ...relatedTiles()])),
                  ),
                ],
              );
        return Stack(
          children: [
            if (!hdFull)
              Positioned.fill(
                child: Offstage(offstage: full, child: ExcludeFocus(excluding: full, child: normal)),
              ),
            Positioned(
              left: 0,
              top: 0,
              width: full || hdFull ? w : pw,
              height: full || hdFull ? h : phNormal,
              // TV: trang YouTube không được giữ phím của remote.
              child: ExcludeFocus(excluding: Tv.on, child: ColoredBox(color: Colors.black, child: player)),
            ),
            if (hdFull)
              Positioned.fill(
                child: Offstage(offstage: full, child: ExcludeFocus(excluding: full, child: normal)),
              ),
            // Chỉ nghe: che hình (video chạy 144p), hiện ảnh bìa bài hát.
            if (_mode == PlayMode.hd && _audioOnly)
              Positioned(
                left: 0,
                top: 0,
                width: full ? w : pw,
                height: full ? h : phNormal,
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Stack(fit: StackFit.expand, children: [
                      Opacity(
                        opacity: 0.45,
                        child: Image.network('https://i.ytimg.com/vi/${_item.id}/hqdefault.jpg',
                            fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
                      ),
                      const Align(
                        alignment: Alignment(0, -0.75),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.headphones, color: Colors.white70, size: 18),
                          SizedBox(width: 6),
                          Text('Chỉ nghe — tiết kiệm pin', style: TextStyle(color: Colors.white70)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            // Thanh tua (chế độ HD; chế độ Gốc đã có thanh tua riêng, nhưng remote TV không bấm được).
            if (_mode == PlayMode.hd || Tv.on)
              Positioned(
                left: 0,
                width: full ? w : pw,
                top: (full ? h : phNormal) - 56,
                height: 56,
                child: IgnorePointer(
                  ignoring: full && !_ctrl,
                  child: AnimatedOpacity(
                    opacity: !full || _ctrl ? 1 : 0, // màn hình thường: luôn hiện
                    duration: const Duration(milliseconds: 300),
                    child: ExcludeFocus(
                      excluding: full || Tv.on, // remote: chọn khung video, OK → toàn màn hình rồi ◀ ▶
                      child: _SeekBar(ctl: _seek, onSeekBy: _seekBy, onTouch: _showCtrl, onToggle: _togglePlay),
                    ),
                  ),
                ),
              ),
            // Bấm vào video: đang chạy → tạm dừng, đang dừng → chạy tiếp (nút ⏯ ở giữa).
            if (_mode == PlayMode.hd)
              Positioned(
                left: 0,
                top: 0,
                width: full ? w : pw,
                height: ((full ? h : phNormal) - 56).clamp(0.0, double.infinity),
                child: ExcludeFocus(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _togglePlay,
                    child: Center(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _seek.playing,
                        builder: (_, playing, _) => ValueListenableBuilder<int>(
                          valueListenable: _autoLeft,
                          builder: (_, left, _) => AnimatedOpacity(
                            opacity: !playing || _ctrl ? 1 : 0,
                            duration: const Duration(milliseconds: 300),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                  padding: const EdgeInsets.all(10),
                                  child: Icon(playing ? Icons.pause : Icons.play_arrow, size: 56, color: Colors.white),
                                ),
                                if (!playing && left > 0)
                                  Container(
                                    margin: const EdgeInsets.only(top: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                                    child: Text('Tự phát sau $left giây', style: const TextStyle(color: Colors.white)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // TV: tên bài + cách bấm remote, hiện cùng thanh tua.
            if (Tv.on && full)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _ctrl ? 1 : 0,
                    duration: const Duration(milliseconds: 300),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(28, 18, 28, 28),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        const Text('OK: dừng / phát     ◄ ►: tua     ▼: danh sách bài',
                            style: TextStyle(color: Colors.white70, fontSize: 12)),
                      ]),
                    ),
                  ),
                ),
              ),
            // TV, màn hình thường: chọn được khung video bằng remote, OK → toàn màn hình.
            if (Tv.on && !full)
              Positioned(
                left: 0,
                top: 0,
                width: pw,
                height: phNormal,
                child: ListenableBuilder(
                  listenable: _videoFocus,
                  builder: (_, _) => Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      focusNode: _videoFocus,
                      focusColor: Colors.transparent,
                      onTap: () => _setFull(true),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: _videoFocus.hasFocus ? Colors.redAccent : Colors.transparent, width: 4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // Bấm đúp mép trái / phải của video: lùi / tới 10 giây (như YouTube).
            if (_mode == PlayMode.hd)
              for (final right in const [false, true])
                Positioned(
                  left: right ? (full ? w : pw) * 0.7 : 0,
                  top: 0,
                  width: (full ? w : pw) * 0.3,
                  height: ((full ? h : phNormal) - 56).clamp(0.0, double.infinity),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: _togglePlay,
                    onDoubleTap: () => _seekBy(right ? 10 : -10),
                  ),
                ),
          ],
        );
      },
    );

    return PopScope(
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setFull(false); // Back khi đang toàn màn hình → thu nhỏ
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _poke(),
        child: Scaffold(
          backgroundColor: full ? Colors.black : null,
          appBar: full
              ? null
              : AppBar(
                  leading: IconButton(
                    tooltip: 'Về trang chủ',
                    icon: const Icon(Icons.home, color: Colors.redAccent, size: 30),
                    onPressed: () => Navigator.of(context).pop(homeSignal),
                  ),
                  title: Text(
                    _item.title.isEmpty ? 'MrT Tube' : _item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: [
                    // TV: micro nằm trên thanh, không che danh sách bài.
                    if (Tv.on && Voice.supported)
                      IconButton(
                        tooltip: 'Nói để tìm',
                        icon: const Icon(Icons.mic, color: Colors.redAccent, size: 30),
                        onPressed: _voice,
                      ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: SegmentedButton<PlayMode>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: PlayMode.hd,
                            icon: const Icon(Icons.hd_outlined),
                            label: narrow ? null : const Text('HD'),
                            tooltip: 'Trình phát YouTube + chặn quảng cáo',
                          ),
                          ButtonSegment(
                            value: PlayMode.native,
                            icon: const Icon(Icons.shield_outlined),
                            label: narrow ? null : const Text('Gốc 360p'),
                            tooltip: 'Trình phát gốc — chắc chắn không quảng cáo',
                          ),
                        ],
                        selected: {_mode},
                        onSelectionChanged: (s) {
                          final (pos, _) = _seek.progress.value;
                          setState(() {
                            _startAt = pos > const Duration(seconds: 3) ? pos : null;
                            _mode = s.first;
                          });
                        },
                      ),
                    ),
                  ],
                ),
          body: SafeArea(child: body),
          floatingActionButton: Voice.supported && !full && !Tv.on
              ? FloatingActionButton.large(
                  tooltip: 'Nói để tìm',
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  onPressed: _voice,
                  child: const Icon(Icons.mic, size: 52),
                )
              : null,
        ),
      ),
    );
  }
}

/// Chế độ HD: trang YouTube trong WebView, script chặn quảng cáo chạy trước mọi script của trang.
/// Trình phát được phóng kín khung, phần còn lại của trang bị ẩn.
class WebPlayer extends StatefulWidget {
  final String videoId;
  final String title;
  final String channel;
  final VoidCallback? onEnded;
  final void Function(String id)? onNavigated;

  /// Phím remote bị trang YouTube giữ → app xử lý (focus đã được trả về app).
  final bool Function(String key)? onKey; // true = đã dùng phím để tua (giữ focus)
  final SeekCtl? seek;
  final Duration? start;
  final List<double> eq;
  final bool autoplay;
  final Size? box;
  final bool portrait;

  /// Chỉ nghe: hình 144p cho đỡ tốn pin. [phone]: điện thoại → tối đa 480p (khung nhỏ, không cần nét hơn).
  final bool audioOnly;
  final bool phone;

  /// TV: 'auto' hoặc mức hình tối đa người dùng chọn.
  final String tvQuality;
  const WebPlayer({
    this.tvQuality = 'auto',
    this.portrait = false,
    this.audioOnly = false,
    this.phone = false,
    this.autoplay = true,
    this.box,
    super.key,
    required this.videoId,
    this.title = '',
    this.channel = '',
    this.onEnded,
    this.onNavigated,
    this.onKey,
    this.seek,
    this.start,
    this.eq = Eq.flat,
  });
  @override
  State<WebPlayer> createState() => _WebPlayerState();
}

class _WebPlayerState extends State<WebPlayer> with WidgetsBindingObserver {
  int _diagTick = 0;
  bool _bg = false; // tắt màn hình đã lâu
  String _qSent = '';
  String get _quality => _bg || widget.audioOnly ? 'tiny' : widget.phone ? 'large' : Tv.on ? widget.tvQuality : 'auto';
  void _sendQuality() {
    if (_qSent != _quality) Diag.add('Đặt hình: $_quality');
    _qSent = _quality;
    _web?.evaluateJavascript(source: "window.__mrtQuality && __mrtQuality('$_qSent')");
  }

  Timer? _bgTimer;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;
    Diag.add('App: ${state.name}');
    if (!away) {
      _bgTimer?.cancel();
      _bgTimer = null;
      _setBg(false);
    } else {
      // Đổi chất lượng làm YouTube tải lại (khựng vài giây) → chỉ đổi khi TẮT MÀN HÌNH đã lâu.
      // Bị app khác che (camera xi nhan / camera lùi trên xe, bản đồ) dù bao lâu cũng giữ nguyên.
      _bgTimer ??= Timer.periodic(const Duration(minutes: 2), (t) async {
        final on = await BgAudio.screenOn();
        if (on || !t.isActive) return;
        t.cancel();
        _setBg(true);
      });
    }
  }

  void _setBg(bool v) {
    if (!mounted) return;
    _bg = v;
    if (_qSent != _quality) _sendQuality();
  }

  bool _shown = false; // trang đã có trình phát
  int _kick = 0; // số lần trang tự nạp lại bài bị kẹt
  Size? _boxSent = const Size(-1, -1);

  void _sendBox() {
    final b = widget.box;
    _boxSent = b;
    _web?.evaluateJavascript(
        source: 'window.__mrtBox && __mrtBox(${b?.width.round() ?? 0}, ${b?.height.round() ?? 0})');
  }
  InAppWebViewController? _web;
  bool _endedFired = false;
  late final PlaybackTarget _target = PlaybackTarget(
    play: () async => _web?.evaluateJavascript(source: 'window.__adfreePlay && __adfreePlay()'),
    pause: () async => _web?.evaluateJavascript(source: 'window.__adfreePause && __adfreePause()'),
    seek: (d) async =>
        _web?.evaluateJavascript(source: 'window.__adfreeSeek && __adfreeSeek(${d.inMilliseconds / 1000})'),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.seek
      ?..seek = _target.seek
      ..play = _target.play
      ..pause = _target.pause;
    BgAudio.attach(_target, id: widget.videoId, title: widget.title, artist: widget.channel);
  }

  @override
  void didUpdateWidget(WebPlayer old) {
    super.didUpdateWidget(old);
    if (old.box != widget.box) _sendBox();
    if (_qSent != _quality) _sendQuality();
    if (old.title != widget.title) {
      BgAudio.attach(_target, id: widget.videoId, title: widget.title, artist: widget.channel);
    }
    if (old.eq.join() != widget.eq.join()) _web?.evaluateJavascript(source: Eq.js(widget.eq));
  }


  @override
  void dispose() {
    _bgTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    BgAudio.detach(_target);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = Platform.isAndroid ? 'm.youtube.com' : 'www.youtube.com';
    final web = ColoredBox(
      color: Colors.black,
      child: InAppWebView(
        // &t=…s: YouTube tự phát từ chỗ đang nghe dở.
        initialUrlRequest: URLRequest(
          url: WebUri(
            'https://$host/watch?v=${widget.videoId}'
            '${widget.start != null ? '&t=${widget.start!.inSeconds}s' : ''}',
          ),
        ),
        initialUserScripts: UnmodifiableListView([
          if (Tv.on)
            UserScript(source: tvCodecJs(Tv.noCodec, Tv.cap), injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          if (widget.portrait)
            UserScript(source: portraitJs, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          if (!widget.autoplay)
            UserScript(source: 'window.__mrtNoAuto = true;', injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          UserScript(source: adBlockJs, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          UserScript(source: backgroundJs, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          UserScript(source: fillPlayerJs, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
          UserScript(source: eqJs, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
        ]),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
          // Android: WebView luôn báo "đang hiển thị" với Chromium → không tự dừng khi chạy nền.
          allowBackgroundAudioPlaying: true,
          isInspectable: false,
        ),
        onWebViewCreated: (c) {
          _web = c;
          c.addJavaScriptHandler(
            handlerName: 'key',
            callback: (args) async {
              final k = args.isNotEmpty ? '${args.first}' : '';
              // ◀ ▶ khi toàn màn hình là tua → giữ focus; phím khác trả focus cho app (danh sách).
              if (widget.onKey?.call(k) != true) await c.clearFocus();
              return null;
            },
          );
          c.addJavaScriptHandler(
            handlerName: 'state',
            callback: (args) {
              final m = args.isNotEmpty && args.first is Map ? args.first as Map : const {};
              if (!mounted) return null;
              if (!_shown) setState(() => _shown = true);
              // YouTube tự chuyển sang video khác (tự phát của YouTube) → đồng bộ lại app.
              final vid = m['vid'];
              if (vid is String && vid.length == 11 && vid != widget.videoId) {
                widget.onNavigated?.call(vid);
                return null;
              }
              if (_boxSent != widget.box) _sendBox(); // trang vừa tải xong
              if (_qSent != _quality || '${m['q']}' == '') _sendQuality();
              Diag.tick(m);
              // Chẩn đoán giật: số khung hình app vẽ + số lần video phải chờ tải (mỗi ~10 giây).
              _diagTick++;
              if (_diagTick % 10 == 0) {
                debugPrint('MRT diag q=${m['q']} waiting=${m['wt']} stall=${m['st']}ms cut=${m['cut']} dropped=${m['dr']} '
                    'pos=${m['pos']} playing=${m['playing']} eq=${m['eq']}');
              }
              // Đang chạy quảng cáo (chưa kịp bỏ qua): không tính vào thanh tua / vị trí nghe.
              if (m['ad'] == true) return null;
              // Gửi lại EQ: trang có thể vừa tải xong hoặc video vừa đổi.
              if (!'${m['eq'] ?? ''}'.contains('+eq') && widget.eq.any((x) => x != 0)) {
                c.evaluateJavascript(source: Eq.js(widget.eq));
              }
              final pos = Duration(milliseconds: (((m['pos'] as num?) ?? 0) * 1000).round());
              final dur = Duration(milliseconds: (((m['dur'] as num?) ?? 0) * 1000).round());
              BgAudio.report(playing: m['playing'] == true, position: pos, duration: dur);
              widget.seek?.id = widget.videoId;
              if (Tv.on && '${m['cap'] ?? ''}' != Tv.cap) {
                Tv.cap = '${m['cap'] ?? ''}';
                Diag.add('TV giải mã không kịp → tối đa ${Tv.cap}');
              }
              final kick = (m['kick'] as num?)?.toInt() ?? 0;
              if (kick > _kick) Diag.add('Kẹt lúc tải → tự nạp lại bài');
              _kick = kick;
              widget.seek?.quality.value = '${m['q'] ?? ''}';
              // Đang bấm tua bằng remote → chưa lấy vị trí cũ của video đè lên.
              if (DateTime.now().isAfter(widget.seek?.hold ?? DateTime(0))) widget.seek?.progress.value = (pos, dur);
              if (dur > Duration.zero) widget.seek?.playing.value = m['playing'] == true;
              if (m['ended'] == true && !_endedFired) {
                _endedFired = true;
                widget.onEnded?.call();
              }
              return null;
            },
          );
        },
      ),
    );
    if (!Tv.on) return web;
    // TV: che trang trắng lúc đang tải (loé sáng cả màn hình lớn).
    return Stack(fit: StackFit.expand, children: [
      web,
      if (!_shown) const ColoredBox(color: Colors.black),
    ]);
  }
}

/// Chế độ gốc: phát luồng trực tiếp bằng mpv (media_kit), không có trình phát YouTube.
class NativePlayer extends StatefulWidget {
  final VideoItem item;
  final StreamResolver resolver;
  final VoidCallback? onEnded;
  final SeekCtl? seek;
  final Duration? start;
  final List<double> eq;
  final VoidCallback? onFailed;
  final bool autoplay;
  const NativePlayer({
    this.autoplay = true,
    super.key,
    this.onFailed,
    required this.item,
    required this.resolver,
    this.onEnded,
    this.seek,
    this.start,
    this.eq = Eq.flat,
  });
  @override
  State<NativePlayer> createState() => _NativePlayerState();
}

class _NativePlayerState extends State<NativePlayer> {
  late final Player _player = Player(configuration: const PlayerConfiguration(title: 'MrT Tube'));
  late final VideoController _video = VideoController(_player);
  String? _error;
  bool _loading = true;
  bool _videoOff = false;

  late final PlaybackTarget _target = PlaybackTarget(
    play: () => _player.play(),
    pause: () => _player.pause(),
    seek: (d) => _player.seek(d),
  );

  @override
  void initState() {
    super.initState();
    widget.seek
      ?..seek = _player.seek
      ..play = _player.play
      ..pause = _player.pause;
    _player.stream.error.listen((e) {
      if (mounted && _player.state.duration == Duration.zero) setState(() => _error = e);
    });
    _player.stream.completed.listen((done) {
      if (done && mounted) widget.onEnded?.call();
    });
    // Thông báo / màn hình khoá / nút trên xe: cập nhật theo trạng thái trình phát.
    BgAudio.attach(_target, id: widget.item.id, title: widget.item.title, artist: widget.item.channel);
    void report(_) {
      BgAudio.report(
        playing: _player.state.playing,
        position: _player.state.position,
        duration: _player.state.duration,
        buffering: _player.state.buffering,
      );
      widget.seek?.id = widget.item.id;
      if (DateTime.now().isAfter(widget.seek?.hold ?? DateTime(0))) {
        widget.seek?.progress.value = (_player.state.position, _player.state.duration);
      }
      if (_player.state.duration > Duration.zero) widget.seek?.playing.value = _player.state.playing;
    }
    _player.stream.playing.listen(report);
    _player.stream.buffering.listen(report);
    _player.stream.duration.listen(report);
    _player.stream.position.distinct((a, b) => a.inSeconds == b.inSeconds).listen(report);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final src = await widget.resolver.resolve(widget.item.id, live: widget.item.isLive);
      await _player.open(Media(src.url), play: widget.autoplay);
      _applyEq();
      final start = widget.start;
      if (start != null) {
        // Chờ luồng sẵn sàng rồi tua tới chỗ nghe dở (quá lâu thì thôi, phát từ đầu).
        _player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(seconds: 20))
            .then((_) => _player.seek(start), onError: (_) {});
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Không phát được: $e');
      widget.onFailed?.call();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void didUpdateWidget(NativePlayer old) {
    super.didUpdateWidget(old);
    if (old.item.title != widget.item.title) {
      BgAudio.attach(_target, id: widget.item.id, title: widget.item.title, artist: widget.item.channel);
    }
    if (old.eq.join() != widget.eq.join()) _applyEq();
  }

  /// Bộ lọc âm của mpv; lỗi (thiết bị thiếu bộ lọc) thì bỏ qua, nhạc vẫn phát bình thường.
  Future<void> _applyEq() async {
    try {
      final p = _player.platform;
      if (p is mk.NativePlayer) await p.setProperty('af', Eq.mpvAf(widget.eq));
    } catch (_) {}
  }

  @override
  void dispose() {
    BgAudio.detach(_target);
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Không tự dừng khi app xuống nền / tắt màn hình (nghe nhạc trên xe, khi nấu cơm...).
        Video(controller: _video, controls: AdaptiveVideoControls, pauseUponEnteringBackgroundMode: false),
        if (_videoOff)
          const IgnorePointer(
            child: Center(child: Icon(Icons.headphones, size: 96, color: Colors.white38)),
          ),
        if (_loading) const IgnorePointer(child: Center(child: CircularProgressIndicator())),
        Positioned(
          top: 4,
          right: 4,
          child: IconButton(
            tooltip: _videoOff ? 'Bật hình' : 'Tắt hình (chỉ nghe)',
            color: Colors.white70,
            icon: Icon(_videoOff ? Icons.videocam_off : Icons.headphones),
            onPressed: () {
              setState(() => _videoOff = !_videoOff);
              _player.setVideoTrack(_videoOff ? VideoTrack.no() : VideoTrack.auto());
            },
          ),
        ),
        if (_error != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(onPressed: _load, child: const Text('Thử lại')),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Cầu nối tua video giữa trang và trình phát đang chạy (HD hoặc Gốc).
/// Kết quả trả về trang chủ khi bấm nút Trang chủ ở trang đang phát.
const homeSignal = '\u0000home';

class SeekCtl {
  /// Bài mà [progress] đang nói tới.
  String id = '';
  final progress = ValueNotifier<(Duration, Duration)>((Duration.zero, Duration.zero));
  final playing = ValueNotifier<bool>(true);

  /// Mức hình đang phát thật (hd1080, hd720…).
  final quality = ValueNotifier<String>('');

  /// Tới lúc này thì thanh tua giữ chỗ vừa bấm, chưa theo video.
  DateTime hold = DateTime(0);
  Future<void> Function(Duration)? seek;
  Future<void> Function()? play;
  Future<void> Function()? pause;
}

String _fmt(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

class _SeekBar extends StatefulWidget {
  final SeekCtl ctl;
  final void Function(int sec) onSeekBy;
  final VoidCallback onTouch;
  final VoidCallback onToggle;
  const _SeekBar({required this.ctl, required this.onSeekBy, required this.onTouch, required this.onToggle});
  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag; // giây, khi đang kéo

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: ValueListenableBuilder<(Duration, Duration)>(
          valueListenable: widget.ctl.progress,
          builder: (context, v, _) {
            final dur = v.$2.inMilliseconds / 1000;
            final pos = (_drag ?? v.$1.inMilliseconds / 1000).clamp(0.0, dur > 0 ? dur : 0.0);
            const st = TextStyle(color: Colors.white, fontSize: 12);
            return Row(
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: widget.ctl.playing,
                  builder: (_, playing, _) => IconButton(
                    tooltip: playing ? 'Tạm dừng' : 'Phát tiếp',
                    color: Colors.white,
                    iconSize: 32,
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: widget.onToggle,
                  ),
                ),
                IconButton(
                  tooltip: 'Lùi 10 giây',
                  color: Colors.white,
                  icon: const Icon(Icons.replay_10),
                  onPressed: () => widget.onSeekBy(-10),
                ),
                Text(_fmt(Duration(milliseconds: (pos * 1000).round())), style: st),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: Colors.redAccent,
                      thumbColor: Colors.redAccent,
                      inactiveTrackColor: Colors.white30,
                    ),
                    child: Slider(
                      value: pos,
                      max: dur > 0 ? dur : 1,
                      onChanged: dur > 0
                          ? (x) {
                              widget.onTouch();
                              setState(() => _drag = x);
                            }
                          : null,
                      onChangeEnd: (x) {
                        final t = Duration(milliseconds: (x * 1000).round());
                        widget.ctl.progress.value = (t, v.$2);
                        widget.ctl.seek?.call(t);
                        setState(() => _drag = null);
                      },
                    ),
                  ),
                ),
                Text(_fmt(v.$2), style: st),
                IconButton(
                  tooltip: 'Tới 10 giây',
                  color: Colors.white,
                  icon: const Icon(Icons.forward_10),
                  onPressed: () => widget.onSeekBy(10),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
