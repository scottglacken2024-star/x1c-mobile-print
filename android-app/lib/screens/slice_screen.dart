import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/printer_config.dart';
import '../models/printer_state.dart';
import '../models/sliced_file.dart';
import '../services/file_library_service.dart';
import '../services/github_slicer_service.dart';
import '../services/slicer_api_service.dart';

class SliceScreen extends StatefulWidget {
  final PrinterConfig config;
  final PrinterState printerState;
  final GithubSlicerService githubSlicer;
  final SlicerApiService slicerApi;
  final FileLibraryService library;
  final ValueChanged<SlicedFile> onSlicedSaved;

  const SliceScreen({
    super.key,
    required this.config,
    required this.printerState,
    required this.githubSlicer,
    required this.slicerApi,
    required this.library,
    required this.onSlicedSaved,
  });

  @override
  State<SliceScreen> createState() => SliceScreenState();
}

class SliceScreenState extends State<SliceScreen> {
  File? _selectedFile;
  int? _selectedAmsSlot; // 0..3 or 254 (external)
  String _material = 'PETG';
  String _layerHeight = '0.20';
  int _infillPercent = 15;
  String _supports = 'none';
  String _bedType = defaultBedType; // engineering_plate
  bool _autoOrient = false;

  bool _slicing = false;
  String? _statusMessage;
  String? _errorMessage;

  void selectAmsTray(AmsTray tray) {
    final matched = tray.matchedMaterial;
    setState(() {
      _selectedAmsSlot = tray.slotIndex;
      if (matched != null) {
        _material = matched;
      }
    });
  }

  Future<void> _pickModel() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['stl', '3mf', 'step', 'stp'],
    );
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null) return;
    setState(() {
      _selectedFile = File(path);
      _errorMessage = null;
      _statusMessage = null;
    });
  }

  Future<void> _sliceAndSave() async {
    final file = _selectedFile;
    if (file == null) {
      setState(() => _errorMessage = 'Pick an .stl, .3mf, or .step file first.');
      return;
    }
    if (!widget.config.isSlicerConfigured) {
      setState(
        () => _errorMessage = widget.config.usesGithubSlicer
            ? 'Add your GitHub token in Settings first.'
            : 'Add your slicer API URL in Settings first.',
      );
      return;
    }

    setState(() {
      _slicing = true;
      _errorMessage = null;
      _statusMessage = widget.config.usesGithubSlicer
          ? 'Preparing GitHub Actions slice job…'
          : 'Waking cloud slicer & slicing…';
    });

    try {
      final res = widget.config.usesGithubSlicer
          ? await widget.githubSlicer.sliceFile(
              repo: widget.config.githubRepo,
              token: widget.config.githubToken,
              modelFile: file,
              material: _material,
              layerHeight: _layerHeight,
              infillPercent: _infillPercent,
              supports: _supports,
              bedType: _bedType,
              autoOrient: _autoOrient,
              onStatus: (msg) {
                if (mounted) setState(() => _statusMessage = msg);
              },
            )
          : await widget.slicerApi.sliceFile(
              baseUrl: widget.config.slicerUrl,
              token: widget.config.slicerToken,
              modelFile: file,
              material: _material,
              layerHeight: _layerHeight,
              infillPercent: _infillPercent,
              supports: _supports,
              bedType: _bedType,
              autoOrient: _autoOrient,
            );

      final saved = await widget.library.saveSlicedFile(
        bytes: res.bytes,
        filename: res.filename,
        material: res.material,
        bedType: res.bedType,
        layerHeight: res.layerHeight,
        infillPercent: _infillPercent,
        supports: _supports,
        printTimeSeconds: res.printTimeSeconds,
        filamentGrams: res.filamentGrams,
      );

      if (!mounted) return;
      setState(() {
        _slicing = false;
        _statusMessage = 'Saved ${saved.filename} (${saved.formattedDuration}, ${saved.formattedWeight})';
      });
      widget.onSlicedSaved(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _slicing = false;
        _statusMessage = null;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final allTrays = [...widget.printerState.amsTrays, widget.printerState.externalTray];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SectionCard(
          title: '1. 3D Model',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _slicing ? null : _pickModel,
                icon: const Icon(Icons.upload_file),
                label: Text(
                  _selectedFile == null
                      ? 'Pick .STL / .3MF / .STEP'
                      : p.basename(_selectedFile!.path),
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                  side: const BorderSide(color: Color(0xFF334155)),
                ),
              ),
              if (_selectedFile != null) ...[
                const SizedBox(height: 6),
                Text(
                  _selectedFile!.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '2. Target AMS Slot & Material',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: allTrays.map((tray) {
                  final selected = _selectedAmsSlot == tray.slotIndex;
                  final label = tray.isEmpty
                      ? '${tray.displayLabel} (Empty)'
                      : '${tray.displayLabel} · ${tray.trayType}';
                  return ChoiceChip(
                    selected: selected,
                    onSelected: tray.isEmpty ? null : (_) => selectAmsTray(tray),
                    avatar: CircleAvatar(
                      backgroundColor:
                          tray.isEmpty ? const Color(0xFF374151) : tray.color,
                      radius: 7,
                    ),
                    label: Text(label),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              const Text(
                'Material preset',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: supportedMaterials.map((mat) {
                  return ChoiceChip(
                    selected: _material == mat,
                    label: Text(mat),
                    onSelected: (_) => setState(() => _material = mat),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '3. Slice Settings',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Build plate',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _bedType,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: bedTypeLabels.entries
                    .map(
                      (e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value),
                      ),
                    )
                    .toList(),
                onChanged: _slicing
                    ? null
                    : (val) {
                        if (val != null) setState(() => _bedType = val);
                      },
              ),
              if (_material == 'PLA' && _bedType == 'engineering_plate') ...[
                const SizedBox(height: 6),
                const Text(
                  'Tip: Bambu PLA Basic does not support Engineering Plate — switch plate to Textured PEI, Cool Plate, or High Temp Plate.',
                  style: TextStyle(fontSize: 11.5, color: Colors.amber),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Layer height (mm)',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: supportedLayerHeights
                    .map((lh) => ButtonSegment(value: lh, label: Text(lh)))
                    .toList(),
                selected: {_layerHeight},
                onSelectionChanged: (s) => setState(() => _layerHeight = s.first),
              ),
              const SizedBox(height: 12),
              const Text(
                'Infill',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 6),
              SegmentedButton<int>(
                segments: supportedInfillPresets
                    .map((pct) => ButtonSegment(value: pct, label: Text('$pct%')))
                    .toList(),
                selected: {_infillPercent},
                onSelectionChanged: (s) => setState(() => _infillPercent = s.first),
              ),
              const SizedBox(height: 12),
              const Text(
                'Supports',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'none', label: Text('Off')),
                  ButtonSegment(value: 'tree', label: Text('Tree')),
                  ButtonSegment(value: 'normal', label: Text('Normal')),
                ],
                selected: {_supports},
                onSelectionChanged: (s) => setState(() => _supports = s.first),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-orient model'),
                subtitle: const Text('Let OrcaSlicer pick the best flat face'),
                value: _autoOrient,
                onChanged: _slicing ? null : (v) => setState(() => _autoOrient = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_statusMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F2A1D),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF00AE42)),
            ),
            child: Row(
              children: [
                if (_slicing)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(Icons.check_circle, color: Color(0xFF00AE42), size: 18),
                const SizedBox(width: 10),
                Expanded(child: Text(_statusMessage!, style: const TextStyle(fontSize: 12.5))),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF2D1619),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.redAccent),
            ),
            child: Text(
              _errorMessage!,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFFFCA5A5)),
            ),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          onPressed: _slicing ? null : _sliceAndSave,
          icon: _slicing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.layers),
          label: Text(_slicing ? 'Slicing…' : 'Slice & Save'),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF00AE42),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1E24),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF262B33)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: Color(0xFFE5E7EB),
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
