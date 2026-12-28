import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'background.dart';
import 'intro_page.dart';
import 'store.dart';
import 'tv.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Store.init();
  await BgAudio.init();
  Tv.init(); // không chờ: màn hình chào hiện ngay
  runApp(const AdFreeTubeApp());
}

/// Remote TV: nút đang chọn có viền trắng rõ, ngồi xa vẫn thấy.
BorderSide? _tvSide(Set<WidgetState> s) =>
    Tv.on && s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 3, strokeAlign: 1 / 3) : null; // chiếm chỗ như viền thường → không xê dịch
final _tvFocus = ButtonStyle(
  side: WidgetStateProperty.resolveWith(_tvSide),
  overlayColor: WidgetStateProperty.resolveWith(
      (s) => Tv.on && s.contains(WidgetState.focused) ? Colors.redAccent.withValues(alpha: 0.45) : null),
);

class AdFreeTubeApp extends StatelessWidget {
  const AdFreeTubeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MrT Tube',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.redAccent,
        useMaterial3: true,
        iconButtonTheme: IconButtonThemeData(style: _tvFocus),
        textButtonTheme: TextButtonThemeData(style: _tvFocus),
        filledButtonTheme: FilledButtonThemeData(style: _tvFocus),
        outlinedButtonTheme: OutlinedButtonThemeData(style: _tvFocus),
        segmentedButtonTheme: SegmentedButtonThemeData(style: _tvFocus),
        chipTheme: ChipThemeData(side: WidgetStateBorderSide.resolveWith(_tvSide)),
      ),
      theme: ThemeData(colorSchemeSeed: Colors.redAccent, useMaterial3: true),
      home: const IntroPage(),
    );
  }
}
