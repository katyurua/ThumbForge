import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'services/app_logger.dart';
import 'services/cpu_affinity.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      await AppLogger.init();
      CpuAffinity.avoidCpu0();

      FlutterError.onError = (details) {
        AppLogger.error(
          'FlutterError: ${details.exceptionAsString()}',
          details.exception,
          details.stack,
        );
        unawaited(AppLogger.flush());
      };

      PlatformDispatcher.instance.onError = (error, stack) {
        AppLogger.error('PlatformDispatcher unhandled error', error, stack);
        unawaited(AppLogger.flush());
        return true;
      };

      runApp(const ThumbForgeApp());
    },
    (error, stack) {
      AppLogger.error('Zone unhandled error', error, stack);
      unawaited(AppLogger.flush());
    },
  );
}

class ThumbForgeApp extends StatelessWidget {
  const ThumbForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ThumbForge — Portable Video Thumbnailer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF4F8CFF),
        scaffoldBackgroundColor: const Color(0xFF0E1015),
        cardColor: const Color(0xFF161922),
      ),
      home: const HomePage(),
    );
  }
}
