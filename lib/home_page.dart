import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'player_page.dart';
import 'playlist_ui.dart';
import 'radio_page.dart';
import 'store.dart';
import 'tv.dart';
import 'updater.dart';
import 'video_card.dart';
import 'voice.dart';
import 'yt_search.dart';

/// Trích ID video từ link YouTube (watch, youtu.be, shorts, live, embed) hoặc ID 11 ký tự.
String? extractVideoId(String input) {
  final s = input.trim();
  if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(s)) return s;
  final m = RegExp(r'(?:v=|youtu\.be/|shorts/|live/|embed/)([A-Za-z0-9_-]{11})').firstMatch(s);
  return m?.group(1);
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _search = YtSearch();
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  List<VideoItem> _items = [];
  String? _next;
  String _query = '';
  String? _group; // nhóm nhạc của kết quả đang xem ("Xem thêm")
  bool _loading = false;
  String? _error;
  bool _showHistory = true;
  List<VideoItem> _history = Store.history;
  List<VideoItem> _favs = Store.favorites;
  List<VideoItem> _suggest = [];
  String? _suggestFor;

  /// Các nhóm nhạc mặc định trên trang chủ: (tên nhóm, từ khoá tìm).
  static const _genres = [
    ('NHẠC HOT', 'nhạc trẻ hot nhất hiện nay'),
    ('NHẠC AI', 'nhạc AI cover hay nhất'),
    ('NHẠC VÀNG', 'nhạc vàng bolero tuyển chọn hay nhất'),
    ('NHẠC KHÔNG LỜI', 'nhạc không lời thư giãn hay nhất'),
    ('KARAOKE', 'karaoke beat chuẩn dễ hát'),
    ('NHẠC SÀN', 'nhạc sàn remix cực mạnh'),
    ('NHẠC SỐNG', 'nhạc sống thôn quê trữ tình'),
  ];
  final Map<String, List<VideoItem>> _genreItems = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onKey);
    _micSub = Tv.mic.stream.listen((_) => _micPressed());
    _querySub = Tv.query.stream.listen(_fromAssistant);
    if (Tv.pendingQuery != null) {
      final q = Tv.pendingQuery!;
      Tv.pendingQuery = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fromAssistant(q));
    }
    _typeFocus.addListener(() {
      if (!_typeFocus.hasFocus && _typing && mounted) setState(() => _typing = false);
    });
    Store.lib.changed.addListener(_libChanged);
    Store.lib.syncQuietly();
    _syncTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) Store.lib.syncQuietly();
    });
    _loadSuggest();
    // Mở app → kiểm tra bản mới trên GitHub (im lặng nếu không có / lỗi mạng).
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) Updater.check(context);
    });
    _loadGenres();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _loadMore();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _syncTimer?.cancel();
    Store.lib.changed.removeListener(_libChanged);
    _micSub.cancel();
    _querySub.cancel();
    _typeFocus.dispose();
    _search.close();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---- Playlist & đồng bộ ----
  Timer? _syncTimer;
  void _libChanged() {
    if (mounted) setState(() => _favs = Store.favorites);
  }

  void _openPlaylist(String id) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PlaylistPage(id: id, onPlay: (v, q, name) => _open(v, queue: q, queueName: name)),
      ));

  Future<void> _newPlaylist() async {
    final name = await askPlaylistName(context);
    if (name != null && mounted) _openPlaylist(Store.lib.createPlaylist(name).id);
  }

  DateTime _genresAt = DateTime(0);
  void _loadGenres() {
    _genresAt = DateTime.now();
    for (final g in _genres) {
      _loadGenre(g.$1, g.$2);
    }
  }

  /// App còn nằm trong bộ nhớ (TV, điện thoại) mà mở lại → cũng tải mới các nhóm.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) Store.lib.syncQuietly();
    if (state == AppLifecycleState.resumed && DateTime.now().difference(_genresAt) > const Duration(minutes: 15)) {
      _loadGenres();
    }
  }

  // ---- Remote TV ----
  /// Ô tìm kiếm trên TV: chọn tới thì chưa hiện bàn phím, bấm OK mới gõ.
  bool _typing = false;
  final _typeFocus = FocusNode();

  KeyEventResult _typeKey(FocusNode _, KeyEvent e) {
    if (!Tv.on || e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final dir = k == LogicalKeyboardKey.arrowDown
        ? TraversalDirection.down
        : k == LogicalKeyboardKey.arrowUp
        ? TraversalDirection.up
        : _typing
        ? null
        : k == LogicalKeyboardKey.arrowLeft
        ? TraversalDirection.left
        : k == LogicalKeyboardKey.arrowRight
        ? TraversalDirection.right
        : null;
    if (dir != null) {
      _typeFocus.focusInDirection(dir);
      return KeyEventResult.handled;
    }
    if (!_typing && (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter)) {
      setState(() => _typing = true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  late final StreamSubscription<void> _micSub;
  late final StreamSubscription<String> _querySub;

  /// Google Assistant của TV gửi từ khoá sang: đóng bài đang xem (nếu có), về trang chủ và tìm.
  void _fromAssistant(String q) {
    final here = ModalRoute.of(context);
    if (!mounted || here == null) return;
    Navigator.of(context).popUntil((r) => r == here);
    _ctrl.text = q;
    _submit(q);
  }

  bool _micPressed() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true || !Voice.supported) return false;
    _voice();
    return true;
  }

  /// Nút kính lúp trên bàn phím / remote → tìm bằng giọng nói.
  bool _onKey(KeyEvent e) {
    return e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.browserSearch && _micPressed();
  }

  /// Gợi ý trên trang chủ: các bài liên quan tới bài nghe gần nhất.
  Future<void> _loadSuggest() async {
    if (_history.isEmpty) return;
    final id = _history.first.id;
    if (id == _suggestFor && _suggest.isNotEmpty) return;
    _suggestFor = id;
    try {
      final seen = _history.take(30).map((e) => e.id).toSet();
      final r = await _search.related(id);
      if (mounted && _suggestFor == id) {
        setState(() => _suggest = r.where((v) => !seen.contains(v.id)).toList());
      }
    } catch (_) {}
  }

  Future<void> _loadGenre(String name, String query) async {
    // Hiện ngay bản đã lưu, rồi luôn tải mới: ưu tiên bài đăng trong tháng này.
    final cached = Store.cachedGroup(name);
    if (cached != null) _genreItems[name] ??= cached;
    try {
      var page = await _search.search(query: query, recent: true);
      if (page.items.length < 8) page = await _search.search(query: query);
      Store.cacheGroup(name, page.items);
      if (mounted && page.items.isNotEmpty) setState(() => _genreItems[name] = page.items);
    } catch (_) {
      if (mounted && cached == null) setState(() => _genreItems[name] = const []);
    }
  }

  Future<void> _voice() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final text = await Voice.listen(context);
      if (!mounted || text == '') return; // '' = người dùng bấm Huỷ
      if (text == null) {
        messenger.showSnackBar(const SnackBar(content: Text('Không nghe rõ, bấm micro và nói lại nhé.')));
        return;
      }
      _ctrl.text = text;
      _submit(text);
    } on PlatformException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e.code == 'denied'
                ? 'Cần cho phép MrT Tube dùng micro để tìm bằng giọng nói.'
                : 'Thiết bị này chưa hỗ trợ tìm bằng giọng nói.',
          ),
        ),
      );
    }
  }

  Future<void> _submit(String q, {String? group}) async {
    q = q.trim();
    _group = group;
    if (q.isEmpty) return;
    final id = extractVideoId(q);
    // Chỉ coi là link khi có dạng URL (tránh nhầm từ khoá 11 ký tự là ID video).
    if (id != null && (q.contains('youtu') || q.contains('/'))) {
      _open(VideoItem(id: id, title: '', channel: ''));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _query = q;
      _showHistory = false;
      _items = [];
      _next = null;
    });
    try {
      final page = await _search.search(query: q);
      setState(() {
        _items = page.items;
        _next = page.continuation;
      });
      // Đã có kết quả → xoá ô tìm kiếm cho lần sau (trừ khi đang gõ câu khác).
      if (_ctrl.text.trim() == q) _ctrl.clear();
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _next == null || _showHistory) return;
    setState(() => _loading = true);
    try {
      final page = await _search.search(continuation: _next);
      final seen = _items.map((e) => e.id).toSet();
      setState(() {
        _items = [..._items, ...page.items.where((e) => !seen.contains(e.id))];
        _next = page.continuation;
      });
    } catch (_) {
      _next = null;
    } finally {
      setState(() => _loading = false);
    }
  }

  void _open(VideoItem v, {List<VideoItem>? queue, String queueName = 'Yêu thích', String? group}) async {
    final home = ModalRoute.of(context);
    final said = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PlayerPage(item: v, queue: queue, queueName: queueName, group: group),
      ),
    );
    if (!mounted) return;
    // Mở từ trang playlist: về hẳn trang chủ.
    if (said != null && said.trim().isNotEmpty && home != null) Navigator.of(context).popUntil((r) => r == home);
    // Nói tìm kiếm từ trang đang phát → tìm luôn ở trang chủ.
    if (said == homeSignal) {
      _goHome(); // nút Trang chủ ở trang đang phát
      return;
    }
    if (said != null && said.trim().isNotEmpty) {
      _ctrl.text = said;
      _submit(said);
    }
    setState(() {
      _history = Store.history;
      _favs = Store.favorites;
    });
    _loadSuggest();
  }

  Future<void> _openRadio(Station s) async {
    final r = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => RadioPage(station: s)));
    if (mounted && r == homeSignal) _goHome();
  }

  void _goHome() {
    _ctrl.clear();
    setState(() {
      _showHistory = true;
      _items = [];
      _history = Store.history;
      _error = null;
      _next = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final cols = isTvLayout(context)
        ? 5
        : width > 1400
        ? 4
        : width > 1000
        ? 3
        : width > 640
        ? 2
        : 1;
    return PopScope(
      canPop: _showHistory, // đang xem kết quả tìm → Back về trang chủ, không thoát app
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goHome();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 8,
          leading: IconButton(
            tooltip: 'Trang chủ',
            icon: const Icon(Icons.home, color: Colors.redAccent, size: 30),
            onPressed: _goHome,
          ),
          title: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _typeKey,
            child: TextField(
            focusNode: _typeFocus,
            readOnly: Tv.on && !_typing,
            controller: _ctrl,
            textInputAction: TextInputAction.search,
            onSubmitted: _submit,
            decoration: InputDecoration(
              hintText: 'Tìm video hoặc dán link YouTube…',
              filled: true,
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
              focusedBorder: Tv.on
                  ? OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: Colors.redAccent, width: 3))
                  : null,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () => _submit(_ctrl.text))],
              ),
            ),
          )),
          actions: [
            PopupMenuButton<PlayMode>(
              tooltip: 'Chế độ phát mặc định',
              icon: Icon(Store.mode == PlayMode.hd ? Icons.hd_outlined : Icons.shield_outlined),
              initialValue: Store.mode,
              onSelected: (v) => setState(() => Store.mode = v),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: PlayMode.hd,
                  child: ListTile(
                    leading: Icon(Icons.hd_outlined),
                    title: Text('HD — trình phát YouTube + chặn quảng cáo'),
                  ),
                ),
                PopupMenuItem(
                  value: PlayMode.native,
                  child: ListTile(
                    leading: Icon(Icons.shield_outlined),
                    title: Text('Gốc 360p — chắc chắn không quảng cáo'),
                  ),
                ),
              ],
            ),
            IconButton(
              tooltip: 'Kiểm tra bản mới (đang dùng $appVersion)',
              icon: const Icon(Icons.system_update),
              onPressed: () => Updater.check(context, manual: true),
            ),
            if (Voice.supported)
              IconButton(
                tooltip: 'Tìm bằng giọng nói',
                icon: const Icon(Icons.mic, color: Colors.redAccent),
                onPressed: _voice,
              ),
          ],
        ),
        // Nút micro lớn, dễ bấm (điện thoại, TV).
        floatingActionButton: Voice.supported && isTvLayout(context)
            ? FloatingActionButton(
                tooltip: 'Nói để tìm',
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                onPressed: _voice,
                child: const Icon(Icons.mic, size: 30),
              )
            : Voice.supported
            ? FloatingActionButton.large(
                tooltip: 'Nói để tìm',
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                onPressed: _voice,
                child: const Icon(Icons.mic, size: 52),
              )
            : null,
        body: Builder(
          builder: (_) {
            if (_showHistory) return _homeView(cols);
            if (_error != null) {
              return Center(
                child: Padding(padding: const EdgeInsets.all(24), child: Text('Lỗi: $_error')),
              );
            }
            if (_items.isEmpty && _loading) return const Center(child: CircularProgressIndicator());
            if (_items.isEmpty) {
              return Center(
                child: Text(
                  _showHistory ? 'Nhập từ khoá để tìm video — không quảng cáo.' : 'Không có kết quả.',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Kết quả: $_query'),
                Expanded(
                  child: GridView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 16 / 14,
                    ),
                    itemCount: _items.length + (_loading ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i >= _items.length) return const Center(child: CircularProgressIndicator());
                      return VideoCard(
                        item: _items[i],
                        autofocus: Tv.on && i == 0, // remote: có kết quả là chọn được ngay
                        onTap: () => _open(_items[i], group: _group),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _section(String title, {Widget? trailing}) => Padding(
    padding: isTvLayout(context) ? const EdgeInsets.fromLTRB(16, 8, 8, 0) : const EdgeInsets.fromLTRB(16, 16, 8, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: TextStyle(fontSize: isTvLayout(context) ? 15 : 18, fontWeight: FontWeight.bold)),
        ),
        ?trailing,
      ],
    ),
  );

  /// Một hàng video cuộn ngang (remote TV: trái/phải trong hàng, lên/xuống giữa các nhóm).
  Widget _row(List<VideoItem>? items, {bool autofocusFirst = false, bool asQueue = false, String? group}) {
    final tv = isTvLayout(context);
    final rowH = tv ? 158.0 : 232.0;
    if (items == null) {
      return SizedBox(height: rowH, child: const Center(child: CircularProgressIndicator()));
    }
    if (items.isEmpty) {
      return const SizedBox(height: 60, child: Center(child: Text('Không tải được, kiểm tra mạng.')));
    }
    return SizedBox(
      height: rowH,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        itemCount: items.length,
        itemBuilder: (_, i) => SizedBox(
          width: tv ? 176 : 260,
          child: VideoCard(
            item: items[i],
            autofocus: autofocusFirst && i == 0,
            onTap: () => _open(items[i], queue: asQueue ? items : null, group: group),
          ),
        ),
      ),
    );
  }

  Future<void> _clearHistory() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Xoá lịch sử xem?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Không')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok == true) {
      Store.clearHistory();
      setState(() {
        _history = [];
        _suggest = [];
        _suggestFor = null;
      });
    }
  }

  /// Trang chủ: "Xem gần đây", "Gợi ý cho bạn", rồi các nhóm nhạc mặc định.
  Widget _homeView(int cols) {
    final recent = _history.take(30).toList();
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 130),
      children: [
        if (recent.isNotEmpty) ...[
          _section(
            'Xem gần đây',
            trailing: TextButton.icon(
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('Xoá'),
              onPressed: _clearHistory,
            ),
          ),
          _row(recent, autofocusFirst: true),
        ],
        if (_favs.isNotEmpty) ...[
          _section(
            'Yêu thích ❤  (${_favs.length} bài)',
            trailing: TextButton.icon(
              icon: const Icon(Icons.playlist_play),
              label: const Text('Phát tất cả'),
              onPressed: () => _open(_favs.first, queue: _favs),
            ),
          ),
          _row(_favs, asQueue: true),
        ],
        _section('PLAYLIST CỦA TÔI'),
        SizedBox(
          height: isTvLayout(context) ? 146 : 200,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final p in Store.lib.playlists)
                SizedBox(
                  width: isTvLayout(context) ? 176 : 240,
                  child: Builder(builder: (_) {
                    final songs = Store.lib.songs(p.id);
                    return PlaylistCard(
                      title: p.name,
                      sub: '${songs.length} bài',
                      icon: Icons.playlist_play,
                      cover: songs.firstOrNull,
                      onTap: () => _openPlaylist(p.id),
                    );
                  }),
                ),
              SizedBox(
                width: isTvLayout(context) ? 176 : 240,
                child: PlaylistCard(title: 'Tạo playlist', sub: '', icon: Icons.add, onTap: _newPlaylist),
              ),
              // Là một ô trong hàng (không phải nút ở góc) để remote TV đi tới được.
              SizedBox(
                width: isTvLayout(context) ? 176 : 240,
                child: PlaylistCard(
                  title: 'Đồng bộ các máy',
                  sub: Store.lib.linked ? 'Đang bật' : 'Điện thoại, xe, TV',
                  icon: Store.lib.linked ? Icons.cloud_done_outlined : Icons.cloud_sync_outlined,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SyncPage())),
                ),
              ),
            ],
          ),
        ),
        if (recent.isNotEmpty && _suggest.isNotEmpty) ...[_section('Gợi ý cho bạn'), _row(_suggest)],
        _section('ĐÀI VOV  (nghe trực tiếp)'),
        SizedBox(
          height: isTvLayout(context) ? 110 : 180,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final st in Station.all)
                SizedBox(width: isTvLayout(context) ? 170 : 220, child: StationCard(s: st, onTap: () => _openRadio(st))),
            ],
          ),
        ),
        for (final (i, g) in _genres.indexed) ...[
          _section(
            g.$1,
            trailing: TextButton(
              onPressed: () {
                _ctrl.text = g.$2;
                _submit(g.$2, group: g.$1);
              },
              child: const Text('Xem thêm ›'),
            ),
          ),
          _row(_genreItems[g.$1], autofocusFirst: recent.isEmpty && i == 0, group: g.$1),
        ],
      ],
    );
  }
}
