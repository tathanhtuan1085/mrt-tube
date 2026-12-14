import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'background.dart';
import 'intro_page.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Store.init();
  await BgAudio.init();
  runApp(const AdFreeTubeApp());
}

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
      ),
      theme: ThemeData(colorSchemeSeed: Colors.redAccent, useMaterial3: true),
      home: const IntroPage(),
    );
  }
}
