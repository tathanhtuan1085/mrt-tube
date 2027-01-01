// Màn hình playlist cá nhân và đồng bộ giữa các thiết bị.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'library.dart';
import 'store.dart';
import 'tv.dart';
import 'video_card.dart';
import 'yt_search.dart';

void _say(BuildContext context, String s) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(s)));

/// Hỏi tên playlist. null = bấm Huỷ.
Future<String?> askPlaylistName(BuildContext context, {String title = 'Playlist mới', String initial = ''}) async {
  final ctrl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Ví dụ: Nhạc đi đường', counterText: ''),
        onSubmitted: (s) => Navigator.pop(c, s),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Lưu')),
      ],
    ),
  );
  return r == null || r.trim().isEmpty ? null : r.trim();
}

Future<bool> _confirm(BuildContext context, String title, String body, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(c, false), child: const Text('Không')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// Chọn playlist để thêm / bỏ bài [v].
Future<void> addToPlaylist(BuildContext context, VideoItem v) async {
  final lib = Store.lib;
  if (lib.playlists.isEmpty) {
    final name = await askPlaylistName(context);
    if (name == null || !context.mounted) return;
    lib.addSong(lib.createPlaylist(name).id, v);
    _say(context, 'Đã thêm vào "$name"');
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Thêm vào playlist'),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        content: SizedBox(
          width: 420,
          child: Theme(data: Theme.of(c).copyWith(focusColor: _tvFocus), child: ListView(
            shrinkWrap: true,
            children: [
              for (final (i, p) in lib.playlists.indexed)
                CheckboxListTile(
                  autofocus: i == 0,
                  value: lib.inPlaylist(p.id, v.id),
                  title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${lib.songs(p.id).length} bài'),
                  onChanged: (on) => set(() => on == true ? lib.addSong(p.id, v) : lib.removeSong(p.id, v.id)),
                ),
              ListTile(
                focusColor: _tvFocus,
                leading: const Icon(Icons.add),
                title: const Text('Playlist mới'),
                onTap: () async {
                  final name = await askPlaylistName(c);
                  if (name != null && c.mounted) set(() => lib.addSong(lib.createPlaylist(name).id, v));
                },
              ),
            ],
          )),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Xong'))],
      ),
    ),
  );
}

/// Remote TV: dòng đang chọn phải thấy rõ từ xa.
Color? get _tvFocus => Tv.on ? Colors.redAccent.withValues(alpha: 0.45) : null;

/// Việc làm với một bài trong playlist (hộp chọn: dùng được cả bằng tay lẫn remote).
Future<void> _songMenu(BuildContext context, VideoItem v, List<(IconData, String, VoidCallback)> actions) => showDialog<void>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
        children: [
          for (final (i, (icon, label, act)) in actions.indexed)
            ListTile(
              autofocus: i == 0,
              focusColor: _tvFocus,
              leading: Icon(icon),
              title: Text(label),
              onTap: () {
                Navigator.pop(c);
                act();
              },
            ),
        ],
      ),
    );

/// Các bài trong một playlist: phát, sắp xếp, xoá, đổi tên.
class PlaylistPage extends StatelessWidget {
  final String id;

  /// Mở trình phát (trang chủ lo phần quay về / tìm bằng giọng nói).
  final void Function(VideoItem v, List<VideoItem> queue, String name) onPlay;
  const PlaylistPage({super.key, required this.id, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    final lib = Store.lib;
    return ValueListenableBuilder<int>(
      valueListenable: lib.changed,
      builder: (context, _, _) {
        final name = lib.playlistName(id);
        if (name == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('Playlist này đã được xoá.')));
        }
        final songs = lib.songs(id);
        void move(int from, int to) => lib.moveSong(id, from, to);
        return Scaffold(
          appBar: AppBar(
            title: Text('$name  (${songs.length} bài)'),
            actions: [
              IconButton(
                tooltip: 'Đổi tên',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final n = await askPlaylistName(context, title: 'Đổi tên playlist', initial: name);
                  if (n != null) lib.renamePlaylist(id, n);
                },
              ),
              IconButton(
                tooltip: 'Xoá playlist',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final more = lib.linked ? ' Các máy đang đồng bộ cũng mất playlist này.' : '';
                  if (!await _confirm(context, 'Xoá "$name"?', 'Xoá playlist gồm ${songs.length} bài.$more', 'Xoá')) return;
                  if (context.mounted) Navigator.pop(context);
                  lib.deletePlaylist(id);
                },
              ),
            ],
          ),
          body: songs.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Chưa có bài nào.\nĐang nghe bài nào thì bấm "Thêm vào playlist", hoặc nhấn giữ vào bài ở trang chủ.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Wrap(spacing: 12, runSpacing: 4, children: [
                      FilledButton.icon(
                        autofocus: Tv.on,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Phát tất cả'),
                        onPressed: () => onPlay(songs.first, songs, name),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.shuffle),
                        label: const Text('Trộn bài'),
                        onPressed: () {
                          final l = [...songs]..shuffle();
                          onPlay(l.first, l, name);
                        },
                      ),
                    ]),
                  ),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.only(bottom: 40),
                      itemCount: songs.length,
                      onReorderItem: move,
                      itemBuilder: (context, i) {
                        final v = songs[i];
                        return Row(key: ValueKey(v.id), children: [
                          Expanded(child: VideoTile(item: v, onTap: () => onPlay(v, songs, name))),
                          IconButton(
                            tooltip: 'Sắp xếp / xoá',
                            icon: const Icon(Icons.more_vert),
                            onPressed: () => _songMenu(context, v, [
                              if (i > 0) (Icons.vertical_align_top, 'Lên đầu', () => move(i, 0)),
                              if (i > 0) (Icons.arrow_upward, 'Lên một dòng', () => move(i, i - 1)),
                              if (i < songs.length - 1) (Icons.arrow_downward, 'Xuống một dòng', () => move(i, i + 1)),
                              (Icons.playlist_remove, 'Bỏ khỏi playlist', () => lib.removeSong(id, v.id)),
                            ]),
                          ),
                          if (!Tv.on)
                            ReorderableDragStartListener(
                              index: i,
                              child: const Padding(padding: EdgeInsets.fromLTRB(4, 16, 16, 16), child: Icon(Icons.drag_handle)),
                            ),
                        ]);
                      },
                    ),
                  ),
                ]),
        );
      },
    );
  }
}

/// Đồng bộ giữa các thiết bị: tạo mã, nhập mã, đổi mã, ngừng.
class SyncPage extends StatefulWidget {
  const SyncPage({super.key});
  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  final _ctrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() f, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    String msg = done;
    try {
      await f();
    } on SyncError catch (e) {
      msg = e.message;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _say(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final lib = Store.lib;
    final big = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: const Text('Đồng bộ giữa các máy')),
      body: ListenableBuilder(
        listenable: Listenable.merge([lib.changed, lib.status]),
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (_busy) const LinearProgressIndicator(),
                if (lib.linked) ...[
                  Text('Mã đồng bộ của bạn', style: big, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  FittedBox(
                    child: Text(Library.pretty(lib.code ?? ''),
                        style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold, letterSpacing: 2)),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Trên xe, TV hay máy khác: mở MrT Tube → Đồng bộ các máy → nhập mã này một lần.\n'
                    'Ai có mã đều xem và sửa được danh sách, nên chỉ đưa cho người nhà.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: [
                    FilledButton.icon(
                      autofocus: Tv.on,
                      icon: const Icon(Icons.sync),
                      label: const Text('Đồng bộ ngay'),
                      onPressed: _busy ? null : () => _do(lib.sync, 'Đã đồng bộ xong.'),
                    ),
                    if (!Tv.on)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.copy),
                        label: const Text('Chép mã'),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: lib.code ?? ''));
                          _say(context, 'Đã chép mã.');
                        },
                      ),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              if (await _confirm(context, 'Đổi mã mới?',
                                  'Mã cũ hết dùng được. Các máy khác phải nhập mã mới; danh sách không mất.', 'Đổi mã')) {
                                _do(lib.rotateCode, 'Đã đổi mã.');
                              }
                            },
                      child: const Text('Đổi mã mới'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              if (await _confirm(context, 'Ngừng đồng bộ trên máy này?',
                                  'Danh sách trên máy này vẫn còn. Hãy ghi lại mã ${Library.pretty(lib.code ?? '')} nếu muốn nối lại sau.', 'Ngừng')) {
                                _do(lib.leave, 'Đã ngừng đồng bộ trên máy này.');
                              }
                            },
                      child: const Text('Ngừng trên máy này'),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  Text(
                    [
                      if (lib.lastError != null) '${lib.lastError} Danh sách không mất, app sẽ tự thử lại.',
                      if (lib.lastSync != null) 'Đồng bộ lần cuối: ${TimeOfDay.fromDateTime(lib.lastSync!).format(context)}',
                      if (lib.lastSync == null && lib.lastError == null) 'Chưa đồng bộ lần nào từ lúc mở app.',
                      'Trên máy này: ${lib.playlists.length} playlist, ${lib.favorites.length} bài Yêu thích',
                    ].join('\n'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: lib.lastError == null ? null : Colors.orangeAccent),
                  ),
                ] else ...[
                  const Text('Playlist và Yêu thích sẽ giống nhau trên điện thoại, xe và TV. Bài đang có trên các máy được gộp lại, không mất.'),
                  const SizedBox(height: 24),
                  Text('Máy đầu tiên', style: big),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    autofocus: Tv.on,
                    icon: const Icon(Icons.add_link),
                    label: const Text('Tạo mã đồng bộ'),
                    onPressed: _busy ? null : () => _do(lib.createCode, 'Đã tạo mã.'),
                  ),
                  const SizedBox(height: 28),
                  Text('Đã có mã ở máy khác', style: big),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _ctrl,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')), LengthLimitingTextInputFormatter(14)],
                    style: const TextStyle(fontSize: 24, letterSpacing: 2),
                    decoration: const InputDecoration(hintText: 'Nhập 12 số', border: OutlineInputBorder()),
                    onSubmitted: (s) => _do(() => lib.joinCode(s), 'Đã nối máy này.'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _do(() => lib.joinCode(_ctrl.text), 'Đã nối máy này.'),
                    child: const Text('Nối máy này'),
                  ),
                  if (lib.lastError != null) ...[
                    const SizedBox(height: 16),
                    Text(lib.lastError!, style: const TextStyle(color: Colors.orangeAccent)),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
