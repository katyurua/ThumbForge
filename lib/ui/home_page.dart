import 'dart:async';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_logger.dart';
import '../state/app_controller.dart';
import 'widgets/preview_pane.dart';
import 'widgets/sidebar_panel.dart';
import 'widgets/top_bar.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final AppController _ctrl = AppController();
  bool _isDraggingOver = false;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    AppLogger.info('HomePage.initState()', tag: 'UI');
    _ctrl.addListener(_onChanged);
    unawaited(_ctrl.init());
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppLogger.info('HomePage.dispose()', tag: 'UI');
    _ctrl.removeListener(_onChanged);
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pickVideos() async {
    AppLogger.info('HomePage._pickVideos() opening file selector', tag: 'UI');
    try {
      final typeGroup = XTypeGroup(
        label: _ctrl.strings.videoFileTypeLabel,
        extensions: [
          'mp4',
          'mkv',
          'avi',
          'mov',
          'wmv',
          'flv',
          'webm',
          'm4v',
          'ts',
          'mts',
          'm2ts',
          'mpg',
          'mpeg',
          '3gp',
        ],
      );
      final files = await openFiles(acceptedTypeGroups: [typeGroup]);
      AppLogger.info(
        'HomePage._pickVideos() selected ${files.length} file(s): ${files.map((f) => f.path).toList()}',
        tag: 'UI',
      );
      if (files.isNotEmpty) {
        await _ctrl.addVideoPaths(files.map((f) => f.path).toList());
      }
    } catch (e, st) {
      AppLogger.error('HomePage._pickVideos() failed', e, st, 'UI');
    }
  }

  Future<void> _handleDrop(DropDoneDetails details) async {
    AppLogger.info(
      'HomePage._handleDrop() received ${details.files.length} item(s)',
      tag: 'UI',
    );
    setState(() => _isDraggingOver = false);
    try {
      final paths = details.files
          .map((f) => f.path)
          .where((p) => p.isNotEmpty)
          .toList();
      AppLogger.info('HomePage._handleDrop() valid paths: $paths', tag: 'UI');
      if (paths.isNotEmpty) {
        await _ctrl.addVideoPaths(paths);
      }
    } catch (e, st) {
      AppLogger.error('HomePage._handleDrop() failed', e, st, 'UI');
    }
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            AppLogger.debug('KeyDown arrowLeft', tag: 'UI');
            _ctrl.previousVideo();
          } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            AppLogger.debug('KeyDown arrowRight', tag: 'UI');
            _ctrl.nextVideo();
          }
        }
      },
      child: DropTarget(
        onDragEntered: (_) {
          AppLogger.debug('DropTarget onDragEntered', tag: 'UI');
          setState(() => _isDraggingOver = true);
        },
        onDragExited: (_) {
          AppLogger.debug('DropTarget onDragExited', tag: 'UI');
          setState(() => _isDraggingOver = false);
        },
        onDragDone: _handleDrop,
        child: Scaffold(
          body: Stack(
            children: [
              Column(
                children: [
                  TopBar(controller: _ctrl),
                  const Divider(height: 1, color: Color(0xFF232836)),
                  Expanded(
                    child: Row(
                      children: [
                        SizedBox(
                          width: 350,
                          child: SidebarPanel(
                            controller: _ctrl,
                            onPickVideos: _pickVideos,
                          ),
                        ),
                        const VerticalDivider(
                          width: 1,
                          color: Color(0xFF232836),
                        ),
                        Expanded(
                          child: PreviewPane(
                            controller: _ctrl,
                            onPickVideos: _pickVideos,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_isDraggingOver)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: const Color(0xAA0E1015),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 36,
                            vertical: 28,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A2233),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFF4F8CFF),
                              width: 2,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.video_file_outlined,
                                size: 48,
                                color: Color(0xFF4F8CFF),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _ctrl.strings.dropOverlay,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
