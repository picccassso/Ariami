enum StreamingQuality {
  high,
  medium,
  low;

  String toApiParam() => name;

  static StreamingQuality fromString(String? value) =>
      switch (value?.toLowerCase()) {
        'low' => StreamingQuality.low,
        'medium' => StreamingQuality.medium,
        _ => StreamingQuality.high,
      };

  String get displayName => switch (this) {
        StreamingQuality.high => 'High (Original)',
        StreamingQuality.medium => 'Medium (128 kbps)',
        StreamingQuality.low => 'Low (64 kbps)',
      };

  String get description => switch (this) {
        StreamingQuality.high => 'Best quality, uses more data',
        StreamingQuality.medium => 'Balanced quality and data usage',
        StreamingQuality.low => 'Saves data, lower quality',
      };
}

enum DownloadQuality {
  original,
  high,
  medium,
  low;

  String get displayName => switch (this) {
        DownloadQuality.original => 'Original',
        DownloadQuality.high => 'High (192 kbps)',
        DownloadQuality.medium => 'Medium (128 kbps)',
        DownloadQuality.low => 'Low (64 kbps)',
      };

  String get description => switch (this) {
        DownloadQuality.original => 'Original source file',
        DownloadQuality.high => 'Best compressed quality',
        DownloadQuality.medium => 'Balanced quality and storage',
        DownloadQuality.low => 'Smallest downloads',
      };

  StreamingQuality get streamingQuality => switch (this) {
        DownloadQuality.original || DownloadQuality.high => StreamingQuality.high,
        DownloadQuality.medium => StreamingQuality.medium,
        DownloadQuality.low => StreamingQuality.low,
      };

  bool get isOriginal => this == DownloadQuality.original;

  static DownloadQuality fromSettings({
    required StreamingQuality quality,
    required bool isOriginal,
  }) =>
      isOriginal
          ? DownloadQuality.original
          : switch (quality) {
              StreamingQuality.high => DownloadQuality.high,
              StreamingQuality.medium => DownloadQuality.medium,
              StreamingQuality.low => DownloadQuality.low,
            };

  static DownloadQuality fromString(String? value) =>
      switch (value?.toLowerCase()) {
        'original' => DownloadQuality.original,
        'high' => DownloadQuality.high,
        'medium' => DownloadQuality.medium,
        'low' => DownloadQuality.low,
        _ => DownloadQuality.original,
      };
}

class QualitySettings {
  final StreamingQuality wifiQuality;
  final StreamingQuality mobileDataQuality;
  final StreamingQuality downloadQuality;
  final bool preferLocalWhenOnline;
  final bool downloadOriginal;

  DownloadQuality get effectiveDownloadQuality => DownloadQuality.fromSettings(
        quality: downloadQuality,
        isOriginal: downloadOriginal,
      );

  const QualitySettings({
    this.wifiQuality = StreamingQuality.high,
    this.mobileDataQuality = StreamingQuality.medium,
    this.downloadQuality = StreamingQuality.high,
    this.preferLocalWhenOnline = false,
    this.downloadOriginal = false,
  });

  factory QualitySettings.fromJson(Map<String, dynamic> json) {
    final rawDownloadQuality = json['downloadQuality'] as String?;
    final rawEffectiveQuality = json['effectiveDownloadQuality'] as String?;
    final isOriginalQuality = rawDownloadQuality?.toLowerCase() == 'original' ||
        rawEffectiveQuality?.toLowerCase() == 'original';
    return QualitySettings(
      wifiQuality: StreamingQuality.fromString(json['wifiQuality'] as String?),
      mobileDataQuality:
          StreamingQuality.fromString(json['mobileDataQuality'] as String?),
      downloadQuality: isOriginalQuality
          ? StreamingQuality.high
          : (rawEffectiveQuality != null
              ? DownloadQuality.fromString(rawEffectiveQuality).streamingQuality
              : StreamingQuality.fromString(rawDownloadQuality)),
      preferLocalWhenOnline: json['preferLocalWhenOnline'] as bool? ?? false,
      downloadOriginal:
          (json['downloadOriginal'] as bool? ?? false) || isOriginalQuality,
    );
  }

  Map<String, dynamic> toJson() => {
        'wifiQuality': wifiQuality.name,
        'mobileDataQuality': mobileDataQuality.name,
        'downloadQuality': downloadQuality.name,
        'preferLocalWhenOnline': preferLocalWhenOnline,
        'downloadOriginal': downloadOriginal,
        'effectiveDownloadQuality': effectiveDownloadQuality.name,
      };

  QualitySettings copyWith({
    StreamingQuality? wifiQuality,
    StreamingQuality? mobileDataQuality,
    StreamingQuality? downloadQuality,
    bool? preferLocalWhenOnline,
    bool? downloadOriginal,
    DownloadQuality? effectiveDownloadQuality,
  }) =>
      QualitySettings(
        wifiQuality: wifiQuality ?? this.wifiQuality,
        mobileDataQuality: mobileDataQuality ?? this.mobileDataQuality,
        downloadQuality: effectiveDownloadQuality?.streamingQuality ??
            downloadQuality ??
            this.downloadQuality,
        preferLocalWhenOnline:
            preferLocalWhenOnline ?? this.preferLocalWhenOnline,
        downloadOriginal: effectiveDownloadQuality?.isOriginal ??
            downloadOriginal ??
            this.downloadOriginal,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QualitySettings &&
          runtimeType == other.runtimeType &&
          wifiQuality == other.wifiQuality &&
          mobileDataQuality == other.mobileDataQuality &&
          downloadQuality == other.downloadQuality &&
          preferLocalWhenOnline == other.preferLocalWhenOnline &&
          downloadOriginal == other.downloadOriginal;

  @override
  int get hashCode => Object.hash(
        wifiQuality,
        mobileDataQuality,
        downloadQuality,
        preferLocalWhenOnline,
        downloadOriginal,
      );

  @override
  String toString() =>
      'QualitySettings(wifi: $wifiQuality, mobile: $mobileDataQuality, '
      'download: $downloadQuality, preferLocalWhenOnline: $preferLocalWhenOnline, '
      'downloadOriginal: $downloadOriginal)';
}
