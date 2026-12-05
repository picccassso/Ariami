enum RepeatMode {
  none,
  all,
  one;

  RepeatMode get next => switch (this) {
        RepeatMode.none => RepeatMode.all,
        RepeatMode.all => RepeatMode.one,
        RepeatMode.one => RepeatMode.none,
      };

  RepeatMode get forNewSongSelection =>
      this == RepeatMode.one ? RepeatMode.all : this;

  bool get allowsBoundaryRestart => this != RepeatMode.none;

  String get displayName => switch (this) {
        RepeatMode.none => 'Off',
        RepeatMode.all => 'All',
        RepeatMode.one => 'One',
      };

  String toStorageString() => name;

  static RepeatMode fromStorageString(String? value) => switch (value) {
        'all' => RepeatMode.all,
        'one' => RepeatMode.one,
        _ => RepeatMode.none,
      };
}
