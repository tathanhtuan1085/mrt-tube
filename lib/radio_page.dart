// Nghe đài VOV trực tiếp (luồng phát công khai của Đài Tiếng nói Việt Nam), chỉ có tiếng.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'background.dart';
import 'player_page.dart' show homeSignal;
import 'video_card.dart' show isTvLayout;

class Station {
  final String id;
  final String name;
  final String desc;
  final String url;
  final Color color;
  const Station(this.id, this.name, this.desc, this.url, this.color);

  static const all = [
    Station('vov2', 'VOV2', 'Văn hoá – Đời sống – Khoa giáo',
        'https://str.vov.gov.vn/vovlive/vov2.sdp_aac/playlist.m3u8', Color(0xFF1565C0)),
    Station('vov3', 'VOV3', 'Âm nhạc – Thông tin – Giải trí',
        'https://str.vov.gov.vn/vovlive/vov3.sdp_aac/playlist.m3u8', Color(0xFFC62828)),
    Station('vov5', 'VOV5', 'Đối ngoại',
        'https://str.vov.gov.vn/vovlive/vov5.sdp_aac/playlist.m3u8', Color(0xFF2E7D32)),
  ];
}

/// Ô kênh đài trên trang chủ.
class StationCard extends StatelessWidget {
  final Station s;
  final VoidCallback onTap;
  const StationCard({super.key, required this.s, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tv = isTvLayout(context);
    return Card(
      color: s.color,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        focusColor: Colors.white24,
        child: Padding(
          padding: EdgeInsets.all(tv ? 10 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(Icons.radio, color: Colors.white, size: tv ? 24 : 40),
              Text(s.name,
                  style: TextStyle(color: Colors.white, fontSize: tv ? 22 : 30, fontWeight: FontWeight.bold)),
              Text(s.desc,
                  maxLines: tv ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white70, fontSize: tv ? 11 : null)),
            ],
          ),
        ),
      ),
    );
  }
}

class RadioPage extends StatefulWidget {
  final Station station;
  const RadioPage({super.key, required this.station});
  @override
  State<RadioPage> createState() => _RadioPageState();
}

class _RadioPageState extends State<RadioPage> {
  late Station _s = widget.station;
  final Player _player = Player(configuration: const PlayerConfiguration(title: 'MrT Tube – Đài VOV'));
  final _subs = <StreamSubscription>[];
  bool _playing = false, _buffering = true, _wantPlay = true;
  String? _error;
  Timer? _retry;

  late final PlaybackTarget _target = PlaybackTarget(
    play: () async => _toggle(true),
    pause: () async => _toggle(false),
    seek: (_) async {},
  );

  @override
  void initState() {
    super.initState();
    _subs.addAll([
      _player.stream.playing.listen((p) {
        if (!mounted) return;
        setState(() => _playing = p);
        BgAudio.report(playing: p);
      }),
      _player.stream.buffering.listen((b) {
        if (mounted) setState(() => _buffering = b);
      }),
      _player.stream.error.listen((e) {
        if (!mounted || !_wantPlay) return;
        setState(() => _error = 'Mất kết nối đài, đang thử lại…');
        _retry?.cancel();
        _retry = Timer(const Duration(seconds: 4), _open); // mạng chập chờn → tự nối lại
      }),
    ]);
    _open();
  }

  Future<void> _open() async {
    BgAudio.attach(_target, id: 'radio:${_s.id}', title: '${_s.name} – Đài Tiếng nói Việt Nam', artist: _s.desc);
    setState(() {
      _error = null;
      _buffering = true;
    });
    await _player.open(Media(_s.url), play: _wantPlay);
  }

  Future<void> _toggle(bool play) async {
    _wantPlay = play;
    if (play) {
      // Đài phát trực tiếp: nghe lại thì nối lại luồng để nghe đúng giờ hiện tại.
      await _open();
    } else {
      await _player.pause();
    }
  }

  void _switch(Station s) {
    if (s.id == _s.id) return;
    setState(() => _s = s);
    _wantPlay = true;
    _open();
  }

  @override
  void dispose() {
    _retry?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    BgAudio.detach(_target);
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _error ??
        (!_wantPlay
            ? 'Đã tạm dừng'
            : _buffering || !_playing
                ? 'Đang kết nối…'
                : 'Đang phát trực tiếp');
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Về trang chủ',
          icon: const Icon(Icons.home, color: Colors.redAccent, size: 30),
          onPressed: () => Navigator.of(context).pop(homeSignal),
        ),
        title: const Text('Đài Tiếng nói Việt Nam'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              height: 220,
              decoration: BoxDecoration(color: _s.color, borderRadius: BorderRadius.circular(20)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.radio, color: Colors.white, size: 64),
                Text(_s.name, style: const TextStyle(color: Colors.white, fontSize: 48, fontWeight: FontWeight.bold)),
                Text(_s.desc, style: const TextStyle(color: Colors.white70, fontSize: 16)),
              ]),
            ),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (_wantPlay && _playing && !_buffering && _error == null)
                const Icon(Icons.circle, color: Colors.redAccent, size: 12),
              const SizedBox(width: 6),
              Text(status, style: const TextStyle(fontSize: 18)),
            ]),
            const SizedBox(height: 16),
            Center(
              child: SizedBox(
                width: 110,
                height: 110,
                child: FilledButton(
                  autofocus: true,
                  style: FilledButton.styleFrom(shape: const CircleBorder(), backgroundColor: Colors.redAccent),
                  onPressed: () => _toggle(!_wantPlay),
                  child: _wantPlay && (_buffering || !_playing) && _error == null
                      ? const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(color: Colors.white))
                      : Icon(_wantPlay ? Icons.pause : Icons.play_arrow, size: 64, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 28),
            const Text('Kênh khác', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final s in Station.all)
                ChoiceChip(
                  label: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text(s.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  selected: s.id == _s.id,
                  onSelected: (_) => _switch(s),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
