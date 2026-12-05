import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../services/api/connection_service.dart';
import '../../services/search_service.dart';
import '../../utils/artwork_url.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/cached_artwork.dart';

class SongSelectionScreen extends StatefulWidget {
  const SongSelectionScreen({super.key});

  @override
  State<SongSelectionScreen> createState() => _SongSelectionScreenState();
}

class _SongSelectionScreenState extends State<SongSelectionScreen> {
  final _connectionService = ConnectionService();
  final _searchService = SearchService();
  final _searchController = TextEditingController();

  List<SongModel> _allSongs = [];
  List<AlbumModel> _allAlbums = [];
  List<SongModel> _filteredSongs = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadLibrary();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadLibrary() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final library = await _connectionService.libraryReadFacade.getLibraryBundle();
      if (!mounted) return;
      setState(() {
        _allSongs = List<SongModel>.from(library.songs);
        _allAlbums = library.albums;
        _filteredSongs = _allSongs;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load library: $e';
      });
    }
  }

  void _onSearchChanged() {
    final query = _searchController.text;
    setState(() {
      _filteredSongs = query.isEmpty
          ? _allSongs
          : _searchService.search(query, _allSongs, _allAlbums).songs;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Song'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search songs...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: _searchController.clear,
                      )
                    : null,
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                  borderSide: BorderSide.none,
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
      ),
      body: ContentWidthLimiter(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _loadLibrary, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_filteredSongs.isEmpty) return const Center(child: Text('No songs found'));

    return ListView.builder(
      itemCount: _filteredSongs.length,
      itemBuilder: (context, index) {
        final song = _filteredSongs[index];
        final artwork = resolveSongArtwork(songId: song.id, albumId: song.albumId);
        return ListTile(
          leading: CachedArtwork(
            albumId: artwork.cacheId,
            artworkUrl: artwork.url,
            width: 48,
            height: 48,
            borderRadius: BorderRadius.circular(4),
            fallbackIcon: Icons.music_note,
            fallbackIconSize: 24,
            sizeHint: ArtworkSizeHint.thumbnail,
          ),
          title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.pop(context, song),
        );
      },
    );
  }
}
