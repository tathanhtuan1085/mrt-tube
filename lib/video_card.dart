import 'package:flutter/material.dart';

import 'yt_search.dart';

/// Khung sáng khi được chọn bằng remote TV / bàn phím (phím mũi tên).
class _FocusFrame extends StatefulWidget {
  final Widget Function(bool focused) builder;
  final VoidCallback onTap;
  final bool autofocus;
  const _FocusFrame({required this.builder, required this.onTap, this.autofocus = false});
  @override
  State<_FocusFrame> createState() => _FocusFrameState();
}

class _FocusFrameState extends State<_FocusFrame> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      autofocus: widget.autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: widget.onTap,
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
    return _FocusFrame(
      onTap: onTap,
      autofocus: autofocus,
      builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(aspectRatio: 16 / 9, child: _thumb(item)),
        const SizedBox(height: 6),
        Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

/// Dòng video gọn (danh sách gợi ý bên cạnh trình phát).
class VideoTile extends StatelessWidget {
  final VideoItem item;
  final VoidCallback onTap;
  const VideoTile({super.key, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: _FocusFrame(
        onTap: onTap,
        builder: (_) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 150, child: AspectRatio(aspectRatio: 16 / 9, child: _thumb(item))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text([item.channel, item.views].where((s) => s.isNotEmpty).join(' • '),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ]),
      ),
    );
  }
}
