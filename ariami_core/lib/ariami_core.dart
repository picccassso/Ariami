/// Ariami Core Library - Platform-agnostic services and models for Ariami
library;

export 'app_version.dart';
export 'utils/atomic_file_write.dart';
export 'utils/encoding_utils.dart';
export 'utils/play_next_position.dart';
export 'utils/process_runner.dart';

export 'models/album.dart';
export 'models/api_models.dart';
export 'models/artist_image_info.dart';
export 'models/artwork_batch_codec.dart';
export 'models/artwork_size.dart';
export 'models/auth_models.dart';
export 'models/connect_models.dart';
export 'models/file_change.dart';
export 'models/folder_playlist.dart';
export 'models/host_controls.dart';
export 'models/library_structure.dart';
export 'models/listening_stats_models.dart';
export 'models/wrapped_models.dart';
export 'models/hidden_item.dart';
export 'models/image_limits.dart';
export 'models/lyrics_models.dart';
export 'models/pinned_item.dart';
export 'models/quality_preset.dart';
export 'models/server_origin.dart';
export 'models/song_metadata.dart';
export 'models/sync_models.dart';
export 'models/user_activity_row.dart';
export 'models/websocket_models.dart';

export 'services/library/album_builder.dart';
export 'services/library/album_identity.dart';
export 'services/library/change_processor.dart';
export 'services/library/library_playlist_builder.dart';
export 'services/library/duplicate_detector.dart';
export 'services/library/file_scanner.dart';
export 'services/library/folder_watcher.dart';
export 'services/library/library_manager.dart';
export 'services/library/library_scanner_isolate.dart';
export 'services/library/lyrics_extractor.dart';
export 'services/library/metadata_cache.dart';
export 'services/library/metadata_extractor.dart';

export 'services/reset/reset_service.dart';

export 'services/setup/music_folder_path_helper.dart';

export 'services/discovery/discovery_browser.dart';
export 'services/discovery/discovery_protocol.dart';
export 'services/discovery/discovery_responder.dart';
export 'services/discovery/dns_wire.dart';

export 'services/server/connection_manager.dart';
export 'services/server/http_server.dart';
export 'services/server/network_endpoint_monitor.dart';
export 'services/server/server_port_policy.dart';
export 'services/server/stream_tracker.dart';
export 'services/server/streaming_service.dart';
export 'services/server/web_player_assets_resolver.dart';
export 'services/connect/connect_hub.dart';
export 'services/connect/connect_client.dart';
export 'services/connect/remote_playback.dart';

export 'services/transcoding/transcode_slots_policy.dart';
export 'services/transcoding/transcoding_service.dart';

export 'services/artwork/artwork_service.dart';

export 'services/stats/listening_event_outbox.dart';
export 'services/stats/listening_event_tracker.dart';
export 'services/stats/listening_stats_store.dart';
export 'services/stats/listening_stats_syncer.dart';
export 'services/stats/period_stats_overlay.dart';
export 'services/stats/song_rollup_merger.dart';
export 'services/stats/stats_local_day.dart';
export 'services/stats/stats_range.dart';
export 'services/stats/wrapped/genre_taxonomy.dart';
export 'services/stats/wrapped/wrapped_calculator.dart';
export 'services/recommendations/lastfm_recommendation_client.dart';
export 'services/recommendations/music_recommendation_models.dart';
export 'services/recommendations/music_recommendation_seeds.dart';
export 'services/recommendations/music_recommendation_service.dart';
export 'services/recommendations/musicbrainz_identity_client.dart';
export 'services/recommendations/music_discovery_api_key_config.dart';
export 'services/recommendations/music_discovery_api_key_sync.dart';
export 'services/recommendations/household_music_discovery_store.dart';
export 'services/stats/spotify_import/spotify_import_models.dart';
export 'services/stats/spotify_import/library_track_matcher.dart';
export 'services/stats/spotify_import/spotify_history_parser.dart';
export 'services/stats/spotify_import/spotify_event_builder.dart';
export 'services/stats/spotify_import/spotify_importer.dart';
export 'services/hidden/hidden_item_store.dart';
export 'services/curation/user_library_curation_store.dart';
export 'models/library_curation.dart';
export 'models/library_curation_picker.dart';
export 'services/pins/pinned_item_store.dart';
export 'services/artists/artist_image_store.dart';
export 'services/license/license_file_store.dart';
export 'services/license/license_key_activator.dart';
export 'services/update/server_update_checker.dart';

export 'services/auth/auth_service.dart';
export 'services/auth/session_store.dart';
export 'services/auth/user_store.dart';
