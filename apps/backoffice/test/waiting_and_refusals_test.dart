import 'dart:async';

import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/lessons/lesson_detail.dart';
import 'package:backoffice/lessons/queue_list.dart';
import 'package:backoffice/lessons/queue_table.dart';
import 'package:backoffice/lessons/refusal_list.dart';
import 'package:backoffice/lessons/waiting_badge.dart';
import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

import 'helpers.dart';

// Kao lokalna baza, ali test sam kaže šta je u njoj. Uz lažne podatke ništa ne čeka i ništa nije odbijeno.
final class _FeedOfTest implements LessonFeed {
  _FeedOfTest(this._current);

  LessonSnapshot _current;
  final _snapshots = StreamController<LessonSnapshot>.broadcast();

  void show(LessonSnapshot next) {
    _current = next;
    _snapshots.add(next);
  }

  @override
  Stream<LessonSnapshot?> watch(UserId professor) => _snapshots.stream;

  @override
  Future<void> refresh(UserId professor) async => _snapshots.add(_current);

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

void main() {
  final now = DateTime.now().toUtc();
  // Stefanov čas c-06 je upravo označen kao održan, a ostali su kao u demo podacima.
  final lessons = [
    for (final lesson in demoLessons(now))
      lesson.id == const LessonId('c-06') ? lesson.copyWith(status: Held(at: now)) : lesson,
  ];

  RefusedChange refusal(String key, String lessonId, LessonStatus intended) =>
      RefusedChange(key: key, lessonId: LessonId(lessonId), intended: intended, reason: const LessonChanged());
  final first = refusal('key-1', 'c-06', NoShow(at: now));
  final second = refusal('key-2', 'c-07', Held(at: now));

  LessonSnapshot snapshot({Set<LessonId> waiting = const {}, List<RefusedChange> refusals = const []}) =>
      LessonSnapshot(lessons, refreshedAt: now, waiting: waiting, refusals: refusals);

  Future<_FeedOfTest> open(WidgetTester tester, LessonSnapshot snapshot) async {
    final feed = _FeedOfTest(snapshot);
    await pumpBackoffice(tester, fakeDependencies(feed: feed));
    await tester.pumpAndSettle();
    return feed;
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder labelIn(Type part) => find.descendant(of: find.byType(part), matching: find.byType(WaitingBadge));
  const sentence = 'Sačuvano na ovom računaru. Šalje se serveru čim se veza vrati.';

  group('Čeka slanje', () {
    testWidgets('marks only the waiting lesson, in the table and the detail, until it is sent', (tester) async {
      useDesktopSize(tester);
      final feed = await open(tester, snapshot(waiting: {const LessonId('c-06')}));
      // U tabu „Na čekanju“ nijedan čas ne čeka slanje.
      expect(find.byType(WaitingBadge), findsNothing);

      await tapAndSettle(tester, find.text('Održani'));
      expect(find.descendant(of: find.byType(QueueTable), matching: find.text('Održano')), findsAtLeast(2));
      expect(labelIn(QueueTable), findsOneWidget);

      await tapAndSettle(
        tester,
        find.descendant(of: find.byType(QueueTable), matching: find.text('Stefan Popović')).first,
      );
      expect(labelIn(LessonDetail), findsOneWidget);
      expect(find.text(sentence), findsOneWidget);

      feed.show(snapshot());
      await tester.pumpAndSettle();
      expect(find.byType(WaitingBadge), findsNothing);
      expect(find.text(sentence), findsNothing);
    });

    testWidgets('marks the card in a narrow window', (tester) async {
      useNarrowSize(tester);
      await open(tester, snapshot(waiting: {const LessonId('c-06')}));

      await tapAndSettle(tester, find.text('Održani'));

      expect(labelIn(QueueList), findsOneWidget);
    });
  });

  group('refused changes', () {
    testWidgets('stay in every tab, and U redu removes only that one', (tester) async {
      useDesktopSize(tester);
      await open(tester, snapshot(refusals: [first, second]));

      for (final tab in ['Na čekanju', 'Potvrđeni', 'Održani', 'Arhiva']) {
        await tapAndSettle(tester, find.text(tab).first);
        expect(find.textContaining('izmenu „Neodržan“ (Stefan Popović, '), findsOneWidget, reason: tab);
        expect(find.textContaining('izmenu „Održan“ ('), findsOneWidget, reason: tab);
      }

      await tapAndSettle(tester, find.text('U redu').first);
      expect(find.textContaining('izmenu „Neodržan“'), findsNothing);
      expect(find.textContaining('izmenu „Održan“ ('), findsOneWidget);

      await tapAndSettle(tester, find.text('U redu'));
      expect(find.byType(RefusalList), findsNothing);
    });

    // Dugme nestane zajedno sa fokusom koji je bio na njemu, pa fokus mora da se vrati tabeli.
    testWidgets('after U redu the arrows still move the selection', (tester) async {
      useDesktopSize(tester);
      await open(tester, snapshot(refusals: [first, second]));
      LessonId? selectedId() =>
          (tester.element(find.byType(QueueTable)).read<LessonQueueBloc>().state as LessonQueueLoaded).selectedId;

      await tapAndSettle(tester, find.text('U redu').first);
      final before = selectedId();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final afterClick = selectedId();
      expect(afterClick, isNot(before));

      // Isto kad se do dugmeta dođe tasterom Tab, a pritisne ga Enter.
      Focus.of(tester.element(find.text('U redu'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(RefusalList), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(selectedId(), isNot(afterClick));
    });

    testWidgets('are there even when the list is empty', (tester) async {
      useDesktopSize(tester);
      await open(tester, LessonSnapshot(const [], refreshedAt: now, refusals: [first]));

      expect(find.text('Još nema zahteva za časove.'), findsOneWidget);
      expect(find.textContaining('Server nije prihvatio izmenu „Neodržan“. '), findsOneWidget);
    });

    // Poruka se ubaci iznad detalja. Detalj ispod nje mora da ostane isti, a ne da krene ispočetka od liste.
    testWidgets('do not close the detail that is open in a narrow window', (tester) async {
      useNarrowSize(tester);
      final feed = await open(tester, snapshot());
      await tapAndSettle(tester, find.text('Luka Ilić'));
      expect(find.byType(LessonDetail), findsOneWidget);

      feed.show(snapshot(refusals: [first]));
      await tester.pumpAndSettle();

      expect(find.byType(RefusalList), findsOneWidget);
      expect(find.byType(LessonDetail), findsOneWidget);
    });

    // Da poruke uzmu sav prostor, Flutter bi oborio test, a tabela ne bi mogla da se klikne.
    testWidgets('leave room for the table even when there are many', (tester) async {
      useDesktopSize(tester);
      await open(tester, snapshot(refusals: [for (var i = 0; i < 10; i++) refusal('key-$i', 'c-06', NoShow(at: now))]));

      expect(find.text('U redu'), findsNWidgets(10));
      expect(tester.getSize(find.byType(QueueTable)).height, greaterThan(400));
      await tapAndSettle(tester, find.descendant(of: find.byType(QueueTable), matching: find.text('Luka Ilić')));
      expect(find.descendant(of: find.byType(LessonDetail), matching: find.text('Luka Ilić')), findsOneWidget);
    });
  });
}
