library;

import 'package:ariami_core/utils/encoding_utils.dart';
import 'package:ariami_core/utils/format.dart';
import 'quality_settings.dart';

enum DownloadStatus {
  pending,
  downloading,
  paused,
  completed,
  failed,
  cancelled,
}

class DownloadTask {
  final String id;
  final String songId;
  String? serverId;
  final String title;
  final String artist;
  final String? genre;
  final String? albumId;
  final String? albumName;
  final String? albumArtist;
  final String albumArt;
  final String downloadUrl;
  final StreamingQuality downloadQuality;
  final bool downloadOriginal;
  String downloadFileExtension;
  String? userId;
  final int duration;
  final int? trackNumber;

  DownloadStatus status;
  double progress;
  int bytesDownloaded;
  int totalBytes;
  String? errorMessage;
  int retryCount;
  String? nativeBackend;
  String? nativeTaskId;
  String? downloadEtag;

  static const int maxRetries = 3;

  DownloadTask({
    required this.id,
    required this.songId,
    this.serverId,
    this.userId,
    required this.title,
    required this.artist,
    this.genre,
    this.albumId,
    this.albumName,
    this.albumArtist,
    required this.albumArt,
    required this.downloadUrl,
    this.downloadQuality = StreamingQuality.high,
    this.downloadOriginal = false,
    String? downloadFileExtension,
    this.duration = 0,
    this.trackNumber,
    this.status = DownloadStatus.pending,
    this.progress = 0.0,
    this.bytesDownloaded = 0,
    required this.totalBytes,
    this.errorMessage,
    this.retryCount = 0,
    this.nativeBackend,
    this.nativeTaskId,
    this.downloadEtag,
  }) : downloadFileExtension =
            downloadFileExtension ?? _inferFileExtension(downloadUrl);

  Map<String, dynamic> toJson() => {
        'id': id,
        'songId': songId,
        'serverId': serverId,
        'userId': userId,
        'title': title,
        'artist': artist,
        'genre': genre,
        'albumId': albumId,
        'albumName': albumName,
        'albumArtist': albumArtist,
        'albumArt': albumArt,
        'downloadUrl': downloadUrl,
        'downloadQuality': downloadQuality.name,
        'downloadOriginal': downloadOriginal,
        'downloadFileExtension': downloadFileExtension,
        'duration': duration,
        'trackNumber': trackNumber,
        'status': status.toString(),
        'progress': progress,
        'bytesDownloaded': bytesDownloaded,
        'totalBytes': totalBytes,
        'errorMessage': errorMessage,
        'retryCount': retryCount,
        'nativeBackend': nativeBackend,
        'nativeTaskId': nativeTaskId,
        'downloadEtag': downloadEtag,
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final downloadUrl = json['downloadUrl'] as String? ?? '';
    final qualityString = json['downloadQuality'] as String?;
    final quality = qualityString != null
        ? StreamingQuality.fromString(qualityString)
        : StreamingQuality.fromString(
            Uri.tryParse(downloadUrl)?.queryParameters['quality'],
          );

    return DownloadTask(
      id: json['id'] as String,
      songId: json['songId'] as String,
      serverId: json['serverId'] as String?,
      userId: json['userId'] as String?,
      title: EncodingUtils.fixEncoding(json['title'] as String) ??
          json['title'] as String,
      artist: EncodingUtils.fixEncoding(json['artist'] as String) ??
          json['artist'] as String,
      genre: EncodingUtils.fixEncoding(json['genre'] as String?),
      albumId: json['albumId'] as String?,
      albumName: EncodingUtils.fixEncoding(json['albumName'] as String?),
      albumArtist: EncodingUtils.fixEncoding(json['albumArtist'] as String?),
      albumArt: json['albumArt'] as String,
      downloadUrl: downloadUrl,
      downloadQuality: quality,
      downloadOriginal: json['downloadOriginal'] as bool? ?? false,
      downloadFileExtension: json['downloadFileExtension'] as String?,
      duration: json['duration'] as int? ?? 0,
      trackNumber: json['trackNumber'] as int?,
      status: DownloadStatus.values.firstWhere(
        (s) => s.toString() == json['status'],
        orElse: () => DownloadStatus.pending,
      ),
      progress: (json['progress'] as num).toDouble(),
      bytesDownloaded: json['bytesDownloaded'] as int,
      totalBytes: json['totalBytes'] as int,
      errorMessage: json['errorMessage'] as String?,
      retryCount: json['retryCount'] as int? ?? 0,
      nativeBackend: json['nativeBackend'] as String?,
      nativeTaskId: json['nativeTaskId'] as String?,
      downloadEtag: json['downloadEtag'] as String?,
    );
  }

  static String _inferFileExtension(String url) {
    final format = Uri.tryParse(url)?.queryParameters['format'];
    return (format == 'opus' || format == 'm4a' || format == 'aac')
        ? format!
        : 'mp3';
  }

  bool canRetry() => retryCount < maxRetries && status == DownloadStatus.failed;

  int getPercentage() => (progress * 100).toInt();

  String getFormattedBytes() => formatBytes(bytesDownloaded);

  String getFormattedTotalBytes() => formatBytes(
        status == DownloadStatus.completed ? bytesDownloaded : totalBytes,
      );
}
