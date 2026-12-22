import 'dart:async';
import 'dart:isolate';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'services/app_logger.dart';
import 'services/cpu_affinity.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  AppLogger.info('main() entered', tag: 'MAIN');

  await runZonedGuarded(
    () async {
      AppLogger.info('Calling WidgetsFlutterBinding.ensureInitialized()', tag: 'MAIN');
      WidgetsFlutterBinding.ensureInitialized();
      AppLogger.info('WidgetsFlutterBinding.ensureInitialized() completed', tag: 'MAIN');

      await AppLogger.init();

      // Catch unhandled errors on the root isolate
      final isolateErrorPort = ReceivePort();
      isolateErrorPort.listen((dynamic pair) {
        AppLogger.fatal(
          'Isolate unhandled error received: $pair',
          pair is List && pair.isNotEmpty ? pair[0] : pair,
          pair is List && pair.length > 1 ? StackTrace.fromString(pair[1].toString()) : null,
          'ISOLATE',
        );
      });
      Isolate.current.addErrorListener(isolateErrorPort.sendPort);
      AppLogger.info('Isolate error listener registered', tag: 'MAIN');

      FlutterError.onError = (details) {
        final infoLines = details.informationCollector?.call()
            .map((node) => node.toDescription())
            .join(' | ');
        AppLogger.fatal(
          'FlutterError: ${details.exceptionAsString()} | library=${details.library} | context=${details.context} | info=$infoLines',
          details.exception,
          details.stack,
          'FLUTTER_ERR',
        );
        FlutterError.presentError(details);
      };
      AppLogger.info('FlutterError.onError registered', tag: 'MAIN');

      PlatformDispatcher.instance.onError = (error, stack) {
        AppLogger.fatal(
          'PlatformDispatcher unhandled error',
          error,
          stack,
          'PLATFORM_ERR',
        );
        return true;
      };
      AppLogger.info('PlatformDispatcher.instance.onError registered', tag: 'MAIN');

      AppLogger.info('Calling CpuAffinity.avoidCpu0()', tag: 'MAIN');
      CpuAffinity.avoidCpu0();
      AppLogger.info('CpuAffinity.avoidCpu0() finished', tag: 'MAIN');

      AppLogger.info('Calling runApp(ThumbForgeApp)', tag: 'MAIN');
      runApp(const ThumbForgeApp());
      AppLogger.info('runApp(ThumbForgeApp) returned', tag: 'MAIN');
    },
    (error, stack) {
      AppLogger.fatal(
        'Zone unhandled error',
        error,
        stack,
        'ZONE_ERR',
      );
    },
  );
}

class ThumbForgeApp extends StatefulWidget {
  const ThumbForgeApp({super.key});

  @override
  State<ThumbForgeApp> createState() => _ThumbForgeAppState();
}

class _ThumbForgeAppState extends State<ThumbForgeApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLogger.info('ThumbForgeApp initState + lifecycle observer attached', tag: 'LIFECYCLE');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppLogger.info('AppLifecycleState changed -> ${state.name}', tag: 'LIFECYCLE');
    if (state == AppLifecycleState.detached) {
      AppLogger.syncFlush();
    }
  }

  @override
  void didHaveMemoryPressure() {
    AppLogger.warn('SYSTEM MEMORY PRESSURE reported by Flutter engine!', tag: 'LIFECYCLE');
    AppLogger.syncFlush();
  }

  @override
  void dispose() {
    AppLogger.info('ThumbForgeApp dispose()', tag: 'LIFECYCLE');
    WidgetsBinding.instance.removeObserver(this);
    unawaited(AppLogger.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppLogger.debug('ThumbForgeApp build()', tag: 'UI');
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
