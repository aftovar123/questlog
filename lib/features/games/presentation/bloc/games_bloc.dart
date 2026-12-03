import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questlog/core/bloc/event_transformers.dart';
import 'package:questlog/core/result.dart';
import 'package:questlog/features/games/domain/usecases/get_games.dart';
import 'package:questlog/features/games/presentation/bloc/games_event.dart';
import 'package:questlog/features/games/presentation/bloc/games_state.dart';

/// A Bloc rather than a Cubit because the problem here is how events
/// overlap: keystrokes arrive faster than responses, a newer query must
/// win over an older one, and a scroll can ask for the same page twice.
/// Each of those is one transformer on its event instead of a timer and
/// a request counter kept by hand.
class GamesBloc extends Bloc<GamesEvent, GamesState> {
  GamesBloc(this._getGames) : super(const GamesInitial()) {
    on<GamesQueryEvent>(
      _onQuery,
      transformer: debounceRestartable(
        searchDebounce,
        shouldDebounce: (event) => event is GamesSearchChanged,
      ),
    );
    // droppable() ignores scroll triggers while a page is loading. The
    // isLoadingMore check in _onNextPage would also stop them; this makes
    // the rule visible where the event is registered instead of buried in
    // the handler.
    on<GamesNextPageRequested>(_onNextPage, transformer: droppable());
  }

  static const searchDebounce = Duration(milliseconds: 400);

  final GetGames _getGames;
  ({String? search, String? genre}) _query = (search: null, genre: null);
  int _page = 1;

  Future<void> _onQuery(GamesQueryEvent event, Emitter<GamesState> emit) async {
    _query = (search: event.search, genre: event.genre);
    _page = 1;

    emit(const GamesLoading());
    final result = await _getGames(page: 1, search: _query.search, genre: _query.genre);

    // No request-id check needed: if a newer query arrived meanwhile,
    // restartable() already cancelled this handler and these emits are ignored.
    switch (result) {
      case Ok(:final value):
        emit(
          value.games.isEmpty
              ? const GamesEmpty()
              : GamesLoaded(value.games, hasMore: value.hasMore),
        );
      case Err(:final failure):
        emit(GamesFailed(failure.message));
    }
  }

  Future<void> _onNextPage(GamesNextPageRequested event, Emitter<GamesState> emit) async {
    final current = state;
    if (current is! GamesLoaded || !current.hasMore || current.isLoadingMore) {
      return;
    }

    final loadingMore = current.copyWith(isLoadingMore: true);
    emit(loadingMore);

    final nextPage = _page + 1;
    final result = await _getGames(page: nextPage, search: _query.search, genre: _query.genre);

    // A new query runs in another handler, so restartable() can't cancel
    // this one. Only append if the list being extended is still on screen.
    if (!identical(state, loadingMore)) return;

    switch (result) {
      case Ok(:final value):
        _page = nextPage;
        emit(GamesLoaded([...current.games, ...value.games], hasMore: value.hasMore));
      case Err():
        // Keep the games already on screen — losing them over a failed
        // "load more" would be worse than just stopping the spinner.
        emit(current.copyWith(isLoadingMore: false));
    }
  }
}
