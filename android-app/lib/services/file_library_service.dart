import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/printer_config.dart';
import '../models/sliced_file.dart';

class FileLibraryService {
  static const String _filesPrefsKey = 'sliced_files_v1';
  static const String _configPrefsKey = 'printer_config_v1';

  Future<PrinterConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_configPrefsKey);
    if (raw == null || raw.isEmpty) return const PrinterConfig();
    try {
      return PrinterConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const PrinterConfig();
    }
  }

  Future<void> saveConfig(PrinterConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_configPrefsKey, jsonEncode(config.toJson()));
  }

  Future<Directory> _storageDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'sliced_files'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<List<SlicedFile>> loadFiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_filesPrefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final files = list
          .whereType<Map<String, dynamic>>()
          .map(SlicedFile.fromJson)
          .toList();
      files.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return files;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveFiles(List<SlicedFile> files) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _filesPrefsKey,
      jsonEncode(files.map((f) => f.toJson()).toList()),
    );
  }

  Future<SlicedFile> saveSlicedFile({
    required List<int> bytes,
    required String filename,
    required String material,
    required String bedType,
    required String layerHeight,
    required int infillPercent,
    required String supports,
    int? printTimeSeconds,
    double? filamentGrams,
  }) async {
    final dir = await _storageDir();
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final safeName = filename.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final filePath = p.join(dir.path, '${id}_$safeName');
    await File(filePath).writeAsBytes(bytes, flush: true);

    String? thumbPath;
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final entry in archive) {
        if (entry.isFile && entry.name == 'Metadata/plate_1.png') {
          final content = entry.content;
          if (content is List<int> && content.isNotEmpty) {
            final target = p.join(dir.path, '${id}_thumb.png');
            await File(target).writeAsBytes(content, flush: true);
            thumbPath = target;
          }
          break;
        }
      }
    } catch (_) {
      // Thumbnail extraction is optional.
    }

    final item = SlicedFile(
      id: id,
      filename: safeName,
      localPath: filePath,
      material: material,
      bedType: bedType,
      layerHeight: layerHeight,
      infillPercent: infillPercent,
      supports: supports,
      printTimeSeconds: printTimeSeconds,
      filamentGrams: filamentGrams,
      thumbnailPath: thumbPath,
      createdAt: DateTime.now(),
    );

    final existing = await loadFiles();
    existing.insert(0, item);
    await _saveFiles(existing);
    return item;
  }

  Future<void> deleteFile(SlicedFile file) async {
    final existing = await loadFiles();
    existing.removeWhere((item) => item.id == file.id);
    await _saveFiles(existing);

    try {
      final f = File(file.localPath);
      if (await f.exists()) await f.delete();
      if (file.thumbnailPath != null) {
        final t = File(file.thumbnailPath!);
        if (await t.exists()) await t.delete();
      }
    } catch (_) {}
  }
}
