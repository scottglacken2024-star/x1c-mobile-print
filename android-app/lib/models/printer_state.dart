import 'dart:ui';

const String defaultBedType = 'engineering_plate';

const Map<String, String> bedTypeLabels = {
  'engineering_plate': 'Engineering Plate',
  'textured_plate': 'Textured PEI',
  'cool_plate': 'Cool Plate',
  'hot_plate': 'High Temp Plate',
};

const List<String> supportedMaterials = ['PLA', 'PETG', 'ABS', 'ASA', 'TPU'];
const List<String> supportedLayerHeights = ['0.16', '0.20', '0.24'];
const List<int> supportedInfillPresets = [15, 25, 40];

class AmsTray {
  final int slotIndex; // 0..3 for AMS slots 1..4, 254 for external spool
  final String trayType;
  final String colorHex; // RRGGBBAA or RRGGBB
  final String subBrand;
  final bool isEmpty;

  const AmsTray({
    required this.slotIndex,
    required this.trayType,
    required this.colorHex,
    required this.subBrand,
    required this.isEmpty,
  });

  String get displayLabel {
    if (slotIndex == 254) return 'EXT';
    return 'A${slotIndex + 1}';
  }

  /// Maps Bambu tray_type strings (e.g. "PLA-CF", "PETG", "TPU") to supported slicer presets.
  String? get matchedMaterial {
    if (isEmpty || trayType.isEmpty) return null;
    final upper = trayType.toUpperCase();
    for (final mat in supportedMaterials) {
      if (upper.startsWith(mat)) return mat;
    }
    return null;
  }

  Color get color {
    final cleaned = colorHex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      // Bambu sends RRGGBBAA
      final rgb = cleaned.substring(0, 6);
      final alpha = cleaned.substring(6, 8);
      final value = int.tryParse('$alpha$rgb', radix: 16);
      if (value != null) return Color(value);
    }
    return const Color(0xFF6B7280);
  }

  factory AmsTray.fromBambuJson(int slotIndex, Map<String, dynamic> json) {
    final type = ((json['tray_type'] as String?) ?? '').trim();
    final subBrand = ((json['tray_sub_brands'] as String?) ?? '').trim();
    final color = ((json['tray_color'] as String?) ?? '').trim();
    final id = ((json['id'] as String?) ?? '').trim();
    final isEmpty = type.isEmpty && subBrand.isEmpty && (color.isEmpty || color == '00000000');
    final parsedSlot = int.tryParse(id) ?? slotIndex;
    return AmsTray(
      slotIndex: slotIndex == 254 ? 254 : parsedSlot,
      trayType: type,
      colorHex: color,
      subBrand: subBrand,
      isEmpty: isEmpty,
    );
  }

  factory AmsTray.empty(int slotIndex) => AmsTray(
        slotIndex: slotIndex,
        trayType: '',
        colorHex: '',
        subBrand: '',
        isEmpty: true,
      );
}

class PrinterState {
  bool connected;
  bool connecting;
  String gcodeState;
  int progressPercent;
  int remainingMinutes;
  double nozzleTemp;
  double nozzleTarget;
  double bedTemp;
  double bedTarget;
  String subtaskName;
  List<AmsTray> amsTrays;
  AmsTray externalTray;
  String? lastError;

  PrinterState({
    this.connected = false,
    this.connecting = false,
    this.gcodeState = 'OFFLINE',
    this.progressPercent = 0,
    this.remainingMinutes = 0,
    this.nozzleTemp = 0,
    this.nozzleTarget = 0,
    this.bedTemp = 0,
    this.bedTarget = 0,
    this.subtaskName = '',
    List<AmsTray>? amsTrays,
    AmsTray? externalTray,
    this.lastError,
  })  : amsTrays = amsTrays ?? List.generate(4, AmsTray.empty),
        externalTray = externalTray ?? AmsTray.empty(254);

  bool get isPrinting =>
      gcodeState == 'RUNNING' || gcodeState == 'PREPARE';

  bool get isPaused => gcodeState == 'PAUSE';

  void applyPushStatus(Map<String, dynamic> printJson) {
    if (printJson['gcode_state'] is String) {
      gcodeState = (printJson['gcode_state'] as String).toUpperCase();
    }
    if (printJson['mc_percent'] is num) {
      progressPercent = (printJson['mc_percent'] as num).round().clamp(0, 100);
    }
    if (printJson['mc_remaining_time'] is num) {
      remainingMinutes = (printJson['mc_remaining_time'] as num).round().clamp(0, 99999);
    }
    if (printJson['nozzle_temper'] is num) {
      nozzleTemp = (printJson['nozzle_temper'] as num).toDouble();
    }
    if (printJson['nozzle_target_temper'] is num) {
      nozzleTarget = (printJson['nozzle_target_temper'] as num).toDouble();
    }
    if (printJson['bed_temper'] is num) {
      bedTemp = (printJson['bed_temper'] as num).toDouble();
    }
    if (printJson['bed_target_temper'] is num) {
      bedTarget = (printJson['bed_target_temper'] as num).toDouble();
    }
    if (printJson['subtask_name'] is String) {
      subtaskName = printJson['subtask_name'] as String;
    }

    final amsObj = printJson['ams'];
    if (amsObj is Map<String, dynamic>) {
      final amsList = amsObj['ams'];
      if (amsList is List && amsList.isNotEmpty) {
        final firstUnit = amsList.first;
        if (firstUnit is Map<String, dynamic>) {
          final trays = firstUnit['tray'];
          if (trays is List) {
            final parsed = List<AmsTray>.generate(4, AmsTray.empty);
            for (var i = 0; i < trays.length && i < 4; i++) {
              final trayJson = trays[i];
              if (trayJson is Map<String, dynamic>) {
                final tray = AmsTray.fromBambuJson(i, trayJson);
                if (tray.slotIndex >= 0 && tray.slotIndex < 4) {
                  parsed[tray.slotIndex] = tray;
                } else {
                  parsed[i] = tray;
                }
              }
            }
            amsTrays = parsed;
          }
        }
      }
    }

    final vtTray = printJson['vt_tray'];
    if (vtTray is Map<String, dynamic>) {
      externalTray = AmsTray.fromBambuJson(254, vtTray);
    }
  }
}
