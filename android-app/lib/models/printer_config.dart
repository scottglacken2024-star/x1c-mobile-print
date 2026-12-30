class PrinterConfig {
  final String ip;
  final String serial;
  final String accessCode;
  final String slicerUrl;
  final String slicerToken;

  const PrinterConfig({
    this.ip = '',
    this.serial = '',
    this.accessCode = '',
    this.slicerUrl = '',
    this.slicerToken = '',
  });

  bool get isPrinterConfigured =>
      ip.trim().isNotEmpty &&
      serial.trim().isNotEmpty &&
      accessCode.trim().isNotEmpty;

  bool get isSlicerConfigured => slicerUrl.trim().isNotEmpty;

  PrinterConfig copyWith({
    String? ip,
    String? serial,
    String? accessCode,
    String? slicerUrl,
    String? slicerToken,
  }) {
    return PrinterConfig(
      ip: ip ?? this.ip,
      serial: serial ?? this.serial,
      accessCode: accessCode ?? this.accessCode,
      slicerUrl: slicerUrl ?? this.slicerUrl,
      slicerToken: slicerToken ?? this.slicerToken,
    );
  }

  Map<String, dynamic> toJson() => {
        'ip': ip.trim(),
        'serial': serial.trim(),
        'accessCode': accessCode.trim(),
        'slicerUrl': slicerUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        'slicerToken': slicerToken.trim(),
      };

  factory PrinterConfig.fromJson(Map<String, dynamic> json) => PrinterConfig(
        ip: (json['ip'] as String?) ?? '',
        serial: (json['serial'] as String?) ?? '',
        accessCode: (json['accessCode'] as String?) ?? '',
        slicerUrl: (json['slicerUrl'] as String?) ?? '',
        slicerToken: (json['slicerToken'] as String?) ?? '',
      );
}
