class PrinterConfig {
  static const String slicerModeGithub = 'github';
  static const String slicerModeHttp = 'http';
  static const String defaultGithubRepo = 'scottglacken2024-star/x1c-mobile-print';

  final String ip;
  final String serial;
  final String accessCode;
  final String slicerMode; // 'github' (default, free) or 'http'
  final String githubRepo;
  final String githubToken;
  final String slicerUrl;
  final String slicerToken;

  const PrinterConfig({
    this.ip = '',
    this.serial = '',
    this.accessCode = '',
    this.slicerMode = slicerModeGithub,
    this.githubRepo = defaultGithubRepo,
    this.githubToken = '',
    this.slicerUrl = '',
    this.slicerToken = '',
  });

  bool get isPrinterConfigured =>
      ip.trim().isNotEmpty &&
      serial.trim().isNotEmpty &&
      accessCode.trim().isNotEmpty;

  bool get usesGithubSlicer => slicerMode != slicerModeHttp;

  bool get isSlicerConfigured => usesGithubSlicer
      ? githubRepo.trim().isNotEmpty && githubToken.trim().isNotEmpty
      : slicerUrl.trim().isNotEmpty;

  PrinterConfig copyWith({
    String? ip,
    String? serial,
    String? accessCode,
    String? slicerMode,
    String? githubRepo,
    String? githubToken,
    String? slicerUrl,
    String? slicerToken,
  }) {
    return PrinterConfig(
      ip: ip ?? this.ip,
      serial: serial ?? this.serial,
      accessCode: accessCode ?? this.accessCode,
      slicerMode: slicerMode ?? this.slicerMode,
      githubRepo: githubRepo ?? this.githubRepo,
      githubToken: githubToken ?? this.githubToken,
      slicerUrl: slicerUrl ?? this.slicerUrl,
      slicerToken: slicerToken ?? this.slicerToken,
    );
  }

  Map<String, dynamic> toJson() => {
        'ip': ip.trim(),
        'serial': serial.trim(),
        'accessCode': accessCode.trim(),
        'slicerMode': usesGithubSlicer ? slicerModeGithub : slicerModeHttp,
        'githubRepo': githubRepo.trim(),
        'githubToken': githubToken.trim(),
        'slicerUrl': slicerUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        'slicerToken': slicerToken.trim(),
      };

  factory PrinterConfig.fromJson(Map<String, dynamic> json) => PrinterConfig(
        ip: (json['ip'] as String?) ?? '',
        serial: (json['serial'] as String?) ?? '',
        accessCode: (json['accessCode'] as String?) ?? '',
        slicerMode: (json['slicerMode'] as String?) ?? slicerModeGithub,
        githubRepo: (json['githubRepo'] as String?) ?? defaultGithubRepo,
        githubToken: (json['githubToken'] as String?) ?? '',
        slicerUrl: (json['slicerUrl'] as String?) ?? '',
        slicerToken: (json['slicerToken'] as String?) ?? '',
      );
}
