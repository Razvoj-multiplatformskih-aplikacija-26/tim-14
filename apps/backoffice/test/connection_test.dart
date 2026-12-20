import 'package:backoffice/text/connection.dart';
import 'package:blocs/blocs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

void main() {
  final now = DateTime(2026, 12, 20, 14, 30);

  String textOf(LessonQueueState state) => connectionText(state, now: now);

  // Osveženo danas u 14:05, ako test ne kaže drugačije.
  LessonQueueLoaded loaded({DateTime? refreshedAt, RepositoryFailure? failure}) => LessonQueueLoaded(
    LessonSnapshot(const [], refreshedAt: (refreshedAt ?? DateTime(2026, 12, 20, 14, 5)).toUtc()),
    tab: QueueTab.pending,
    refreshFailure: failure,
  );

  test('the first load is connecting', () {
    expect(textOf(const LessonQueueInitial()), 'Povezivanje…');
    expect(textOf(const LessonQueueLoading()), 'Povezivanje…');
  });

  test('after a good refresh it says when', () {
    expect(textOf(loaded()), 'Osveženo 14:05');
  });

  test('after a failed refresh it says why, and how old the list is', () {
    expect(
      textOf(loaded(failure: RepositoryFailure.unreachable)),
      'Nema veze sa serverom · poslednje osvežavanje 14:05',
    );
    expect(textOf(loaded(failure: RepositoryFailure.serverError)), 'Greška na serveru · poslednje osvežavanje 14:05');
  });

  test('a list from yesterday has the date too', () {
    final yesterday = DateTime(2026, 12, 19, 14, 5);

    expect(textOf(loaded(refreshedAt: yesterday)), 'Osveženo 19. dec 14:05');
    expect(
      textOf(loaded(refreshedAt: yesterday, failure: RepositoryFailure.unreachable)),
      'Nema veze sa serverom · poslednje osvežavanje 19. dec 14:05',
    );
  });

  test('with nothing stored there is no time to show', () {
    expect(textOf(const LessonQueueFailure(RepositoryFailure.unreachable)), 'Nema veze sa serverom');
  });
}
