import 'dart:io';

import 'package:flutter/material.dart';

import 'playlist_ui.dart';
import 'yt_search.dart';

/// TV (và máy Android màn hình rộng): bố cục gọn, chữ nhỏ hơn, nhiều bài trên màn hình hơn.
bool isTvLayout(BuildContext context) => Platform.isAndroid && MediaQuery.sizeOf(context).width >= 900;

/// Khung sáng khi được chọn bằng remote TV / bàn phím (phím mũi tên).
class _FocusFrame extends StatefulWidget {
  final Widget Function(bool focused) builder;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final FocusNode? node;
  const _FocusFrame({required this.builder, required this.onTap, this.onLongPress, this.autofocus = false, this.node});
  @override
  State<_FocusFrame> createState() => _FocusFrameState();
}

class _FocusFrameState extends State<_FocusFrame> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      focusNode: widget.node,
      autofocus: widget.autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f) Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 150));
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _focused ? Colors.redAccent : Colors.transparent, width: 3),
          color: _focused ? Colors.white10 : Colors.transparent,
        ),
        child: widget.builder(_focused),
      ),
    );
  }
}

Widget _thumb(VideoItem item) => Stack(fit: StackFit.expand, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(item.thumb,
            fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(color: Colors.black26)),
      ),
      if (item.duration.isNotEmpty || item.isLive)
        Positioned(
          right: 4,
          bottom: 4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration:
                BoxDecoration(color: item.isLive ? Colors.red : Colors.black87, borderRadius: BorderRadius.circular(4)),
            child: Text(item.isLive ? 'TRỰC TIẾP' : item.duration,
                style: const TextStyle(color: Colors.white, fontSize: 11)),
          ),
        ),
    ]);

/// Thẻ video dạng lưới (kết quả tìm kiếm, gợi ý, lịch sử).
class VideoCard extends StatelessWidget {
  final VideoItem item;
  final VoidCallback onTap;
  final bool autofocus;
  const VideoCard({super.key, required this.item, required this.onTap, this.autofocus = false});

  @override
  Widget build(BuildContext context) {
    final sub = [item.channel, item.views, item.published].where((s) => s.isNotEmpty).join(' • ');
    final tv = isTvLayout(context);
    return _FocusFrame(
      onTap: onTap,
      onLongPress: () => addToPlaylist(context, item),
      autofocus: autofocus,
      builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(aspectRatio: 16 / 9, child: _thumb(item)),
        SizedBox(height: tv ? 4 : 6),
        Text(item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: tv ? 12 : null, height: tv ? 1.2 : null)),
        const SizedBox(height: 2),
        Text(sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: tv ? 10 : null)),
      ]),
    );
  }
}

/// Thẻ playlist trên trang chủ; [cover] null = ô "Tạo playlist".
class PlaylistCard extends StatelessWidget {
  final String title;
  final String sub;
  final VideoItem? cover;
  final IconData icon;
  final VoidCallback onTap;
  const PlaylistCard({super.key, required this.title, required this.sub, required this.icon, required this.onTap, this.cover});

  @override
  Widget build(BuildContext context) {
    final tv = isTvLayout(context);
    return _FocusFrame(
      onTap: onTap,
      builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(fit: StackFit.expand, children: [
              Container(color: Colors.white10),
              if (cover != null)
                Image.network(cover!.thumb, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
              if (cover != null) const ColoredBox(color: Colors.black38),
              Icon(icon, size: tv ? 36 : 48, color: Colors.white),
            ]),
          ),
        ),
        SizedBox(height: tv ? 4 : 6),
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: tv ? 12 : null)),
        Text(sub, maxLines: 1, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: tv ? 10 : null)),
      ]),
    );
  }
}

/// Dòng video gọn (danh sách gợi ý bên cạnh trình phát).
class VideoTile extends StatelessWidget {
  final VideoItem item;
  final VoidCallback onTap;
  final FocusNode? node;
  const VideoTile({super.key, required this.item, required this.onTap, this.node});

  @override
  Widget build(BuildContext context) {
    final tv = isTvLayout(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: tv ? 4 : 8, vertical: tv ? 0 : 2),
      child: _FocusFrame(
        onTap: onTap,
        onLongPress: () => addToPlaylist(context, item),
        node: node,
        builder: (_) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: tv ? 104 : 150, child: AspectRatio(aspectRatio: 16 / 9, child: _thumb(item))),
          SizedBox(width: tv ? 8 : 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: tv ? 12 : null, height: tv ? 1.2 : null)),
              const SizedBox(height: 2),
              Text([item.channel, item.views].where((s) => s.isNotEmpty).join(' • '),
                  maxLines: tv ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: tv ? 10 : null)),
            ]),
          ),
        ]),
      ),
    );
  }
}
