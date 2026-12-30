import 'dart:async';

import 'package:flutter/services.dart';

class FtpsService {
  static const MethodChannel _methodChannel = MethodChannel('com.x1cmobile/ftps');
  static const EventChannel _progressChannel = EventChannel('com.x1cmobile/ftps_progress');

  Stream<int> get progressStream => _progressChannel
      .receiveBroadcastStream()
      .map((event) => (event is Map ? (event['percent'] as num?)?.toInt() : null) ?? 0);

  /// Uploads [localPath] to the X1C SD card over implicit FTPS (port 990) with TLS session reuse.
  /// Returns the uploaded remote path relative to the SD card root (e.g. `cache/model.gcode.3mf`).
  Future<String> uploadFile({
    required String host,
    required String accessCode,
    required String localPath,
    required String remoteFilename,
    int port = 990,
  }) async {
    final result = await _methodChannel.invokeMethod<String>('uploadFile', {
      'host': host.trim(),
      'port': port,
      'accessCode': accessCode.trim(),
      'localPath': localPath,
      'remoteFilename': remoteFilename,
    });
    if (result == null || result.isEmpty) {
      throw StateError('FTPS upload returned an empty path');
    }
    return result;
  }
}
