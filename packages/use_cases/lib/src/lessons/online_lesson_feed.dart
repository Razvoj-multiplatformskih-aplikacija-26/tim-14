import 'dart:async';

import 'package:domain/domain.dart';

import '../clock.dart';
import '../ports/lesson_feed.dart';
import '../ports/lesson_repository.dart';

// LessonFeed bez lokalne baze: backoffice u pregledaču i lažni podaci.
final class OnlineLessonFeed implements LessonFeed {
  OnlineLessonFeed(this._lessons, this._clock);

  final LessonRepository _lessons;
  final Clock _clock;
  final _snapshots = StreamController<LessonSnapshot>.broadcast();

  @override
  Stream<LessonSnapshot?> watch(UserId professor) => _snapshots.stream;

  @override
  Future<void> refresh(UserId professor) async {
    final lessons = [...await _lessons.lessonsOfProfessor(professor)];
    lessons.sort((a, b) => a.start.compareTo(b.start));
    _snapshots.add(LessonSnapshot(lessons, refreshedAt: _clock.now()));
  }

  // Bez reda izmena nema ni naknadnih odbijanja.
  @override
  Future<void> dismissRefusal(String key) async {}
}
