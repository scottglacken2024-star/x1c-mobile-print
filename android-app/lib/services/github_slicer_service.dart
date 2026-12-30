import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/printer_state.dart';
import 'slicer_api_service.dart';

const String defaultGithubRepo = 'scottglacken2024-star/x1c-mobile-print';
const String slicerInboxTag = 'slicer-inbox';
const String sliceWorkflowFile = 'slice.yml';

/// Extracts the `.gcode.3mf` bytes and `metadata.json` fields from a GitHub Actions
/// artifact zip downloaded from `sliced-<job_id>`.
SliceApiResponse parseSlicedArtifactZip(
  List<int> zipBytes, {
  required String fallbackFilename,
  required String fallbackMaterial,
  required String fallbackBedType,
  required String fallbackLayerHeight,
}) {
  final archive = ZipDecoder().decodeBytes(zipBytes);
  List<int>? gcode3mfBytes;
  String? foundName;
  Map<String, dynamic> meta = {};

  for (final entry in archive) {
    if (!entry.isFile) continue;
    final base = p.basename(entry.name);
    if (base == 'metadata.json') {
      final raw = entry.content;
      if (raw is List<int>) {
        try {
          final decoded = jsonDecode(utf8.decode(raw));
          if (decoded is Map<String, dynamic>) meta = decoded;
        } catch (_) {}
      }
    } else if (base.toLowerCase().endsWith('.gcode.3mf')) {
      final raw = entry.content;
      if (raw is List<int> && raw.isNotEmpty) {
        gcode3mfBytes = raw;
        foundName = base;
      }
    }
  }

  if (gcode3mfBytes == null) {
    throw const FormatException(
      'GitHub Actions artifact did not contain a .gcode.3mf file',
    );
  }

  return SliceApiResponse(
    bytes: gcode3mfBytes,
    filename: (meta['filename'] as String?) ?? foundName ?? fallbackFilename,
    printTimeSeconds: (meta['print_time_seconds'] as num?)?.toInt(),
    filamentGrams: (meta['filament_grams'] as num?)?.toDouble(),
    material: (meta['material'] as String?) ?? fallbackMaterial,
    bedType: (meta['bed_type'] as String?) ?? fallbackBedType,
    layerHeight: (meta['layer_height'] as String?) ?? fallbackLayerHeight,
  );
}

class GithubSlicerService {
  static const Duration _httpTimeout = Duration(seconds: 60);
  static const Duration _pollInterval = Duration(seconds: 5);
  static const Duration _maxWait = Duration(minutes: 10);

  Map<String, String> _headers(String token, {String? accept}) => {
        'Authorization': 'Bearer ${token.trim()}',
        'Accept': accept ?? 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  /// Verifies the GitHub token can access the repo and locate `slice.yml`.
  Future<String> checkAccess({
    required String repo,
    required String token,
  }) async {
    final cleanedRepo = repo.trim();
    if (cleanedRepo.isEmpty || !cleanedRepo.contains('/')) {
      throw const FormatException('Enter repo as owner/name');
    }
    if (token.trim().isEmpty) {
      throw const FormatException('Enter a GitHub token with repo & actions permissions');
    }

    final wfUri = Uri.parse(
      'https://api.github.com/repos/$cleanedRepo/actions/workflows/$sliceWorkflowFile',
    );
    final res = await http
        .get(wfUri, headers: _headers(token))
        .timeout(_httpTimeout);
    if (res.statusCode != 200) {
      throw HttpException(
        'GitHub workflow check failed (HTTP ${res.statusCode}): ${res.body}',
      );
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final name = (data['name'] as String?) ?? sliceWorkflowFile;
    final state = (data['state'] as String?) ?? 'unknown';
    return 'OK · $name ($state) on $cleanedRepo';
  }

  Future<Map<String, dynamic>> _ensureInboxRelease(
    String repo,
    String token,
  ) async {
    final byTagUri = Uri.parse(
      'https://api.github.com/repos/$repo/releases/tags/$slicerInboxTag',
    );
    final existing = await http
        .get(byTagUri, headers: _headers(token))
        .timeout(_httpTimeout);
    if (existing.statusCode == 200) {
      return jsonDecode(existing.body) as Map<String, dynamic>;
    }
    if (existing.statusCode != 404) {
      throw HttpException(
        'Failed to access slicer-inbox release (HTTP ${existing.statusCode}): ${existing.body}',
      );
    }

    final createUri = Uri.parse('https://api.github.com/repos/$repo/releases');
    final created = await http
        .post(
          createUri,
          headers: {
            ..._headers(token),
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'tag_name': slicerInboxTag,
            'name': 'Slicer Upload Inbox',
            'body': 'Temporary holding release used by X1C Mobile Print to send models to GitHub Actions for slicing. Assets are deleted automatically after download.',
            'prerelease': true,
            'draft': false,
          }),
        )
        .timeout(_httpTimeout);
    if (created.statusCode != 201) {
      throw HttpException(
        'Failed to create slicer-inbox release (HTTP ${created.statusCode}): ${created.body}',
      );
    }
    return jsonDecode(created.body) as Map<String, dynamic>;
  }

  Future<int> _uploadAsset({
    required String uploadUrlTemplate,
    required String token,
    required String assetName,
    required List<int> fileBytes,
  }) async {
    final baseUploadUrl = uploadUrlTemplate.split('{').first;
    final uri = Uri.parse(baseUploadUrl).replace(
      queryParameters: {'name': assetName},
    );
    final res = await http
        .post(
          uri,
          headers: {
            ..._headers(token),
            'Content-Type': 'application/octet-stream',
          },
          body: fileBytes,
        )
        .timeout(const Duration(minutes: 3));
    if (res.statusCode != 201) {
      throw HttpException(
        'Model upload failed (HTTP ${res.statusCode}): ${res.body}',
      );
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['id'] as num).toInt();
  }

  Future<void> _dispatchWorkflow({
    required String repo,
    required String token,
    required String ref,
    required Map<String, String> inputs,
  }) async {
    final uri = Uri.parse(
      'https://api.github.com/repos/$repo/actions/workflows/$sliceWorkflowFile/dispatches',
    );
    final res = await http
        .post(
          uri,
          headers: {
            ..._headers(token),
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'ref': ref,
            'inputs': inputs,
          }),
        )
        .timeout(_httpTimeout);
    if (res.statusCode != 204) {
      throw HttpException(
        'Workflow dispatch failed (HTTP ${res.statusCode}): ${res.body}',
      );
    }
  }

  Future<Map<String, dynamic>?> _findRunByJobId({
    required String repo,
    required String token,
    required String jobId,
  }) async {
    final uri = Uri.parse(
      'https://api.github.com/repos/$repo/actions/workflows/$sliceWorkflowFile/runs?event=workflow_dispatch&per_page=15',
    );
    final res = await http
        .get(uri, headers: _headers(token))
        .timeout(_httpTimeout);
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final runs = (body['workflow_runs'] as List<dynamic>?) ?? const [];
    for (final run in runs) {
      if (run is Map<String, dynamic>) {
        final title = (run['display_title'] as String?) ?? '';
        if (title.contains(jobId)) return run;
      }
    }
    return null;
  }

  Future<List<int>> _downloadArtifactZip({
    required String repo,
    required String token,
    required int runId,
    required String artifactName,
  }) async {
    final listUri = Uri.parse(
      'https://api.github.com/repos/$repo/actions/runs/$runId/artifacts',
    );
    final listRes = await http
        .get(listUri, headers: _headers(token))
        .timeout(_httpTimeout);
    if (listRes.statusCode != 200) {
      throw HttpException(
        'Failed to list run artifacts (HTTP ${listRes.statusCode})',
      );
    }
    final data = jsonDecode(listRes.body) as Map<String, dynamic>;
    final artifacts = (data['artifacts'] as List<dynamic>?) ?? const [];
    String? downloadUrl;
    for (final art in artifacts) {
      if (art is Map<String, dynamic> && art['name'] == artifactName) {
        downloadUrl = art['archive_download_url'] as String?;
        break;
      }
    }
    if (downloadUrl == null) {
      throw StateError('Artifact "$artifactName" not found on run #$runId');
    }

    final zipRes = await http
        .get(Uri.parse(downloadUrl), headers: _headers(token))
        .timeout(const Duration(minutes: 3));
    if (zipRes.statusCode != 200) {
      throw HttpException(
        'Artifact download failed (HTTP ${zipRes.statusCode})',
      );
    }
    return zipRes.bodyBytes;
  }

  Future<SliceApiResponse> sliceFile({
    required String repo,
    required String token,
    required File modelFile,
    required String material,
    required String layerHeight,
    required int infillPercent,
    required String supports,
    String bedType = defaultBedType,
    bool autoOrient = false,
    String ref = 'main',
    void Function(String message)? onStatus,
  }) async {
    final cleanedRepo = repo.trim();
    final cleanedToken = token.trim();
    if (cleanedRepo.isEmpty || cleanedToken.isEmpty) {
      throw const FormatException(
        'Set your GitHub repo and token in Settings first.',
      );
    }

    final originalName = p.basename(modelFile.path);
    final safeName = originalName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final jobId = DateTime.now().millisecondsSinceEpoch.toString();

    onStatus?.call('Uploading $originalName to GitHub inbox…');
    final release = await _ensureInboxRelease(cleanedRepo, cleanedToken);
    final uploadUrl = release['upload_url'] as String;
    final bytes = await modelFile.readAsBytes();
    final assetId = await _uploadAsset(
      uploadUrlTemplate: uploadUrl,
      token: cleanedToken,
      assetName: '${jobId}_$safeName',
      fileBytes: bytes,
    );

    onStatus?.call('Starting OrcaSlicer workflow on GitHub…');
    await _dispatchWorkflow(
      repo: cleanedRepo,
      token: cleanedToken,
      ref: ref,
      inputs: {
        'job_id': jobId,
        'asset_id': assetId.toString(),
        'filename': safeName,
        'material': material,
        'layer_height': layerHeight,
        'infill_percent': infillPercent.toString(),
        'supports': supports,
        'bed_type': bedType,
        'auto_orient': autoOrient.toString(),
      },
    );

    final deadline = DateTime.now().add(_maxWait);
    int? runId;
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(_pollInterval);
      final run = await _findRunByJobId(
        repo: cleanedRepo,
        token: cleanedToken,
        jobId: jobId,
      );
      if (run == null) {
        onStatus?.call('Waiting for GitHub runner to start…');
        continue;
      }

      runId = (run['id'] as num).toInt();
      final status = (run['status'] as String?) ?? 'queued';
      final conclusion = run['conclusion'] as String?;

      if (status != 'completed') {
        final label = status == 'in_progress'
            ? 'Slicing on GitHub (run #$runId)…'
            : 'Queued on GitHub (run #$runId)…';
        onStatus?.call(label);
        continue;
      }

      if (conclusion != 'success') {
        final htmlUrl = (run['html_url'] as String?) ?? '';
        throw StateError(
          'GitHub slice failed ($conclusion). See run #$runId $htmlUrl',
        );
      }

      onStatus?.call('Downloading sliced .gcode.3mf…');
      final zipBytes = await _downloadArtifactZip(
        repo: cleanedRepo,
        token: cleanedToken,
        runId: runId,
        artifactName: 'sliced-$jobId',
      );
      final stem = p.basenameWithoutExtension(safeName);
      return parseSlicedArtifactZip(
        zipBytes,
        fallbackFilename: '$stem.gcode.3mf',
        fallbackMaterial: material,
        fallbackBedType: bedType,
        fallbackLayerHeight: layerHeight,
      );
    }

    throw TimeoutException(
      'Timed out waiting for GitHub slice workflow${runId != null ? " (run #$runId)" : ""}.',
    );
  }
}
