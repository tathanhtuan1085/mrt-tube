import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Phiên bản app đang chạy. tool/publish.ps1 tự ghi lại số này mỗi lần phát hành.
const appVersion = '1.2.7';

/// Kho GitHub công khai chứa các bản phát hành.
const updateRepo = 'tathanhtuan1085/mrt-tube';

/// Tự cập nhật: hỏi GitHub bản mới nhất, có bản mới thì hỏi người dùng rồi tải và cài.
class Updater {
  static const _ch = MethodChannel('mrt/update');
  static bool _busy = false;

  /// So sánh "1.2.10" > "1.2.9".
  static bool isNewer(String remote, String local) {
    List<int> p(String s) =>
        s.replaceFirst(RegExp('^v'), '').split('.').map((e) => int.tryParse(e.replaceAll(RegExp(r'\D.*'), '')) ?? 0).toList();
    final a = p(remote), b = p(local);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// Tên tệp hợp với máy đang chạy.
  static String get _assetName {
    if (Platform.isWindows) return 'MrT-Tube-Windows.zip';
    return Abi.current() == Abi.androidArm64 || Abi.current() == Abi.androidX64
        ? 'MrT-Tube-Android.apk'
        : 'MrT-Tube-Android-may-cu-32bit.apk';
  }

  /// [manual] = người dùng tự bấm kiểm tra → báo cả khi đã là bản mới nhất / lỗi mạng.
  static Future<void> check(BuildContext context, {bool manual = false}) async {
    if (_busy || !(Platform.isAndroid || Platform.isWindows)) return;
    _busy = true;
    final messenger = ScaffoldMessenger.of(context);
    void say(String s) => messenger.showSnackBar(SnackBar(content: Text(s)));
    try {
      final r = await http.get(
        Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'MrT-Tube'},
      ).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) {
        if (manual) say('Chưa kiểm tra được bản mới (mã ${r.statusCode}).');
        return;
      }
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final tag = (j['tag_name'] ?? '').toString();
      if (!isNewer(tag, appVersion)) {
        if (manual) say('Đang dùng bản mới nhất ($appVersion).');
        return;
      }
      final asset = (j['assets'] as List? ?? const [])
          .cast<Map<String, dynamic>>()
          .where((a) => a['name'] == _assetName)
          .firstOrNull;
      if (asset == null || !context.mounted) return;
      final notes = (j['body'] ?? '').toString().trim();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Có bản mới ${tag.replaceFirst('v', '')}'),
          content: SingleChildScrollView(
            child: Text(notes.isEmpty ? 'Cập nhật để dùng các tính năng mới nhất.' : notes),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Để sau')),
            FilledButton(autofocus: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Cập nhật')),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      final file = await _download(context, asset['browser_download_url'].toString(), (asset['size'] as num?)?.toInt() ?? 0,
          name: Platform.isWindows ? 'mrt-tube.zip' : 'mrt-tube.apk');
      if (Platform.isWindows) {
        if (file == null) {
          if (context.mounted) say('Tải bản mới bị lỗi, thử lại sau nhé.');
          return;
        }
        if (!await _installWindows(file)) {
          // Không tự cài được → mở trang tải về như cũ.
          await Process.start('rundll32', ['url.dll,FileProtocolHandler', j['html_url'].toString()]);
        }
        return;
      }
      if (file == null) {
        if (context.mounted) say('Tải bản mới bị lỗi, thử lại sau nhé.');
        return;
      }
      final res = await _ch.invokeMethod<String>('install', {'path': file.path});
      if (res == 'permission') {
        say('Hãy cho phép MrT Tube cài ứng dụng, rồi quay lại app — app sẽ hỏi cập nhật lại.');
      } else if (res == 'nosettings') {
        say('Máy chưa cho cài app ngoài. Vào Cài đặt › Bảo mật › bật "Nguồn không xác định".');
      }
    } catch (e) {
      if (manual) say('Chưa kiểm tra được bản mới: $e');
    } finally {
      _busy = false;
    }
  }

  /// Máy tính: giải nén bản mới, chạy script chờ app tắt → chép đè vào thư mục app → mở lại.
  static Future<bool> _installWindows(File zip) async {
    try {
      final appDir = File(Platform.resolvedExecutable).parent.path;
      final work = Directory('${zip.parent.path}\\new');
      if (await work.exists()) await work.delete(recursive: true);
      final ps1 = File('${zip.parent.path}\\update.ps1');
      String q(String s) => "'${s.replaceAll("'", "''")}'";
      await ps1.writeAsString('''
\$ErrorActionPreference = 'Stop'
try {
  Wait-Process -Id $pid -Timeout 30 -ErrorAction SilentlyContinue
  Get-Process MrTTube -ErrorAction SilentlyContinue | Stop-Process -Force
  Expand-Archive -LiteralPath ${q(zip.path)} -DestinationPath ${q(work.path)} -Force
  Copy-Item -Path (Join-Path ${q(work.path)} 'MrT Tube\\*') -Destination ${q(appDir)} -Recurse -Force
} catch {}
Start-Process ${q(Platform.resolvedExecutable)} -WorkingDirectory ${q(appDir)}
''');
      await Process.start(
        'powershell',
        ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ps1.path],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    } catch (_) {
      return false;
    }
  }

  /// Tải tệp, hiện thanh tiến trình. Trả về null nếu lỗi / huỷ.
  static Future<File?> _download(BuildContext context, String url, int size, {String name = 'mrt-tube.apk'}) async {
    final progress = ValueNotifier<double?>(null);
    var cancelled = false;
    final nav = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Đang tải bản mới…'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (_, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v),
            const SizedBox(height: 8),
            Text(v == null ? '' : '${(v * 100).round()}%'),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.pop(ctx);
            },
            child: const Text('Huỷ'),
          ),
        ],
      ),
    );
    final client = http.Client();
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
      await dir.create(recursive: true);
      final file = File('${dir.path}/$name');
      final resp = await client.send(http.Request('GET', Uri.parse(url))..headers['User-Agent'] = 'MrT-Tube');
      if (resp.statusCode != 200) return null;
      final total = resp.contentLength ?? size;
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in resp.stream) {
        if (cancelled) break;
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) progress.value = got / total;
      }
      await sink.close();
      if (cancelled) return null;
      if (total > 0 && got < total) return null;
      return file;
    } catch (_) {
      return null;
    } finally {
      client.close();
      if (!cancelled && nav.canPop()) nav.pop();
    }
  }
}
