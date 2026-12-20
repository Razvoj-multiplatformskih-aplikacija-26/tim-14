import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:test/test.dart';
import 'package:use_cases/use_cases.dart';

import 'fakes.dart';

void main() {
  final held = lessonAt(
    now.subtract(const Duration(days: 7)),
    id: 'held',
    status: Held(at: now),
  );
  final first = lessonAt(now.add(const Duration(days: 2)), id: 'first');
  final second = lessonAt(now.add(const Duration(days: 3)), id: 'second');
  final confirmed = lessonAt(
    now.add(const Duration(days: 4)),
    id: 'confirmed',
    status: Confirmed(at: now),
  );
  final lessons = [held, first, second, confirmed];

  // Tri zahteva za isti termin i jedan za kasniji.
  final chosen = lessonAt(now.add(const Duration(days: 5)), id: 'chosen', slot: 'thu-17');
  final rivalA = lessonAt(now.add(const Duration(days: 5)), id: 'rival-a', slot: 'thu-17');
  final rivalB = lessonAt(now.add(const Duration(days: 5)), id: 'rival-b', slot: 'thu-17');
  final nextRequest = lessonAt(now.add(const Duration(days: 6)), id: 'next');
  final sooner = lessonAt(now.add(const Duration(days: 1)), id: 'sooner');

  late InMemoryLessonRepository repository;
  late FakeLessonFeed feed;

  setUp(() {
    repository = InMemoryLessonRepository(lessons);
    feed = FakeLessonFeed();
  });

  LessonQueueBloc blocOver(LessonFeed feed) {
    final clock = FixedClock(now);
    return LessonQueueBloc(
      feed,
      professor,
      ConfirmLesson(repository, clock, professor),
      RejectLesson(repository, clock, professor),
      RecordHeld(repository, clock, professor),
      RecordNoShow(repository, clock, professor),
    );
  }

  // Lista stiže iz repozitorijuma, kao u pregledaču.
  LessonQueueBloc buildBloc() => blocOver(OnlineLessonFeed(repository, FixedClock(now)));

  // Listu i greške šalje test.
  LessonQueueBloc buildBlocWithFakeFeed() => blocOver(feed);

  LessonQueueLoaded loaded(
    List<Lesson> lessons, {
    QueueTab tab = QueueTab.pending,
    LessonId? selected,
    RepositoryFailure? refreshFailure,
    ActionNotice? notice,
  }) => LessonQueueLoaded(
    LessonSnapshot(lessons, refreshedAt: now),
    tab: tab,
    selectedId: selected,
    refreshFailure: refreshFailure,
    notice: notice,
  );

  // Ekran je otvoren i lista je stigla. Testovi posle ovoga preskaču ta dva stanja (skip: 2).
  Future<void> open(LessonQueueBloc bloc) async {
    bloc.add(QueueRequested());
    await pumpEventQueue();
  }

  test('a row offers buttons by its status', () {
    expect(QueueRow(first).actions, [QueueAction.confirm, QueueAction.reject]);
    expect(QueueRow(confirmed).actions, [QueueAction.held, QueueAction.noShow]);
    expect(QueueRow(held).actions, isEmpty);
  });

  test('every state knows if the last refresh failed', () {
    expect(const LessonQueueInitial().refreshFailed, isFalse);
    expect(const LessonQueueLoading().refreshFailed, isFalse);
    expect(const LessonQueueFailure(RepositoryFailure.unreachable).refreshFailed, isTrue);
    expect(loaded(lessons).refreshFailed, isFalse);
    expect(loaded(lessons, refreshFailure: RepositoryFailure.serverError).refreshFailed, isTrue);
  });

  group('opening', () {
    blocTest<LessonQueueBloc, LessonQueueState>(
      'shows the queue sorted, with the first pending request selected',
      setUp: () => repository = InMemoryLessonRepository([second, held, confirmed, first]),
      build: buildBloc,
      act: open,
      expect: () => [const LessonQueueLoading(), loaded(lessons, selected: first.id)],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'a professor without lessons gets an empty list',
      setUp: () => repository = InMemoryLessonRepository(),
      build: buildBloc,
      act: open,
      expect: () => [const LessonQueueLoading(), loaded([])],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'shows a failure when nothing is stored and the refresh fails',
      setUp: () => repository.fail = true,
      build: buildBloc,
      act: open,
      expect: () => [const LessonQueueLoading(), const LessonQueueFailure(RepositoryFailure.unavailable)],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'retry after a failure loads the queue',
      setUp: () => repository.fail = true,
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        repository.fail = false;
        bloc.add(QueueRetried());
      },
      skip: 2,
      expect: () => [const LessonQueueLoading(), loaded(lessons, selected: first.id)],
    );

    // Bez mreže: lista je sačuvana na računaru, a osvežavanje ne uspeva.
    blocTest<LessonQueueBloc, LessonQueueState>(
      'without the server the stored list is shown, also when the failure comes before the list',
      setUp: () => feed.failure = RepositoryFailure.unreachable,
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliver(lessons);
      },
      expect: () => [
        const LessonQueueLoading(),
        const LessonQueueFailure(RepositoryFailure.unreachable),
        loaded(lessons, selected: first.id, refreshFailure: RepositoryFailure.unreachable),
      ],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'without the server the stored list is shown, also when the list comes before the failure',
      setUp: () => feed
        ..failure = RepositoryFailure.unreachable
        ..gate = Completer(),
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliver(lessons);
        await pumpEventQueue();
        feed.gate!.complete();
      },
      expect: () => [
        const LessonQueueLoading(),
        loaded(lessons, selected: first.id),
        loaded(lessons, selected: first.id, refreshFailure: RepositoryFailure.unreachable),
      ],
    );

    // Lokalna baza javi promenu tek posle uspešnog osvežavanja, pa stara greška ne sme da se prenese.
    blocTest<LessonQueueBloc, LessonQueueState>(
      'a list that arrives after a good refresh does not carry the old failure',
      setUp: () => feed.failure = RepositoryFailure.unreachable,
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.failure = null;
        bloc.add(QueueRefreshed());
        await pumpEventQueue();
        feed.deliver(lessons);
      },
      skip: 2,
      expect: () => [const LessonQueueLoading(), loaded(lessons, selected: first.id)],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'nothing stored yet is not an empty list',
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliverNothing();
      },
      expect: () => [const LessonQueueLoading()],
    );
  });

  group('selection', () {
    blocTest<LessonQueueBloc, LessonQueueState>(
      'moving down selects the next row',
      build: buildBloc,
      seed: () => loaded(lessons, selected: first.id),
      act: (bloc) => bloc.add(SelectionMoved(1)),
      expect: () => [loaded(lessons, selected: second.id)],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'moving up on the first row stays there',
      build: buildBloc,
      seed: () => loaded(lessons, selected: first.id),
      act: (bloc) => bloc.add(SelectionMoved(-1)),
      expect: () => <LessonQueueState>[],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'moving down on the last row stays there',
      build: buildBloc,
      seed: () => loaded(lessons, selected: second.id),
      act: (bloc) => bloc.add(SelectionMoved(1)),
      expect: () => <LessonQueueState>[],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'clicking a row selects it, and the reason of a failed refresh stays',
      build: buildBloc,
      seed: () => loaded(lessons, selected: first.id, refreshFailure: RepositoryFailure.unreachable),
      act: (bloc) => bloc.add(RowSelected(second.id)),
      expect: () => [loaded(lessons, selected: second.id, refreshFailure: RepositoryFailure.unreachable)],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'changing the tab shows its rows and selects the first one',
      build: buildBloc,
      seed: () => loaded(lessons, selected: first.id),
      act: (bloc) => bloc.add(TabChanged(QueueTab.confirmed)),
      expect: () => [loaded(lessons, tab: QueueTab.confirmed, selected: confirmed.id)],
      verify: (bloc) => expect((bloc.state as LessonQueueLoaded).visibleRows, [QueueRow(confirmed)]),
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'changing to an empty tab selects nothing',
      build: buildBloc,
      seed: () => loaded(lessons, selected: first.id),
      act: (bloc) => bloc.add(TabChanged(QueueTab.archive)),
      expect: () => [loaded(lessons, tab: QueueTab.archive)],
    );
  });

  group('new data', () {
    blocTest<LessonQueueBloc, LessonQueueState>(
      'reaches the screen by itself and keeps the selection',
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliver(lessons);
        await pumpEventQueue();
        bloc.add(RowSelected(second.id));
        await pumpEventQueue();
        // Nov zahtev dođe ispred, pa je izabrani čas sad u drugom redu tabele.
        feed.deliver([sooner, ...lessons]);
      },
      skip: 3,
      expect: () => [
        loaded([sooner, ...lessons], selected: second.id),
      ],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'when the selected lesson leaves the tab, the one in its place is selected',
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliver([first, second]);
        await pumpEventQueue();
        feed.deliver([first.copyWith(status: Confirmed(at: now)), second]);
      },
      skip: 2,
      expect: () => [
        loaded([first.copyWith(status: Confirmed(at: now)), second], selected: second.id),
      ],
    );
  });

  group('refresh', () {
    blocTest<LessonQueueBloc, LessonQueueState>(
      'a failed refresh keeps the list and remembers why, the next good one clears it',
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        repository
          ..fail = true
          ..failure = RepositoryFailure.unreachable;
        bloc.add(QueueRefreshed());
        await pumpEventQueue();
        repository.fail = false;
        bloc.add(QueueRefreshed());
      },
      skip: 2,
      expect: () => [
        loaded(lessons, selected: first.id, refreshFailure: RepositoryFailure.unreachable),
        loaded(lessons, selected: first.id),
      ],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'while one is running, another is not started',
      setUp: () => feed.gate = Completer(),
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        bloc.add(QueueRefreshed());
        await pumpEventQueue();
        feed.gate!.complete();
      },
      verify: (_) => expect(feed.refreshCalls, 1),
    );

    // Osvežavanje u toku je možda preuzelo listu pre potvrde, pa bi ekran pokazivao staro stanje do sledećeg.
    blocTest<LessonQueueBloc, LessonQueueState>(
      'an action that ends while one is running gets its own refresh after it',
      setUp: () => feed.gate = Completer(),
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliver(lessons);
        await pumpEventQueue();
        bloc.add(ConfirmPressed());
        await pumpEventQueue();
        expect(feed.refreshCalls, 1);
        feed.gate!.complete();
      },
      verify: (_) => expect(feed.refreshCalls, 2),
    );
  });

  group('actions', () {
    blocTest<LessonQueueBloc, LessonQueueState>(
      'confirming a request rejects the others for that slot and selects the next request',
      setUp: () => repository = InMemoryLessonRepository([chosen, rivalA, rivalB, nextRequest]),
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        bloc.add(ConfirmPressed());
      },
      skip: 2,
      expect: () => [
        loaded([
          chosen.copyWith(status: Confirmed(at: now)),
          rivalA.copyWith(
            status: Rejected(cause: RejectionCause.slotTaken, at: now),
          ),
          rivalB.copyWith(
            status: Rejected(cause: RejectionCause.slotTaken, at: now),
          ),
          nextRequest,
        ], selected: nextRequest.id),
      ],
      verify: (_) => expect(
        {for (final lesson in repository.lessons) lesson.id: lesson.status},
        {
          chosen.id: Confirmed(at: now),
          rivalA.id: Rejected(cause: RejectionCause.slotTaken, at: now),
          rivalB.id: Rejected(cause: RejectionCause.slotTaken, at: now),
          nextRequest.id: const Pending(),
        },
      ),
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'marking a future lesson as held shows the reason',
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        bloc.add(TabChanged(QueueTab.confirmed));
        await pumpEventQueue();
        bloc.add(HeldPressed(confirmed.id));
      },
      skip: 3,
      expect: () => [
        loaded(
          lessons,
          tab: QueueTab.confirmed,
          selected: confirmed.id,
          notice: const ActionRejected(LessonNotStarted()),
        ),
        loaded(lessons, tab: QueueTab.confirmed, selected: confirmed.id),
      ],
      verify: (_) =>
          expect(repository.lessons.firstWhere((lesson) => lesson.id == confirmed.id).status, isA<Confirmed>()),
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'the same error shows again on the second press',
      build: buildBloc,
      seed: () => loaded(
        lessons,
        tab: QueueTab.confirmed,
        selected: confirmed.id,
        notice: const ActionRejected(LessonNotStarted()),
      ),
      act: (bloc) => bloc.add(HeldPressed(confirmed.id)),
      expect: () => [
        loaded(lessons, tab: QueueTab.confirmed, selected: confirmed.id),
        loaded(
          lessons,
          tab: QueueTab.confirmed,
          selected: confirmed.id,
          notice: const ActionRejected(LessonNotStarted()),
        ),
        loaded(lessons, tab: QueueTab.confirmed, selected: confirmed.id),
      ],
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'a second action while the first one is saving is ignored',
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        bloc
          ..add(ConfirmPressed())
          ..add(RejectPressed());
      },
      // Da je i odbijanje krenulo, pravilo bi ga odbilo i stigla bi poruka.
      expect: () => everyElement(isNot(isA<LessonQueueLoaded>().having((state) => state.notice, 'notice', isNotNull))),
      verify: (_) => expect(repository.lessons.firstWhere((lesson) => lesson.id == first.id).status, isA<Confirmed>()),
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'a repository error during an action keeps the list and shows the failure',
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        repository.fail = true;
        bloc.add(ConfirmPressed());
      },
      skip: 2,
      expect: () => [loaded(lessons, selected: first.id, notice: const ActionFailed(RepositoryFailure.unavailable))],
    );

    test('signing out while an action is saving does not break anything', () async {
      repository.gate = Completer();
      final bloc = buildBloc();
      await open(bloc);
      bloc.add(RejectPressed());
      await pumpEventQueue();

      final closing = bloc.close();
      repository.gate!.complete();
      await closing;
      await pumpEventQueue();

      expect(repository.lessons.firstWhere((lesson) => lesson.id == first.id).status, isA<Rejected>());
    });

    // Kasni klijent: učenik je povukao zahtev, a profesor još gleda staru listu u kojoj je zahtev na čekanju.
    final withdrawn = first.copyWith(
      status: Cancelled(by: student.id, at: now),
    );
    blocTest<LessonQueueBloc, LessonQueueState>(
      'a refused action shows the reason, then the new list without a spinner',
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        await repository.save(withdrawn, from: const Pending());
        bloc.add(ConfirmPressed());
      },
      skip: 2,
      // Između ova dva stanja javi se i kraj osvežavanja, pa nisu odmah jedno za drugim.
      expect: () => containsAllInOrder([
        loaded(lessons, selected: first.id, notice: const ActionRejected(LessonChanged())),
        // Povučen zahtev je sad u arhivi, pa izbor prelazi na red koji je na njegovom mestu.
        loaded([held, withdrawn, second, confirmed], selected: second.id),
      ]),
    );
  });

  group('a note for a held lesson', () {
    // Dva časa koja su već počela, pa oba mogu da se označe kao održana.
    final earlier = lessonAt(
      now.subtract(const Duration(hours: 3)),
      id: 'earlier',
      status: Confirmed(at: now),
    );
    final later = lessonAt(
      now.subtract(const Duration(hours: 1)),
      id: 'later',
      status: Confirmed(at: now),
    );
    final note = LessonNote.parse('Razlomci').valueOrNull!;

    LessonStatus statusOf(Lesson lesson) => repository.lessons.firstWhere((other) => other.id == lesson.id).status;

    blocTest<LessonQueueBloc, LessonQueueState>(
      'is saved with the selected lesson',
      setUp: () => repository = InMemoryLessonRepository([earlier, later]),
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        bloc
          ..add(TabChanged(QueueTab.confirmed))
          ..add(HeldPressed(earlier.id, note: note));
      },
      verify: (_) {
        expect(statusOf(earlier), Held(at: now, note: note));
        expect(statusOf(later), isA<Confirmed>());
      },
    );

    // Dijalog je otvoren za earlier, učenik ga u međuvremenu otkaže, pa osvežavanje izabere later.
    blocTest<LessonQueueBloc, LessonQueueState>(
      'does not land on another lesson when the selection moved meanwhile',
      setUp: () => repository = InMemoryLessonRepository([earlier, later]),
      build: buildBloc,
      act: (bloc) async {
        await open(bloc);
        bloc.add(TabChanged(QueueTab.confirmed));
        await pumpEventQueue();
        final cancelled = earlier.copyWith(
          status: Cancelled(by: student.id, at: now),
        );
        await repository.save(cancelled, from: earlier.status);
        bloc.add(QueueRefreshed());
        await pumpEventQueue();
        expect((bloc.state as LessonQueueLoaded).selectedId, later.id);

        bloc.add(HeldPressed(earlier.id, note: note));
      },
      verify: (bloc) {
        expect(statusOf(earlier), isA<Cancelled>());
        expect(statusOf(later), isA<Confirmed>());
        expect((bloc.state as LessonQueueLoaded).notice, const ActionRejected(LessonChanged()));
      },
    );
  });

  group('changes that wait or were refused', () {
    LessonQueueLoaded stateOf(LessonQueueBloc bloc) => bloc.state as LessonQueueLoaded;

    blocTest<LessonQueueBloc, LessonQueueState>(
      'only the lesson whose change is not on the server yet is waiting',
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliver(lessons, waiting: {held.id});
      },
      verify: (bloc) => expect(stateOf(bloc).rows.where((row) => row.waiting).map((row) => row.lesson), [held]),
    );

    // Isti časovi, samo je izmena stigla na server. Da su stanja jednaka, natpis bi ostao na ekranu.
    blocTest<LessonQueueBloc, LessonQueueState>(
      'a row stops waiting once its change is sent',
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed
          ..deliver(lessons, waiting: {held.id})
          ..deliver(lessons);
      },
      verify: (bloc) => expect(stateOf(bloc).rows.where((row) => row.waiting), isEmpty),
    );

    final refusal = RefusedChange(
      key: 'key-1',
      lessonId: confirmed.id,
      intended: Held(at: now),
      reason: const LessonChanged(),
    );

    blocTest<LessonQueueBloc, LessonQueueState>(
      'U redu tells the feed which refusal was read, and it leaves the screen with the next snapshot',
      build: buildBlocWithFakeFeed,
      act: (bloc) async {
        await open(bloc);
        feed.deliver(lessons, refusals: [refusal]);
        await pumpEventQueue();
        expect(stateOf(bloc).snapshot.refusals, [refusal]);

        bloc.add(RefusalDismissed('key-1'));
        await pumpEventQueue();
        feed.deliver(lessons);
      },
      verify: (bloc) {
        expect(feed.dismissed, ['key-1']);
        expect(stateOf(bloc).snapshot.refusals, isEmpty);
      },
    );
  });
}
