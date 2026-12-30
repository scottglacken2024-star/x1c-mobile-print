import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/printer_config.dart';
import '../models/printer_state.dart';
import '../models/sliced_file.dart';
import '../services/bambu_mqtt_service.dart';
import '../services/ftps_service.dart';

class FilesScreen extends StatelessWidget {
  final List<SlicedFile> files;
  final PrinterConfig config;
  final BambuMqttService mqtt;
  final FtpsService ftps;
  final ValueChanged<SlicedFile> onDelete;

  const FilesScreen({
    super.key,
    required this.files,
    required this.config,
    required this.mqtt,
    required this.ftps,
    required this.onDelete,
  });

  void _openPrintDialog(BuildContext context, SlicedFile file) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF16191E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => _PrintConfirmSheet(
        file: file,
        config: config,
        mqtt: mqtt,
        ftps: ftps,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.folder_open, size: 48, color: Color(0xFF4B5563)),
              SizedBox(height: 12),
              Text(
                'No sliced files yet',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 4),
              Text(
                'Slice an STL or 3MF in the Slice tab to save it here for LAN printing.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: files.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final file = files[index];
        final plateLabel = bedTypeLabels[file.bedType] ?? file.bedType;
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1E24),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF262B33)),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 60,
                  height: 60,
                  child: file.thumbnailPath != null &&
                          File(file.thumbnailPath!).existsSync()
                      ? Image.file(File(file.thumbnailPath!), fit: BoxFit.cover)
                      : Container(
                          color: const Color(0xFF262B33),
                          child: const Icon(Icons.view_in_ar, color: Color(0xFF6B7280)),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${file.material} · ${file.layerHeight}mm · ${file.infillPercent}% · $plateLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF9CA3AF)),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${file.formattedDuration} · ${file.formattedWeight}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF00AE42),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                children: [
                  FilledButton(
                    onPressed: () => _openPrintDialog(context, file),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF00AE42),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Print'),
                  ),
                  IconButton(
                    onPressed: () => onDelete(file),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    color: const Color(0xFF9CA3AF),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Delete file',
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PrintConfirmSheet extends StatefulWidget {
  final SlicedFile file;
  final PrinterConfig config;
  final BambuMqttService mqtt;
  final FtpsService ftps;

  const _PrintConfirmSheet({
    required this.file,
    required this.config,
    required this.mqtt,
    required this.ftps,
  });

  @override
  State<_PrintConfirmSheet> createState() => _PrintConfirmSheetState();
}

class _PrintConfirmSheetState extends State<_PrintConfirmSheet> {
  int _selectedSlot = 0; // 0..3 or 254 (external)
  bool _bedLeveling = true;
  bool _flowCali = true;
  bool _timelapse = false;
  bool _uploading = false;
  int _uploadPercent = 0;
  String? _error;
  StreamSubscription<int>? _progressSub;

  @override
  void initState() {
    super.initState();
    // Auto-select first AMS tray matching the sliced file's material.
    for (final tray in widget.mqtt.state.amsTrays) {
      if (tray.matchedMaterial == widget.file.material) {
        _selectedSlot = tray.slotIndex;
        break;
      }
    }
    _progressSub = widget.ftps.progressStream.listen((pct) {
      if (mounted) setState(() => _uploadPercent = pct);
    });
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }

  Future<void> _uploadAndPrint() async {
    if (!widget.config.isPrinterConfigured) {
      setState(() => _error = 'Configure X1C IP, Serial, and Access Code in Settings.');
      return;
    }
    if (!widget.mqtt.state.connected) {
      setState(() => _error = 'X1C is offline over MQTT. Reconnect first.');
      return;
    }

    setState(() {
      _uploading = true;
      _uploadPercent = 0;
      _error = null;
    });

    try {
      final remotePath = await widget.ftps.uploadFile(
        host: widget.config.ip,
        accessCode: widget.config.accessCode,
        localPath: widget.file.localPath,
        remoteFilename: widget.file.filename,
      );

      final useAms = _selectedSlot != 254;
      await widget.mqtt.startPrint(
        remotePath: remotePath,
        useAms: useAms,
        amsSlot: useAms ? _selectedSlot : 0,
        bedLeveling: _bedLeveling,
        flowCali: _flowCali,
        timelapse: _timelapse,
      );

      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sent ${widget.file.filename} to X1C'),
          backgroundColor: const Color(0xFF00AE42),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final trays = [...widget.mqtt.state.amsTrays, widget.mqtt.state.externalTray];
    final plateLabel = bedTypeLabels[widget.file.bedType] ?? widget.file.bedType;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Confirm Print',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.file.filename} · ${widget.file.material} · $plateLabel',
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF9CA3AF)),
            ),
            const SizedBox(height: 14),
            const Text(
              'Spool source',
              style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: trays.map((tray) {
                final label = tray.isEmpty
                    ? tray.displayLabel
                    : '${tray.displayLabel}: ${tray.trayType}';
                return ChoiceChip(
                  selected: _selectedSlot == tray.slotIndex,
                  onSelected: _uploading
                      ? null
                      : (_) => setState(() => _selectedSlot = tray.slotIndex),
                  avatar: CircleAvatar(
                    backgroundColor:
                        tray.isEmpty ? const Color(0xFF374151) : tray.color,
                    radius: 7,
                  ),
                  label: Text(label),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto bed leveling'),
              value: _bedLeveling,
              onChanged: _uploading ? null : (v) => setState(() => _bedLeveling = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Flow dynamics calibration'),
              value: _flowCali,
              onChanged: _uploading ? null : (v) => setState(() => _flowCali = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Timelapse'),
              value: _timelapse,
              onChanged: _uploading ? null : (v) => setState(() => _timelapse = v),
            ),
            if (_uploading) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: _uploadPercent > 0 ? _uploadPercent / 100.0 : null,
                color: const Color(0xFF00AE42),
              ),
              const SizedBox(height: 4),
              Text(
                'Uploading over FTPS… $_uploadPercent%',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: Colors.redAccent),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _uploading ? null : _uploadAndPrint,
              icon: const Icon(Icons.print),
              label: Text(_uploading ? 'Sending…' : 'Upload & Print'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF00AE42),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
