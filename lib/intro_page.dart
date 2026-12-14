import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'home_page.dart';
import 'store.dart';
import 'updater.dart';

/// Màn hình giới thiệu hiện mỗi lần mở app.
class IntroPage extends StatefulWidget {
  const IntroPage({super.key});
  @override
  State<IntroPage> createState() => _IntroPageState();
}

class _IntroPageState extends State<IntroPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..forward();

  /// Tự vào app sau 20 giây, không cần bấm nút.
  late final Timer _auto = Timer(const Duration(seconds: 20), _start);
  bool _left = false;
  bool _countdown = true;
  String _line1 = Store.introLine1;
  String _line2 = Store.introLine2;
  String? _photoPath = Store.introPhoto;

  /// Đổi ảnh và lời chào (lưu trên máy). Khi đang sửa thì dừng tự vào app.
  Future<void> _edit() async {
    _auto.cancel();
    setState(() => _countdown = false);
    final c1 = TextEditingController(text: _line1);
    final c2 = TextEditingController(text: _line2);
    String? photo = _photoPath;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Màn hình chào'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(controller: c1, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Dòng 1')),
                  const SizedBox(height: 12),
                  TextField(controller: c2, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Dòng 2 (lời tặng)')),
                  const SizedBox(height: 16),
                  Text(photo == null ? 'Ảnh: mặc định' : 'Ảnh: đã chọn ảnh riêng'),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.photo_library),
                      label: const Text('Chọn ảnh'),
                      onPressed: () async {
                        final p = await _pickPhoto();
                        if (p != null) setD(() => photo = p);
                      },
                    ),
                    TextButton(
                      onPressed: () => setD(() {
                        photo = null;
                        c1.text = Store.introLine1Default;
                        c2.text = Store.introLine2Default;
                      }),
                      child: const Text('Về mặc định'),
                    ),
                  ]),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Huỷ')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      Store.introLine1 = c1.text.trim();
      Store.introLine2 = c2.text.trim();
      Store.introPhoto = photo;
      if (photo != _photoPath && _photoPath != null) {
        // ảnh cũ đã thay → bộ nhớ đệm ảnh có thể giữ bản cũ
        imageCache.clear();
      }
      setState(() {
        _line1 = Store.introLine1;
        _line2 = Store.introLine2;
        _photoPath = photo;
      });
    }
  }

  /// Chọn ảnh rồi chép vào thư mục riêng của app (ảnh gốc có bị xoá vẫn còn).
  Future<String?> _pickPhoto() async {
    try {
      final r = await FilePicker.pickFiles(type: FileType.image);
      final src = r.isEmpty ? null : r.first.path;
      if (src == null) return null;
      final dir = await getApplicationSupportDirectory();
      final ext = src.contains('.') ? src.substring(src.lastIndexOf('.')) : '.jpg';
      final dst = '${dir.path}${Platform.pathSeparator}intro_${DateTime.now().millisecondsSinceEpoch}$ext';
      await File(src).copy(dst);
      return dst;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Không chọn được ảnh: $e')));
      }
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _auto; // khởi động hẹn giờ
  }

  void _start() {
    if (_left || !mounted) return;
    _left = true;
    _auto.cancel();
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => const HomePage(),
        transitionsBuilder: (_, a, _, child) =>
            FadeTransition(opacity: a, child: child),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  @override
  void dispose() {
    _auto.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final size = MediaQuery.of(context).size;
    final landscape = size.width > size.height && size.width > 700;
    final ph = landscape
        ? (size.height * 0.75).clamp(240.0, 560.0)
        : (size.height * 0.36).clamp(220.0, 380.0);
    // Ảnh kỷ niệm (assets/intro.jpg), cắt khung lấy phần người (ảnh dọc, phía trên là trời).
    final photo = Container(
      width: ph * 0.8,
      height: ph,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.pinkAccent.withValues(alpha: 0.6),
          width: 3,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Image(
          image: _photoPath != null && File(_photoPath!).existsSync()
              ? FileImage(File(_photoPath!)) as ImageProvider
              : const AssetImage('assets/intro.jpg'),
          fit: BoxFit.cover,
          alignment: _photoPath != null ? Alignment.center : const Alignment(0, 0.55),
          errorBuilder: (_, _, _) => const Center(
            child: Icon(
              Icons.play_circle_fill,
              size: 96,
              color: Colors.redAccent,
            ),
          ),
        ),
      ),
    );
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2B0A0A), Color(0xFF120707), Color(0xFF000000)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: FadeTransition(
              opacity: CurvedAnimation(parent: _anim, curve: Curves.easeOut),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (landscape) ...[photo, const SizedBox(width: 48)],
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: landscape
                            ? (size.width - ph * 0.8 - 160).clamp(280.0, 560.0)
                            : (size.width - 64).clamp(200.0, 560.0),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!landscape) ...[
                            photo,
                            const SizedBox(height: 20),
                          ],
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.play_circle_fill,
                                size: 40,
                                color: Colors.redAccent,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'MrT Tube',
                                style: t.displaySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Text(
                            _line1,
                            textAlign: TextAlign.center,
                            style: t.titleMedium,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.favorite,
                                color: Colors.pinkAccent,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _line2,
                                  textAlign: TextAlign.center,
                                  style: t.titleMedium?.copyWith(
                                    fontStyle: FontStyle.italic,
                                    color: Colors.pink[100],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 40),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                          FilledButton.icon(
                            autofocus: true, // remote TV: bấm OK là vào luôn
                            onPressed: _start,
                            icon: const Icon(Icons.music_note),
                            label: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 12,
                              ),
                              child: Text(
                                'Bắt đầu nghe nhạc',
                                style: TextStyle(fontSize: 16),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _edit,
                            icon: const Icon(Icons.edit),
                            label: const Text('Đổi ảnh / lời chào'),
                          ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (_countdown)
                            Text('Tự vào app sau 20 giây…', style: t.bodySmall?.copyWith(color: Colors.white54)),
                          const SizedBox(height: 6),
                          Text('Phiên bản $appVersion', style: t.bodySmall?.copyWith(color: Colors.white38)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
