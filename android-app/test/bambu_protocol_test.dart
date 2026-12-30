import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:x1c_mobile_print/models/printer_config.dart';
import 'package:x1c_mobile_print/models/printer_state.dart';
import 'package:x1c_mobile_print/services/bambu_mqtt_service.dart';
import 'package:x1c_mobile_print/services/github_slicer_service.dart';

void main() {
  test('default build plate is engineering_plate', () {
    expect(defaultBedType, 'engineering_plate');
    expect(bedTypeLabels[defaultBedType], 'Engineering Plate');
  });

  test('PrinterConfig defaults to free GitHub Actions slicer mode', () {
    const cfg = PrinterConfig();
    expect(cfg.usesGithubSlicer, isTrue);
    expect(cfg.githubRepo, PrinterConfig.defaultGithubRepo);
    expect(cfg.isSlicerConfigured, isFalse);

    final withToken = cfg.copyWith(githubToken: 'ghp_example');
    expect(withToken.isSlicerConfigured, isTrue);

    final roundTripped = PrinterConfig.fromJson(withToken.toJson());
    expect(roundTripped.usesGithubSlicer, isTrue);
    expect(roundTripped.githubRepo, PrinterConfig.defaultGithubRepo);
    expect(roundTripped.githubToken, 'ghp_example');
  });

  test('parseSlicedArtifactZip extracts .gcode.3mf and metadata.json', () {
    final fake3mf = utf8.encode('PK-fake-3mf-data');
    final metaJson = utf8.encode(jsonEncode({
      'filename': 'cube.gcode.3mf',
      'material': 'PETG',
      'bed_type': 'engineering_plate',
      'layer_height': '0.20',
      'print_time_seconds': 998,
      'filament_grams': 2.41,
    }));

    final archive = Archive()
      ..addFile(ArchiveFile('cube.gcode.3mf', fake3mf.length, fake3mf))
      ..addFile(ArchiveFile('metadata.json', metaJson.length, metaJson));
    final zipBytes = ZipEncoder().encode(archive)!;

    final parsed = parseSlicedArtifactZip(
      zipBytes,
      fallbackFilename: 'fallback.gcode.3mf',
      fallbackMaterial: 'PLA',
      fallbackBedType: 'textured_plate',
      fallbackLayerHeight: '0.16',
    );

    expect(parsed.filename, 'cube.gcode.3mf');
    expect(parsed.bytes, fake3mf);
    expect(parsed.material, 'PETG');
    expect(parsed.bedType, 'engineering_plate');
    expect(parsed.layerHeight, '0.20');
    expect(parsed.printTimeSeconds, 998);
    expect(parsed.filamentGrams, closeTo(2.41, 0.001));
  });

  test('PrinterState.applyPushStatus parses X1C telemetry and AMS trays', () {
    final state = PrinterState();
    state.applyPushStatus({
      'gcode_state': 'RUNNING',
      'mc_percent': 42,
      'mc_remaining_time': 27,
      'nozzle_temper': 220.4,
      'nozzle_target_temper': 220.0,
      'bed_temper': 55.2,
      'bed_target_temper': 55.0,
      'subtask_name': 'benchy',
      'ams': {
        'ams': [
          {
            'id': '0',
            'tray': [
              {
                'id': '0',
                'tray_type': 'PLA',
                'tray_color': '161616FF',
                'tray_sub_brands': 'PLA Basic',
              },
              {
                'id': '1',
                'tray_type': 'PETG',
                'tray_color': 'FFFFFFFF',
                'tray_sub_brands': 'PETG HF',
              },
              {
                'id': '2',
                'tray_type': 'PLA-CF',
                'tray_color': 'C12E1FFF',
                'tray_sub_brands': 'PLA-CF',
              },
              {
                'id': '3',
              },
            ],
          }
        ],
      },
      'vt_tray': {
        'id': '254',
        'tray_type': 'TPU',
        'tray_color': '00AE42FF',
        'tray_sub_brands': 'TPU 95A',
      },
    });

    expect(state.gcodeState, 'RUNNING');
    expect(state.isPrinting, isTrue);
    expect(state.progressPercent, 42);
    expect(state.remainingMinutes, 27);
    expect(state.nozzleTemp, closeTo(220.4, 0.01));
    expect(state.bedTemp, closeTo(55.2, 0.01));
    expect(state.subtaskName, 'benchy');

    expect(state.amsTrays[0].trayType, 'PLA');
    expect(state.amsTrays[0].matchedMaterial, 'PLA');
    expect(state.amsTrays[0].isEmpty, isFalse);

    expect(state.amsTrays[1].trayType, 'PETG');
    expect(state.amsTrays[1].matchedMaterial, 'PETG');

    expect(state.amsTrays[2].matchedMaterial, 'PLA');
    expect(state.amsTrays[3].isEmpty, isTrue);

    expect(state.externalTray.slotIndex, 254);
    expect(state.externalTray.matchedMaterial, 'TPU');
  });

  test('buildProjectFileCommand maps AMS slot 2 correctly', () {
    final cmd = buildProjectFileCommand(
      filename: 'benchy.gcode.3mf',
      useAms: true,
      amsSlot: 1,
      bedLeveling: true,
      flowCali: false,
      timelapse: false,
      sequenceId: 7,
    );

    final print = cmd['print'] as Map<String, dynamic>;
    expect(print['command'], 'project_file');
    expect(print['sequence_id'], '7');
    expect(print['url'], 'file:///sdcard/cache/benchy.gcode.3mf');
    expect(print['param'], 'Metadata/plate_1.gcode');
    expect(print['subtask_name'], 'benchy');
    expect(print['use_ams'], isTrue);
    expect(print['ams_mapping'], [1]);
    expect(print['bed_leveling'], isTrue);
    expect(print['flow_cali'], isFalse);
    expect(print['timelapse'], isFalse);
  });

  test('buildProjectFileCommand handles external spool (use_ams false)', () {
    final cmd = buildProjectFileCommand(
      filename: 'gasket.gcode.3mf',
      useAms: false,
      amsSlot: 0,
      bedLeveling: false,
      flowCali: true,
      timelapse: true,
      sequenceId: 9,
    );

    final print = cmd['print'] as Map<String, dynamic>;
    expect(print['use_ams'], isFalse);
    expect(print['ams_mapping'], [254]);
    expect(print['url'], 'file:///sdcard/cache/gasket.gcode.3mf');
  });
}
