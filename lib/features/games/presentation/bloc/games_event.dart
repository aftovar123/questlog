sealed class GamesEvent {
  const GamesEvent();
}

/// Anything that starts a fresh query (page 1). Both kinds share one
/// handler, so a newer query always cancels an older one no matter which
/// of the two started it.
sealed class GamesQueryEvent extends GamesEvent {
  const GamesQueryEvent({this.search, this.genre});
  final String? search;
  final String? genre;
}

/// Search right away: first load, pressing enter, a genre chip, retry.
final class GamesRequested extends GamesQueryEvent {
  const GamesRequested({super.search, super.genre});
}

/// The search box changed. Waits for a pause in typing before searching.
final class GamesSearchChanged extends GamesQueryEvent {
  const GamesSearchChanged(String search, {super.genre}) : super(search: search);
}

/// The user scrolled near the end of the list.
final class GamesNextPageRequested extends GamesEvent {
  const GamesNextPageRequested();
}
