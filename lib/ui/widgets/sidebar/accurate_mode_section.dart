import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../models/app_enums.dart';
import '../../../state/app_controller.dart';
import 'sidebar_helpers.dart';

class AccurateModeSection extends StatefulWidget {
  const AccurateModeSection({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<AccurateModeSection> createState() => _AccurateModeSectionState();
}

class _AccurateModeSectionState extends State<AccurateModeSection> {
  late final TextEditingController _intervalController;
  late final FocusNode _intervalFocusNode;

  @override
  void initState() {
    super.initState();
    _intervalController = TextEditingController(
      text: widget.controller.config.intervalSeconds.round().toString(),
    );
    _intervalFocusNode = FocusNode()..addListener(_onFocusChange);
    widget.controller.addListener(_syncFromConfig);
  }

  void _syncFromConfig() {
    if (_intervalFocusNode.hasFocus) return;
    final target = widget.controller.config.intervalSeconds.round().toString();
    if (_intervalController.text != target) {
      _intervalController.text = target;
    }
  }

  void _onFocusChange() {
    if (!_intervalFocusNode.hasFocus) {
      _commitInterval();
    }
  }

  void _commitInterval() {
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
    widget.controller.removeListener(_syncFromConfig);
    _intervalFocusNode.removeListener(_onFocusChange);
    _intervalFocusNode.dispose();
    _intervalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final s = ctrl.strings;
    final cfg = ctrl.config;
    final gpus = ctrl.detectedGpus;
    final effectiveGpuId =
        gpus.any((g) => g.id == cfg.selectedGpuId) ? cfg.selectedGpuId : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.accurateMode, style: const TextStyle(fontSize: 13)),
          subtitle: Text(
            cfg.accurateMode ? s.accurateModeOnSub : s.accurateModeOffSub,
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
            onSubmitted: (_) => _commitInterval(),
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
                    style: const TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                for (final gpu in gpus)
                  DropdownMenuItem<String>(
                    value: gpu.id,
                    child: Text(
                      s.gpuDisplayLabel(gpu),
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
          SidebarDropdown<DecodeModePreference>(
            label: s.decodeModeLabel,
            value: cfg.selectedDecodeMode,
            items: DecodeModePreference.values,
            labelBuilder: s.decodeModeOption,
            onChanged: (v) =>
                ctrl.updateConfig(cfg.copyWith(selectedDecodeMode: v)),
          ),
          const SizedBox(height: 10),
          SidebarDropdown<ScaleBackendPreference>(
            label: s.scaleModeLabel,
            value: cfg.scaleBackend,
            items: ScaleBackendPreference.values,
            labelBuilder: s.scaleBackendOption,
            onChanged: (v) => ctrl.updateConfig(cfg.copyWith(scaleBackend: v)),
          ),
          const SizedBox(height: 10),
          SidebarDropdown<SeekStrategyPreference>(
            label: s.seekStrategyLabel,
            value: cfg.seekStrategy,
            items: SeekStrategyPreference.values,
            labelBuilder: s.seekStrategyOption,
            onChanged: (v) => ctrl.updateConfig(cfg.copyWith(seekStrategy: v)),
          ),
          const SizedBox(height: 10),
          SidebarDropdown<HwDownloadFormatPreference>(
            label: s.hwDownloadLabel,
            value: cfg.hwDownloadFormat,
            items: HwDownloadFormatPreference.values,
            labelBuilder: s.hwDownloadOption,
            onChanged: (v) =>
                ctrl.updateConfig(cfg.copyWith(hwDownloadFormat: v)),
          ),
          const SizedBox(height: 10),
          SidebarDropdown<PipeFormatPreference>(
            label: s.pipeFormatLabel,
            value: cfg.pipeFormat,
            items: PipeFormatPreference.values,
            labelBuilder: s.pipeFormatOption,
            onChanged: (v) => ctrl.updateConfig(cfg.copyWith(pipeFormat: v)),
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }
}
