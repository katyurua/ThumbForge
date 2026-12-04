import 'dart:io';
import 'dart:math' as math;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/thumbnail_config.dart';
import '../../state/app_controller.dart';

class SidebarPanel extends StatefulWidget {
  const SidebarPanel({
    super.key,
    required this.controller,
    required this.onPickVideos,
  });

  final AppController controller;
  final VoidCallback onPickVideos;

  @override
  State<SidebarPanel> createState() => _SidebarPanelState();
}

class _SidebarPanelState extends State<SidebarPanel> {
  late final TextEditingController _intervalController;
  late final FocusNode _intervalFocusNode;

  @override
  void initState() {
    super.initState();
    _intervalController = TextEditingController(
      text: widget.controller.config.intervalSeconds.round().toString(),
    );
    _intervalFocusNode = FocusNode()..addListener(_onIntervalFocusChange);
    widget.controller.addListener(_syncIntervalTextFromConfig);
  }

  void _syncIntervalTextFromConfig() {
    if (_intervalFocusNode.hasFocus) return;
    final target = widget.controller.config.intervalSeconds.round().toString();
    if (_intervalController.text != target) {
      _intervalController.text = target;
    }
  }

  void _onIntervalFocusChange() {
    if (!_intervalFocusNode.hasFocus) {
      _commitIntervalInput();
    }
  }

  void _commitIntervalInput() {
    final raw = _intervalController.text.trim();
    final parsed = int.tryParse(raw);
    final normalized =
        (parsed == null || parsed < 1) ? 1 : parsed.clamp(1, 3600);
    final normalizedText = normalized.toString();

    if (_intervalController.text != normalizedText) {
      _intervalController.text = normalizedText;
      _intervalController.selection =
          TextSelection.collapsed(offset: normalizedText.length);
    }

    if (widget.controller.config.intervalSeconds != normalized.toDouble()) {
      widget.controller.updateConfig(
        widget.controller.config.copyWith(
          intervalSeconds: normalized.toDouble(),
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncIntervalTextFromConfig);
    _intervalFocusNode.removeListener(_onIntervalFocusChange);
    _intervalFocusNode.dispose();
    _intervalController.dispose();
    super.dispose();
  }

  Future<void> _pickCustomOutputDir() async {
    final dir = await getDirectoryPath(confirmButtonText: widget.controller.strings.pickOutputDialog);
    if (dir != null && dir.isNotEmpty) {
      widget.controller.updateConfig(
        widget.controller.config.copyWith(
          outputDirMode: OutputDirectoryMode.custom,
          customOutputDir: dir,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final cfg = ctrl.config;
    final s = ctrl.strings;
    final metrics = cfg.computeLayoutMetrics();

    final gpus = ctrl.detectedGpus;
    final effectiveGpuId =
        gpus.any((g) => g.id == cfg.selectedGpuId) ? cfg.selectedGpuId : '';

    return Container(
      color: const Color(0xFF12151E),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: widget.onPickVideos,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(s.addVideosBtn),
                ),
              ),
              if (ctrl.videos.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: s.clearList,
                  onPressed: ctrl.clearVideos,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                ),
              ],
            ],
          ),
          if (ctrl.videos.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              constraints: const BoxConstraints(maxHeight: 150),
              decoration: BoxDecoration(
                color: const Color(0xFF171B26),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF252B3B)),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: ctrl.videos.length,
                itemBuilder: (ctx, i) {
                  final v = ctrl.videos[i];
                  final selected = i == ctrl.currentIndex;
                  final cached = v.frames.isNotEmpty &&
                      v.extractedSignature == ctrl.currentExtractionSignature;
                  return ListTile(
                    dense: true,
                    selected: selected,
                    selectedTileColor:
                        const Color(0xFF4F8CFF).withValues(alpha: 0.16),
                    title: Text(
                      v.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                    leading: Icon(
                      cached ? Icons.check_circle : Icons.circle_outlined,
                      size: 14,
                      color: cached
                          ? const Color(0xFF22C55E)
                          : const Color(0xFF6B7280),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 15),
                      onPressed: () => ctrl.removeVideoAt(i),
                    ),
                    onTap: () => ctrl.selectIndex(i),
                  );
                },
              ),
            ),
          ],

          const SizedBox(height: 14),
          _sectionTitle(s.secGridSize),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _stepperBox(
                  label: s.columns,
                  value: cfg.columns,
                  min: 1,
                  max: 10,
                  onChanged: (v) => ctrl.updateConfig(cfg.copyWith(columns: v)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _stepperBox(
                  label: s.rows,
                  value: cfg.rows,
                  min: 1,
                  max: 12,
                  onChanged: (v) => ctrl.updateConfig(cfg.copyWith(rows: v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.useOutputWidth, style: const TextStyle(fontSize: 13)),
            subtitle: Text(
              cfg.useOutputWidth
                  ? s.useOutputWidthOnSub(metrics.tileWidth, metrics.leftPadding, metrics.rightPadding)
                  : s.useOutputWidthOffSub(metrics.totalWidth),
              style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
            ),
            value: cfg.useOutputWidth,
            onChanged: (v) =>
                ctrl.updateConfig(cfg.copyWith(useOutputWidth: v)),
          ),
          if (cfg.useOutputWidth)
            _sliderRow(
              label: s.outputWidthLabel(cfg.outputWidth),
              value: cfg.outputWidth.toDouble(),
              min: 640,
              max: 4096,
              divisions: 54,
              onChanged: (v) =>
                  ctrl.updateConfig(cfg.copyWith(outputWidth: v.round())),
            )
          else
            _sliderRow(
              label: s.tileWidthLabel(cfg.tileWidth),
              value: cfg.tileWidth.toDouble(),
              min: 160,
              max: 960,
              divisions: 16,
              onChanged: (v) =>
                  ctrl.updateConfig(cfg.copyWith(tileWidth: v.round())),
            ),

          _sliderRow(
            label: s.spacingLabel(cfg.spacing),
            value: cfg.spacing.toDouble(),
            min: 0,
            max: 32,
            divisions: 16,
            onChanged: (v) =>
                ctrl.updateConfig(cfg.copyWith(spacing: v.round())),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.enableRoundedCorners, style: const TextStyle(fontSize: 13)),
            value: cfg.enableRoundedCorners,
            onChanged: (v) =>
                ctrl.updateConfig(cfg.copyWith(enableRoundedCorners: v)),
          ),
          if (cfg.enableRoundedCorners)
            _sliderRow(
              label: s.cornerRadiusLabel(cfg.cornerRadius),
              value: cfg.cornerRadius.toDouble(),
              min: 1,
              max: 24,
              divisions: 23,
              onChanged: (v) =>
                  ctrl.updateConfig(cfg.copyWith(cornerRadius: v.round())),
            ),

          const SizedBox(height: 6),
          _sectionTitle(s.secModeAppearance),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.accurateMode, style: const TextStyle(fontSize: 13)),
            subtitle: Text(
              cfg.accurateMode
                  ? s.accurateModeOnSub
                  : s.accurateModeOffSub,
              style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
            ),
            value: cfg.accurateMode,
            onChanged: (v) => ctrl.updateConfig(cfg.copyWith(accurateMode: v)),
          ),
          if (cfg.accurateMode) ...[
            const SizedBox(height: 6),
            TextField(
              controller: _intervalController,
              focusNode: _intervalFocusNode,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: s.intervalLabel,
                hintText: s.intervalHint,
                suffixText: s.intervalSuffix,
              ),
              onSubmitted: (_) => _commitIntervalInput(),
            ),
            if (gpus.length > 1) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: effectiveGpuId,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  labelText: s.gpuSelectLabel,
                ),
                items: [
                  DropdownMenuItem<String>(
                    value: '',
                    child: Text(
                      s.gpuAutoPriority,
                      style: TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  for (final gpu in gpus)
                    DropdownMenuItem<String>(
                      value: gpu.id,
                      child: Text(
                        gpu.displayLabel,
                        style: const TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    ctrl.updateConfig(cfg.copyWith(selectedGpuId: v));
                  }
                },
              ),
            ],
            const SizedBox(height: 10),
            DropdownButtonFormField<DecodeModePreference>(
              initialValue: cfg.selectedDecodeMode,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: s.decodeModeLabel,
              ),
              items: DecodeModePreference.values
                  .map(
                    (m) => DropdownMenuItem<DecodeModePreference>(
                      value: m,
                      child: Text(
                        s.decodeModeOption(m),
                        style: const TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  ctrl.updateConfig(cfg.copyWith(selectedDecodeMode: v));
                }
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<ScaleBackendPreference>(
              initialValue: cfg.scaleBackend,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: s.scaleModeLabel,
              ),
              items: ScaleBackendPreference.values
                  .map(
                    (m) => DropdownMenuItem<ScaleBackendPreference>(
                      value: m,
                      child: Text(
                        s.scaleBackendOption(m),
                        style: const TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  ctrl.updateConfig(cfg.copyWith(scaleBackend: v));
                }
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<SeekStrategyPreference>(
              initialValue: cfg.seekStrategy,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: s.seekStrategyLabel,
              ),
              items: SeekStrategyPreference.values
                  .map(
                    (m) => DropdownMenuItem<SeekStrategyPreference>(
                      value: m,
                      child: Text(
                        s.seekStrategyOption(m),
                        style: const TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  ctrl.updateConfig(cfg.copyWith(seekStrategy: v));
                }
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<HwDownloadFormatPreference>(
              initialValue: cfg.hwDownloadFormat,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: s.hwDownloadLabel,
              ),
              items: HwDownloadFormatPreference.values
                  .map(
                    (m) => DropdownMenuItem<HwDownloadFormatPreference>(
                      value: m,
                      child: Text(
                        s.hwDownloadOption(m),
                        style: const TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  ctrl.updateConfig(cfg.copyWith(hwDownloadFormat: v));
                }
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<PipeFormatPreference>(
              initialValue: cfg.pipeFormat,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: s.pipeFormatLabel,
              ),
              items: PipeFormatPreference.values
                  .map(
                    (m) => DropdownMenuItem<PipeFormatPreference>(
                      value: m,
                      child: Text(
                        s.pipeFormatOption(m),
                        style: const TextStyle(fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  ctrl.updateConfig(cfg.copyWith(pipeFormat: v));
                }
              },
            ),
            const SizedBox(height: 6),
          ],

          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.autoGenAll, style: const TextStyle(fontSize: 13)),
            value: cfg.autoGenerateAllPreviews,
            onChanged: (v) =>
                ctrl.updateConfig(cfg.copyWith(autoGenerateAllPreviews: v)),
          ),
          Builder(
            builder: (_) {
              final maxSafeWorkers =
                  math.max(1, Platform.numberOfProcessors - 1);
              final clampedVal =
                  cfg.workerConcurrency.clamp(0, maxSafeWorkers);
              return _sliderRow(
                label: clampedVal == 0
                    ? s.concurrencyAuto(maxSafeWorkers)
                    : s.concurrencyManual(clampedVal, maxSafeWorkers),
                value: clampedVal.toDouble(),
                min: 0,
                max: maxSafeWorkers.toDouble(),
                divisions: maxSafeWorkers,
                onChanged: (v) => ctrl.updateConfig(
                  cfg.copyWith(workerConcurrency: v.round()),
                ),
              );
            },
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.showHeader, style: const TextStyle(fontSize: 13)),
            value: cfg.showHeader,
            onChanged: (v) => ctrl.updateConfig(cfg.copyWith(showHeader: v)),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.showTimestamps, style: const TextStyle(fontSize: 13)),
            value: cfg.showTimestamps,
            onChanged: (v) =>
                ctrl.updateConfig(cfg.copyWith(showTimestamps: v)),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(s.backgroundColor, style: const TextStyle(fontSize: 12)),
              const Spacer(),
              for (final colorVal in kBackgroundColorPresets)
                GestureDetector(
                  onTap: () => ctrl.updateConfig(
                    cfg.copyWith(backgroundColorValue: colorVal),
                  ),
                  child: Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: BoxDecoration(
                      color: Color(colorVal),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: cfg.backgroundColorValue == colorVal
                            ? const Color(0xFF4F8CFF)
                            : const Color(0xFF6B7280),
                        width: cfg.backgroundColorValue == colorVal ? 2.5 : 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 16),
          _sectionTitle(s.secOutput),
          const SizedBox(height: 8),
          DropdownButtonFormField<OutputFormat>(
            initialValue: cfg.outputFormat,
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              labelText: s.imageFormat,
            ),
            items: OutputFormat.values
                .map(
                  (f) => DropdownMenuItem(
                    value: f,
                    child: Text(
                      '${f.label} — ${f.description}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) {
                ctrl.updateConfig(cfg.copyWith(outputFormat: v));
              }
            },
          ),
          if (cfg.outputFormat == OutputFormat.webp)
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(s.webpLossless, style: const TextStyle(fontSize: 13)),
              value: cfg.webpLossless,
              onChanged: (v) =>
                  ctrl.updateConfig(cfg.copyWith(webpLossless: v)),
            ),
          if (cfg.outputFormat.supportsQuality &&
              !(cfg.outputFormat == OutputFormat.webp && cfg.webpLossless))
            _sliderRow(
              label: s.qualityLabel(cfg.quality),
              value: cfg.quality.toDouble(),
              min: 20,
              max: 100,
              divisions: 16,
              onChanged: (v) =>
                  ctrl.updateConfig(cfg.copyWith(quality: v.round())),
            ),
          const SizedBox(height: 10),
          DropdownButtonFormField<OutputDirectoryMode>(
            initialValue: cfg.outputDirMode,
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              labelText: s.saveLocation,
            ),
            items: OutputDirectoryMode.values
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(s.outputDirModeLabel(m), style: const TextStyle(fontSize: 13)),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) {
                ctrl.updateConfig(cfg.copyWith(outputDirMode: v));
              }
            },
          ),
          if (cfg.outputDirMode == OutputDirectoryMode.custom) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    cfg.customOutputDir.isEmpty ? s.notSelected : cfg.customOutputDir,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _pickCustomOutputDir,
                  child: Text(s.browse),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: Color(0xFF9CA3AF),
        letterSpacing: 0.4,
      ),
    );
  }

  Widget _stepperBox({
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF171B26),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF252B3B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: value > min ? () => onChanged(value - 1) : null,
                child: Icon(
                  Icons.remove_circle_outline,
                  size: 18,
                  color: value > min ? Colors.white : const Color(0xFF4B5563),
                ),
              ),
              Text(
                '$value',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              InkWell(
                onTap: value < max ? () => onChanged(value + 1) : null,
                child: Icon(
                  Icons.add_circle_outline,
                  size: 18,
                  color: value < max ? Colors.white : const Color(0xFF4B5563),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
