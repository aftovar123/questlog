import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:questlog/core/result.dart';
import 'package:questlog/features/games/domain/entities/game.dart';
import 'package:questlog/features/games/domain/entities/games_page.dart';
import 'package:questlog/features/games/domain/repositories/games_repository.dart';
import 'package:questlog/features/games/domain/usecases/get_games.dart';
import 'package:questlog/features/games/presentation/bloc/games_bloc.dart';
import 'package:questlog/features/games/presentation/bloc/games_event.dart';
import 'package:questlog/features/games/presentation/bloc/games_state.dart';

class _MockGamesRepository extends Mock implements GamesRepository {}

/// Lets the bloc's event stream and handlers run up to their next await.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _MockGamesRepository repository;
  late GetGames getGames;

  setUp(() {
    repository = _MockGamesRepository();
    getGames = GetGames(repository);
  });

  const games = [Game(id: 1, name: 'Hades', imageUrl: null, rating: 4.8)];
  const moreGames = [Game(id: 2, name: 'Celeste', imageUrl: null, rating: 4.6)];
  const zeldaGames = [Game(id: 3, name: 'Zelda', imageUrl: null, rating: 4.9)];
  // Comfortably longer than the debounce, so the search has fired.
  const afterDebounce = Duration(milliseconds: 500);

  group('GamesRequested', () {
    blocTest<GamesBloc, GamesState>(
      'emits [GamesLoading, GamesLoaded] when the repository returns games',
      setUp: () {
        when(() => repository.getGames(page: 1, search: null, genre: null))
            .thenAnswer((_) async => const Ok(GamesPage(games: games, hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) => bloc.add(const GamesRequested()),
      expect: () => [const GamesLoading(), const GamesLoaded(games)],
    );

    blocTest<GamesBloc, GamesState>(
      'emits [GamesLoading, GamesEmpty] when the repository returns no games',
      setUp: () {
        when(() => repository.getGames(page: 1, search: null, genre: null))
            .thenAnswer((_) async => const Ok(GamesPage(games: [], hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) => bloc.add(const GamesRequested()),
      expect: () => [const GamesLoading(), const GamesEmpty()],
    );

    blocTest<GamesBloc, GamesState>(
      'emits [GamesLoading, GamesFailed] when the repository fails',
      setUp: () {
        when(() => repository.getGames(page: 1, search: null, genre: null))
            .thenAnswer((_) async => const Err(NetworkFailure()));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) => bloc.add(const GamesRequested()),
      expect: () => [const GamesLoading(), isA<GamesFailed>()],
    );

    blocTest<GamesBloc, GamesState>(
      'forwards the genre filter to the use case',
      setUp: () {
        when(() => repository.getGames(page: 1, search: null, genre: 'action'))
            .thenAnswer((_) async => const Ok(GamesPage(games: games, hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) => bloc.add(const GamesRequested(genre: 'action')),
      expect: () => [const GamesLoading(), const GamesLoaded(games)],
    );

    blocTest<GamesBloc, GamesState>(
      'restartable: a stale response that resolves after a newer one is ignored',
      setUp: () {
        final firstRequest = Completer<Result<GamesPage>>();
        final secondRequest = Completer<Result<GamesPage>>();
        var callCount = 0;
        when(() => repository.getGames(page: 1, search: null, genre: null)).thenAnswer((_) {
          callCount++;
          if (callCount == 1) {
            // Resolves late, after the newer request has already landed.
            Future<void>.delayed(const Duration(milliseconds: 50), () {
              firstRequest.complete(const Ok(GamesPage(games: games, hasMore: false)));
            });
            return firstRequest.future;
          }
          secondRequest.complete(const Ok(GamesPage(games: moreGames, hasMore: false)));
          return secondRequest.future;
        });
      },
      build: () => GamesBloc(getGames),
      act: (bloc) {
        bloc
          ..add(const GamesRequested())
          ..add(const GamesRequested()); // supersedes the first before it resolves
      },
      wait: const Duration(milliseconds: 100),
      expect: () => [const GamesLoading(), const GamesLoaded(moreGames)],
    );
  });

  group('GamesSearchChanged', () {
    blocTest<GamesBloc, GamesState>(
      'waits for a pause in typing before searching',
      setUp: () {
        when(() => repository.getGames(page: 1, search: 'zelda', genre: null))
            .thenAnswer((_) async => const Ok(GamesPage(games: games, hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) => bloc.add(const GamesSearchChanged('zelda')),
      wait: afterDebounce,
      expect: () => [const GamesLoading(), const GamesLoaded(games)],
    );

    blocTest<GamesBloc, GamesState>(
      'nothing goes out before the debounce elapses',
      build: () => GamesBloc(getGames),
      act: (bloc) => bloc.add(const GamesSearchChanged('zelda')),
      wait: GamesBloc.searchDebounce ~/ 2,
      expect: () => <GamesState>[],
      verify: (_) {
        verifyNever(
          () => repository.getGames(
            page: any(named: 'page'),
            search: any(named: 'search'),
            genre: any(named: 'genre'),
          ),
        );
      },
    );

    blocTest<GamesBloc, GamesState>(
      'rapid keystrokes collapse into a single search for the last query',
      setUp: () {
        when(() => repository.getGames(page: 1, search: 'zelda', genre: null))
            .thenAnswer((_) async => const Ok(GamesPage(games: games, hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) {
        bloc
          ..add(const GamesSearchChanged('z'))
          ..add(const GamesSearchChanged('ze'))
          ..add(const GamesSearchChanged('zelda'));
      },
      wait: afterDebounce,
      expect: () => [const GamesLoading(), const GamesLoaded(games)],
      verify: (_) {
        verify(() => repository.getGames(page: 1, search: 'zelda', genre: null)).called(1);
        verifyNever(() => repository.getGames(page: 1, search: 'z', genre: null));
        verifyNever(() => repository.getGames(page: 1, search: 'ze', genre: null));
      },
    );

    blocTest<GamesBloc, GamesState>(
      'GamesRequested drops a pending keystroke, so a stale query never fires afterward',
      setUp: () {
        when(() => repository.getGames(page: 1, search: 'zelda', genre: null))
            .thenAnswer((_) async => const Ok(GamesPage(games: games, hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) {
        bloc
          ..add(const GamesSearchChanged('partial')) // still typing
          ..add(const GamesRequested(search: 'zelda')); // the user pressed enter
      },
      wait: afterDebounce,
      expect: () => [const GamesLoading(), const GamesLoaded(games)],
      verify: (_) {
        verifyNever(() => repository.getGames(page: 1, search: 'partial', genre: null));
      },
    );
  });

  group('GamesNextPageRequested', () {
    blocTest<GamesBloc, GamesState>(
      'appends the next page and keeps hasMore in sync',
      setUp: () {
        when(() => repository.getGames(page: 2, search: null, genre: null))
            .thenAnswer((_) async => const Ok(GamesPage(games: moreGames, hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      seed: () => const GamesLoaded(games, hasMore: true),
      act: (bloc) => bloc.add(const GamesNextPageRequested()),
      expect: () => [
        const GamesLoaded(games, hasMore: true, isLoadingMore: true),
        const GamesLoaded([...games, ...moreGames]),
      ],
    );

    blocTest<GamesBloc, GamesState>(
      'does nothing when there is no next page',
      build: () => GamesBloc(getGames),
      seed: () => const GamesLoaded(games),
      act: (bloc) => bloc.add(const GamesNextPageRequested()),
      expect: () => <GamesState>[],
      verify: (_) {
        verifyNever(
          () => repository.getGames(
            page: any(named: 'page'),
            search: any(named: 'search'),
            genre: any(named: 'genre'),
          ),
        );
      },
    );

    blocTest<GamesBloc, GamesState>(
      'keeps the games on screen when the next page fails',
      setUp: () {
        when(() => repository.getGames(page: 2, search: null, genre: null))
            .thenAnswer((_) async => const Err(NetworkFailure()));
      },
      build: () => GamesBloc(getGames),
      seed: () => const GamesLoaded(games, hasMore: true),
      act: (bloc) => bloc.add(const GamesNextPageRequested()),
      expect: () => [
        const GamesLoaded(games, hasMore: true, isLoadingMore: true),
        const GamesLoaded(games, hasMore: true),
      ],
    );

    final pageTwo = Completer<Result<GamesPage>>();
    blocTest<GamesBloc, GamesState>(
      'repeated scroll triggers while a page loads fetch it only once',
      setUp: () {
        when(() => repository.getGames(page: 2, search: null, genre: null))
            .thenAnswer((_) => pageTwo.future);
      },
      build: () => GamesBloc(getGames),
      seed: () => const GamesLoaded(games, hasMore: true),
      act: (bloc) async {
        // All three arrive while page 2 is still in flight.
        bloc
          ..add(const GamesNextPageRequested())
          ..add(const GamesNextPageRequested())
          ..add(const GamesNextPageRequested());
        await _settle();
        // hasMore stays true: a scroll event that wasn't dropped would ask for page 3.
        pageTwo.complete(const Ok(GamesPage(games: moreGames, hasMore: true)));
      },
      expect: () => [
        const GamesLoaded(games, hasMore: true, isLoadingMore: true),
        const GamesLoaded([...games, ...moreGames], hasMore: true),
      ],
      verify: (_) {
        verify(() => repository.getGames(page: 2, search: null, genre: null)).called(1);
        verifyNever(() => repository.getGames(page: 3, search: null, genre: null));
      },
    );

    blocTest<GamesBloc, GamesState>(
      'a page that lands after a new search started is not appended to it',
      setUp: () {
        final pageTwo = Completer<Result<GamesPage>>();
        when(() => repository.getGames(page: 2, search: null, genre: null))
            .thenAnswer((_) => pageTwo.future);
        when(() => repository.getGames(page: 1, search: 'zelda', genre: null))
            .thenAnswer((_) async {
              // The old page resolves while the new search is still in flight.
              scheduleMicrotask(
                () => pageTwo.complete(const Ok(GamesPage(games: moreGames, hasMore: false))),
              );
              return const Ok(GamesPage(games: zeldaGames, hasMore: false));
            });
      },
      build: () => GamesBloc(getGames),
      seed: () => const GamesLoaded(games, hasMore: true),
      act: (bloc) async {
        bloc.add(const GamesNextPageRequested());
        await _settle(); // page 2 is now in flight
        bloc.add(const GamesRequested(search: 'zelda'));
      },
      wait: const Duration(milliseconds: 50),
      expect: () => [
        const GamesLoaded(games, hasMore: true, isLoadingMore: true),
        const GamesLoading(),
        const GamesLoaded(zeldaGames),
      ],
    );

    blocTest<GamesBloc, GamesState>(
      'pages through the current query, not the first one',
      setUp: () {
        when(() => repository.getGames(page: 1, search: 'zelda', genre: 'action'))
            .thenAnswer((_) async => const Ok(GamesPage(games: zeldaGames, hasMore: true)));
        when(() => repository.getGames(page: 2, search: 'zelda', genre: 'action'))
            .thenAnswer((_) async => const Ok(GamesPage(games: moreGames, hasMore: false)));
      },
      build: () => GamesBloc(getGames),
      act: (bloc) async {
        bloc.add(const GamesRequested(search: 'zelda', genre: 'action'));
        await _settle();
        bloc.add(const GamesNextPageRequested());
      },
      expect: () => [
        const GamesLoading(),
        const GamesLoaded(zeldaGames, hasMore: true),
        const GamesLoaded(zeldaGames, hasMore: true, isLoadingMore: true),
        const GamesLoaded([...zeldaGames, ...moreGames]),
      ],
    );
  });
}
