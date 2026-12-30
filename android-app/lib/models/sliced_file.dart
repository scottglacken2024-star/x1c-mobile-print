class SlicedFile {
  final String id;
  final String filename;
  final String localPath;
  final String material;
  final String bedType;
  final String layerHeight;
  final int infillPercent;
  final String supports;
  final int? printTimeSeconds;
  final double? filamentGrams;
  final String? thumbnailPath;
  final DateTime createdAt;

  const SlicedFile({
    required this.id,
    required this.filename,
    required this.localPath,
    required this.material,
    required this.bedType,
    required this.layerHeight,
    required this.infillPercent,
    required this.supports,
    required this.printTimeSeconds,
    required this.filamentGrams,
    required this.thumbnailPath,
    required this.createdAt,
  });

  String get formattedDuration {
    final secs = printTimeSeconds;
    if (secs == null || secs <= 0) return '—';
    final hours = secs ~/ 3600;
    final minutes = (secs % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${minutes}m';
  }

  String get formattedWeight {
    final grams = filamentGrams;
    if (grams == null || grams <= 0) return '—';
    return '${grams.toStringAsFixed(1)} g';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'filename': filename,
        'localPath': localPath,
        'material': material,
        'bedType': bedType,
        'layerHeight': layerHeight,
        'infillPercent': infillPercent,
        'supports': supports,
        'printTimeSeconds': printTimeSeconds,
        'filamentGrams': filamentGrams,
        'thumbnailPath': thumbnailPath,
        'createdAt': createdAt.toIso8601String(),
      };

  factory SlicedFile.fromJson(Map<String, dynamic> json) => SlicedFile(
        id: json['id'] as String,
        filename: json['filename'] as String,
        localPath: json['localPath'] as String,
        material: (json['material'] as String?) ?? 'PLA',
        bedType: (json['bedType'] as String?) ?? 'engineering_plate',
        layerHeight: (json['layerHeight'] as String?) ?? '0.20',
        infillPercent: (json['infillPercent'] as num?)?.toInt() ?? 15,
        supports: (json['supports'] as String?) ?? 'none',
        printTimeSeconds: (json['printTimeSeconds'] as num?)?.toInt(),
        filamentGrams: (json['filamentGrams'] as num?)?.toDouble(),
        thumbnailPath: json['thumbnailPath'] as String?,
        createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}
