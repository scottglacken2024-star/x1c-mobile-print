import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/printer_state.dart';

class SliceApiResponse {
  final List<int> bytes;
  final String filename;
  final int? printTimeSeconds;
  final double? filamentGrams;
  final String material;
  final String bedType;
  final String layerHeight;

  const SliceApiResponse({
    required this.bytes,
    required this.filename,
    required this.printTimeSeconds,
    required this.filamentGrams,
    required this.material,
    required this.bedType,
    required this.layerHeight,
  });
}

class SlicerApiService {
  static const Duration coldStartTimeout = Duration(seconds: 180);

  String _normalizeUrl(String baseUrl) =>
      baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, String> _authHeaders(String? token) {
    final cleaned = token?.trim() ?? '';
    if (cleaned.isEmpty) return const {};
    return {
      'Authorization': 'Bearer $cleaned',
      'X-API-Key': cleaned,
    };
  }

  Future<Map<String, dynamic>> checkHealth(
    String baseUrl, {
    String? token,
  }) async {
    final uri = Uri.parse('${_normalizeUrl(baseUrl)}/health');
    final response = await http
        .get(uri, headers: _authHeaders(token))
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw HttpException(
        'Health check failed (HTTP ${response.statusCode}): ${response.body}',
      );
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<SliceApiResponse> sliceFile({
    required String baseUrl,
    String? token,
    required File modelFile,
    required String material,
    required String layerHeight,
    required int infillPercent,
    required String supports,
    String bedType = defaultBedType,
    bool autoOrient = false,
  }) async {
    final uri = Uri.parse('${_normalizeUrl(baseUrl)}/slice');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(_authHeaders(token))
      ..fields['material'] = material
      ..fields['layer_height'] = layerHeight
      ..fields['infill_percent'] = infillPercent.toString()
      ..fields['supports'] = supports
      ..fields['bed_type'] = bedType
      ..fields['auto_orient'] = autoOrient.toString()
      ..files.add(
        await http.MultipartFile.fromPath(
          'file',
          modelFile.path,
          filename: p.basename(modelFile.path),
        ),
      );

    final streamed = await request.send().timeout(coldStartTimeout);
    final response = await http.Response.fromStream(streamed);

    if (response.statusCode != 200) {
      var detail = response.body;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
          detail = decoded['detail'].toString();
        }
      } catch (_) {}
      throw HttpException('Slice failed (${response.statusCode}): $detail');
    }

    final disposition = response.headers['content-disposition'] ?? '';
    final fnMatch = RegExp(r'filename="([^"]+)"').firstMatch(disposition);
    final stem = p.basenameWithoutExtension(modelFile.path);
    final filename = fnMatch?.group(1) ?? '$stem.gcode.3mf';

    final timeHeader = response.headers['x-print-time-seconds'];
    final gramsHeader = response.headers['x-filament-grams'];

    return SliceApiResponse(
      bytes: response.bodyBytes,
      filename: filename,
      printTimeSeconds: timeHeader != null ? int.tryParse(timeHeader) : null,
      filamentGrams: gramsHeader != null ? double.tryParse(gramsHeader) : null,
      material: response.headers['x-material'] ?? material,
      bedType: response.headers['x-bed-type'] ?? bedType,
      layerHeight: response.headers['x-layer-height'] ?? layerHeight,
    );
  }
}
