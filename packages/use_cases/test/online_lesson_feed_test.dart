import 'package:test/test.dart';
import 'package:use_cases/use_cases.dart';

import 'fakes.dart';

void main() {
  test('refresh delivers the lessons through watch, sorted by start', () async {
    final later = lessonAt(now.add(const Duration(days: 5)), id: 'later');
    final sooner = lessonAt(now.add(const Duration(days: 1)), id: 'sooner');
    final feed = OnlineLessonFeed(InMemoryLessonRepository([later, sooner]), FixedClock(now));
    final next = feed.watch(professor.id).first;

    await feed.refresh(professor.id);

    final snapshot = (await next)!;
    expect(snapshot.lessons, [sooner, later]);
    expect(snapshot.refreshedAt, now);
    expect(snapshot.waiting, isEmpty);
    expect(snapshot.refusals, isEmpty);
  });

  test('a failed refresh is passed on', () {
    final feed = OnlineLessonFeed(InMemoryLessonRepository()..fail = true, FixedClock(now));

    expect(feed.refresh(professor.id), throwsA(isA<RepositoryException>()));
  });
}
