import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Debounces only the events [shouldDebounce] accepts, then hands the
/// stream to `restartable()` so a new event cancels the handler in flight.
///
/// Built for a search box that also has "search now" actions (pressing
/// enter, tapping a filter): typing waits for a pause, but an immediate
/// event goes straight through and drops whatever keystroke was still
/// waiting — otherwise a half-typed query could fire after the one the
/// user explicitly asked for.
EventTransformer<E> debounceRestartable<E>(
  Duration duration, {
  required bool Function(E event) shouldDebounce,
}) {
  return (events, mapper) =>
      restartable<E>()(_debounceWhere(events, duration, shouldDebounce), mapper);
}

Stream<E> _debounceWhere<E>(
  Stream<E> source,
  Duration duration,
  bool Function(E event) shouldDebounce,
) {
  late final StreamController<E> controller;
  StreamSubscription<E>? subscription;
  Timer? pending;

  controller = StreamController<E>(
    onListen: () {
      subscription = source.listen(
        (event) {
          pending?.cancel();
          if (shouldDebounce(event)) {
            pending = Timer(duration, () => controller.add(event));
          } else {
            controller.add(event);
          }
        },
        onError: controller.addError,
        onDone: () {
          // Closing the bloc drops a keystroke that never got its pause.
          pending?.cancel();
          controller.close();
        },
      );
    },
    onPause: () => subscription?.pause(),
    onResume: () => subscription?.resume(),
    onCancel: () {
      pending?.cancel();
      return subscription?.cancel();
    },
  );
  return controller.stream;
}
