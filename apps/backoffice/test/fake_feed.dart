import 'dart:async';

import 'package:domain/domain.dart';
import 'package:use_cases/use_cases.dart';

// Kao lokalna baza, ali test sam kaže šta je u njoj. Uz lažne podatke ništa ne čeka i ništa nije odbijeno.
final class FakeFeed implements LessonFeed {
  FakeFeed(this._current);

  LessonSnapshot _current;
  final _snapshots = StreamController<LessonSnapshot>.broadcast();

  // null: server radi. Inače osvežavanje baca ovu grešku.
  RepositoryFailure? failure;

  void show(LessonSnapshot next) {
    _current = next;
    _snapshots.add(next);
  }

  @override
  Stream<LessonSnapshot?> watch(UserId professor) => _snapshots.stream;

  @override
  Future<void> refresh(UserId professor) async {
    if (failure case final failure?) throw RepositoryException('Lažni feed', failure: failure);
    _snapshots.add(_current);
  }

  @override
  Future<void> dismissRefusal(String key) async => show(
    LessonSnapshot(
      _current.lessons,
      refreshedAt: _current.refreshedAt,
      waiting: _current.waiting,
      refusals: [
        for (final refusal in _current.refusals)
          if (refusal.key != key) refusal,
      ],
    ),
  );
}
