import '../models/api_models.dart';
import '../models/song.dart';

Song songFromModel(
  SongModel model, {
  String? album,
  String? albumId,
  String? albumArtist,
}) =>
    Song(
      id: model.id,
      title: model.title,
      artist: model.artist,
      genre: model.genre,
      album: album,
      albumId: albumId ?? model.albumId,
      albumArtist: albumArtist,
      duration: Duration(seconds: model.duration),
      trackNumber: model.trackNumber,
      filePath: model.id,
      fileSize: 0,
      modifiedTime: DateTime.now(),
      hasLyrics: model.hasLyrics,
      isInstrumental: model.isInstrumental,
    );
