import 'package:flutter/foundation.dart';

import '../../../models/download_task.dart';
import '../../../models/quality_settings.dart';

enum BulkDownloadKind { songs, albums, playlists }

typedef CountPair = ({int downloaded, int total});
typedef CacheStats = ({double sizeMB, int songCount, int limitMB});
typedef CompletedAlbumGroup = ({String? albumId, List<DownloadTask> songs});
typedef AlbumProgressSnapshot = ({int bytesDone, int bytesTotal});
typedef LibraryDownloadCounts = ({
  CountPair songs,
  CountPair albums,
  CountPair playlists,
  bool isLoading,
});

const emptyAlbumProgress = (bytesDone: 0, bytesTotal: 0);
const emptyLibraryCounts = (
  songs: (downloaded: 0, total: 0),
  albums: (downloaded: 0, total: 0),
  playlists: (downloaded: 0, total: 0),
  isLoading: true,
);

extension AlbumProgressSnapshotX on AlbumProgressSnapshot {
  double get progress => bytesTotal > 0 ? bytesDone / bytesTotal : 0.0;
  int get percentage => (progress * 100).clamp(0, 100).toInt();
}

@immutable
class OverallProgressSummary {
  const OverallProgressSummary({
    this.totalSongs = 0,
    this.completedSongs = 0,
    this.inProgressSongs = 0,
    this.bytesDone = 0,
    this.bytesTotal = 0,
    this.isPaused = false,
  });

  static const empty = OverallProgressSummary();

  final int totalSongs;
  final int completedSongs;
  final int inProgressSongs;
  final int bytesDone;
  final int bytesTotal;
  final bool isPaused;

  bool get hasActivity => inProgressSongs > 0;
  double get progress => totalSongs > 0 ? completedSongs / totalSongs : 0.0;
  int get percentage => (progress * 100).clamp(0, 100).toInt();
}

@immutable
class AlbumGroup {
  const AlbumGroup({
    required this.albumId,
    required this.albumName,
    required this.albumArtist,
    required this.albumArt,
    required this.songs,
    required this.orderHint,
  });

  static const singlesKey = '__singles__';

  final String? albumId;
  final String albumName;
  final String albumArtist;
  final String albumArt;
  final List<DownloadTask> songs;
  final int orderHint;

  String get key => albumId ?? singlesKey;
  int get totalCount => songs.length;

  int countStatus(DownloadStatus status) =>
      songs.where((s) => s.status == status).length;

  int get downloadingCount => countStatus(DownloadStatus.downloading);
  int get pausedCount => countStatus(DownloadStatus.paused);
  int get queuedCount => countStatus(DownloadStatus.pending);
  int get failedCount => countStatus(DownloadStatus.failed);
  bool get hasRunningOrQueued => songs.any(
        (s) =>
            s.status == DownloadStatus.downloading ||
            s.status == DownloadStatus.pending,
      );
}

@immutable
class DownloadsState {
  const DownloadsState({
    this.cache = (sizeMB: 0, songCount: 0, limitMB: 500),
    this.counts = emptyLibraryCounts,
    this.activeBulkDownloads = const {},
    this.effectiveDownloadQuality = DownloadQuality.high,
    this.autoResumeInterruptedOnLaunch = false,
    this.coolerDownloads = false,
    this.interruptedDownloadCount = 0,
    this.inProgressAlbums = const [],
    this.failedAlbums = const [],
    this.completedGroups = const [],
    this.expandedAlbums = const {},
  });

  final CacheStats cache;
  final LibraryDownloadCounts counts;
  final Set<BulkDownloadKind> activeBulkDownloads;
  final DownloadQuality effectiveDownloadQuality;
  final bool autoResumeInterruptedOnLaunch;
  final bool coolerDownloads;
  final int interruptedDownloadCount;
  final List<AlbumGroup> inProgressAlbums;
  final List<AlbumGroup> failedAlbums;
  final List<CompletedAlbumGroup> completedGroups;
  final Set<String> expandedAlbums;

  StreamingQuality get downloadQuality =>
      effectiveDownloadQuality.streamingQuality;
  bool get downloadOriginal => effectiveDownloadQuality.isOriginal;
  bool get hasAnyInProgress => inProgressAlbums.isNotEmpty;
  bool get hasAnyFailed => failedAlbums.isNotEmpty;
  bool get hasCompleted => completedGroups.isNotEmpty;

  DownloadsState copyWith({
    CacheStats? cache,
    LibraryDownloadCounts? counts,
    Set<BulkDownloadKind>? activeBulkDownloads,
    DownloadQuality? effectiveDownloadQuality,
    bool? autoResumeInterruptedOnLaunch,
    bool? coolerDownloads,
    int? interruptedDownloadCount,
    List<AlbumGroup>? inProgressAlbums,
    List<AlbumGroup>? failedAlbums,
    List<CompletedAlbumGroup>? completedGroups,
    Set<String>? expandedAlbums,
  }) =>
      DownloadsState(
        cache: cache ?? this.cache,
        counts: counts ?? this.counts,
        activeBulkDownloads: activeBulkDownloads ?? this.activeBulkDownloads,
        effectiveDownloadQuality:
            effectiveDownloadQuality ?? this.effectiveDownloadQuality,
        autoResumeInterruptedOnLaunch:
            autoResumeInterruptedOnLaunch ?? this.autoResumeInterruptedOnLaunch,
        coolerDownloads: coolerDownloads ?? this.coolerDownloads,
        interruptedDownloadCount:
            interruptedDownloadCount ?? this.interruptedDownloadCount,
        inProgressAlbums: inProgressAlbums ?? this.inProgressAlbums,
        failedAlbums: failedAlbums ?? this.failedAlbums,
        completedGroups: completedGroups ?? this.completedGroups,
        expandedAlbums: expandedAlbums ?? this.expandedAlbums,
      );
}
