import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../models/printer_config.dart';
import '../models/printer_state.dart';

/// Builds the Bambu Lab X1C LAN `project_file` MQTT payload.
Map<String, dynamic> buildProjectFileCommand({
  required String filename,
  required bool useAms,
  required int amsSlot,
  required bool bedLeveling,
  required bool flowCali,
  required bool timelapse,
  String remoteDir = 'cache',
  int sequenceId = 1,
}) {
  final cleanName = filename.split('/').last;
  final subtaskName = cleanName.replaceAll(
    RegExp(r'\.gcode\.3mf$|\.3mf$', caseSensitive: false),
    '',
  );
  final normalizedDir = remoteDir.trim().replaceAll(RegExp(r'^/+|/+$'), '');
  final url = normalizedDir.isEmpty
      ? 'file:///sdcard/$cleanName'
      : 'file:///sdcard/$normalizedDir/$cleanName';

  return {
    'print': {
      'sequence_id': sequenceId.toString(),
      'command': 'project_file',
      'param': 'Metadata/plate_1.gcode',
      'subtask_name': subtaskName,
      'url': url,
      'timelapse': timelapse,
      'bed_leveling': bedLeveling,
      'flow_cali': flowCali,
      'vibration_cali': true,
      'layer_inspect': true,
      'use_ams': useAms,
      'ams_mapping': useAms ? [amsSlot] : [254],
      'profile_id': '0',
      'project_id': '0',
      'subtask_id': '0',
      'task_id': '0',
    },
  };
}

class BambuMqttService extends ChangeNotifier {
  static const int mqttPort = 8883;

  final PrinterState state = PrinterState();
  MqttServerClient? _client;
  PrinterConfig? _config;
  int _sequenceId = 1;

  int _nextSequenceId() => _sequenceId++;

  String get _requestTopic => 'device/${_config!.serial.trim()}/request';
  String get _reportTopic => 'device/${_config!.serial.trim()}/report';

  Future<void> connect(PrinterConfig config) async {
    await disconnect();
    _config = config;

    if (!config.isPrinterConfigured) {
      state.lastError = 'Configure X1C IP, Serial, and Access Code in Settings.';
      notifyListeners();
      return;
    }

    state.connecting = true;
    state.lastError = null;
    notifyListeners();

    final clientId = 'x1c_mobile_${DateTime.now().millisecondsSinceEpoch}';
    final client = MqttServerClient.withPort(
      config.ip.trim(),
      clientId,
      mqttPort,
    );
    client.secure = true;
    client.keepAlivePeriod = 30;
    client.connectTimeoutPeriod = 10000;
    client.logging(on: false);
    // Bambu LAN printers present a self-signed certificate on port 8883.
    client.onBadCertificate = (dynamic _) => true;

    client.onDisconnected = () {
      state.connected = false;
      state.connecting = false;
      state.gcodeState = 'OFFLINE';
      notifyListeners();
    };

    client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(clientId)
        .authenticateAs('bblp', config.accessCode.trim())
        .startClean()
        .withWillQos(MqttQos.atLeastOnce);

    try {
      await client.connect();
      if (client.connectionStatus?.state != MqttConnectionState.connected) {
        final code = client.connectionStatus?.returnCode;
        state.connected = false;
        state.connecting = false;
        state.lastError = 'MQTT connection failed ($code)';
        notifyListeners();
        return;
      }

      _client = client;
      state.connected = true;
      state.connecting = false;
      state.lastError = null;
      notifyListeners();

      client.subscribe(_reportTopic, MqttQos.atMostOnce);
      client.updates?.listen(_handleMessages);

      requestPushAll();
    } catch (e) {
      state.connected = false;
      state.connecting = false;
      state.lastError = 'Connect error: $e';
      notifyListeners();
    }
  }

  void _handleMessages(List<MqttReceivedMessage<MqttMessage>> messages) {
    var updated = false;
    for (final received in messages) {
      final msg = received.payload;
      if (msg is! MqttPublishMessage) continue;
      final payloadStr = MqttPublishPayload.bytesToStringAsString(
        msg.payload.message,
      );
      try {
        final decoded = jsonDecode(payloadStr);
        if (decoded is Map<String, dynamic>) {
          final printObj = decoded['print'];
          if (printObj is Map<String, dynamic>) {
            state.applyPushStatus(printObj);
            updated = true;
          }
        }
      } catch (_) {
        // Ignore malformed telemetry chunks.
      }
    }
    if (updated) {
      notifyListeners();
    }
  }

  void _publishJson(Map<String, dynamic> payload) {
    final client = _client;
    if (client == null ||
        _config == null ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      throw StateError('Not connected to X1C over MQTT');
    }
    final builder = MqttClientPayloadBuilder();
    builder.addUTF8String(jsonEncode(payload));
    client.publishMessage(_requestTopic, MqttQos.atLeastOnce, builder.payload!);
  }

  void requestPushAll() {
    if (!state.connected) return;
    _publishJson({
      'pushing': {
        'sequence_id': _nextSequenceId().toString(),
        'command': 'pushall',
        'version': 1,
        'push_target': 1,
      },
    });
  }

  Future<void> startPrint({
    required String remotePath,
    required bool useAms,
    required int amsSlot,
    required bool bedLeveling,
    required bool flowCali,
    required bool timelapse,
  }) async {
    final segments = remotePath.split('/');
    final filename = segments.last;
    final remoteDir = segments.length > 1
        ? segments.sublist(0, segments.length - 1).join('/')
        : '';

    final payload = buildProjectFileCommand(
      filename: filename,
      remoteDir: remoteDir,
      useAms: useAms,
      amsSlot: amsSlot,
      bedLeveling: bedLeveling,
      flowCali: flowCali,
      timelapse: timelapse,
      sequenceId: _nextSequenceId(),
    );
    _publishJson(payload);
  }

  void pausePrint() {
    _publishJson({
      'print': {
        'sequence_id': _nextSequenceId().toString(),
        'command': 'pause',
      },
    });
  }

  void resumePrint() {
    _publishJson({
      'print': {
        'sequence_id': _nextSequenceId().toString(),
        'command': 'resume',
      },
    });
  }

  void stopPrint() {
    _publishJson({
      'print': {
        'sequence_id': _nextSequenceId().toString(),
        'command': 'stop',
      },
    });
  }

  Future<void> disconnect() async {
    final old = _client;
    _client = null;
    if (old != null) {
      try {
        old.disconnect();
      } catch (_) {}
    }
    state.connected = false;
    state.connecting = false;
    state.gcodeState = 'OFFLINE';
    notifyListeners();
  }

  @override
  void dispose() {
    _client?.disconnect();
    super.dispose();
  }
}
