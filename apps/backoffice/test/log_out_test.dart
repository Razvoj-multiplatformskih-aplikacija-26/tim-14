import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/router.dart';
import 'package:backoffice/text/session.dart';
import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:use_cases/use_cases.dart';

import 'fake_feed.dart';
import 'helpers.dart';

void main() {
  final now = DateTime.now().toUtc();
  const twoLessons = {LessonId('c-06'), LessonId('c-09')};
  const twoWait =
      'Neposlate izmene: 2. Ostaju na ovom računaru i šalju se kad se ponovo prijaviš. '
      'Ne šalju se u ime drugog korisnika.';
  const offline = 'Bez veze sa serverom niko ne može da se prijavi.';

  LessonSnapshot snapshot({Set<LessonId> waiting = const {}}) =>
      LessonSnapshot(demoLessons(now), refreshedAt: now, waiting: waiting);

  group('the warning', () {
    LessonQueueLoaded loaded({Set<LessonId> waiting = const {}, RepositoryFailure? failure}) => LessonQueueLoaded(
      snapshot(waiting: waiting),
      tab: QueueTab.pending,
      refreshFailure: failure,
    );

    test('says how many changes wait, and that there is no connection', () {
      expect(logOutWarning(loaded(waiting: twoLessons)), twoWait);
      expect(logOutWarning(loaded(failure: RepositoryFailure.unreachable)), offline);
      expect(logOutWarning(loaded(waiting: twoLessons, failure: RepositoryFailure.unreachable)), '$twoWait $offline');
      // Ni lista nikad nije stigla, a veze nema.
      expect(logOutWarning(const LessonQueueFailure(RepositoryFailure.unreachable)), offline);
    });

    test('is not needed when everything is sent', () {
      expect(logOutWarning(loaded()), isNull);
      expect(logOutWarning(const LessonQueueLoading()), isNull);
    });
  });

  late GoRouter router;

  // Prijavi korisnika, pa klikni Odjava u meniju.
  Future<void> pressLogOut(WidgetTester tester, {User user = milica, required FakeFeed feed}) async {
    router = await pumpBackoffice(tester, fakeDependencies(signedIn: user, feed: feed));
    await tester.pumpAndSettle();
    if (find.text(user.name).evaluate().isEmpty) {
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(user.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Odjava'));
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('with unsent changes it asks first: Odustani stays, Odjavi se leaves', (tester) async {
    useDesktopSize(tester);
    await pressLogOut(tester, feed: FakeFeed(snapshot(waiting: twoLessons)));
    expect(find.text('Odjaviti se?'), findsOneWidget);
    expect(find.text(twoWait), findsOneWidget);

    await tapAndSettle(tester, find.text('Odustani'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(locationOf(router), Routes.lessons);

    await tapAndSettle(tester, find.text(milica.name));
    await tapAndSettle(tester, find.text('Odjava'));
    await tapAndSettle(tester, find.text('Odjavi se'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(locationOf(router), Routes.login);
  });

  testWidgets('a click outside the dialog is the same as Odustani', (tester) async {
    useDesktopSize(tester);
    await pressLogOut(tester, feed: FakeFeed(snapshot(waiting: twoLessons)));

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(locationOf(router), Routes.lessons);
  });

  testWidgets('without a connection it asks too', (tester) async {
    useDesktopSize(tester);
    await pressLogOut(tester, feed: FakeFeed(snapshot())..failure = RepositoryFailure.unreachable);

    expect(find.text(offline), findsOneWidget);
  });

  testWidgets('works from the drawer in a narrow window', (tester) async {
    useNarrowSize(tester);
    await pressLogOut(tester, feed: FakeFeed(snapshot(waiting: twoLessons)));

    await tapAndSettle(tester, find.text('Odjavi se'));

    expect(locationOf(router), Routes.login);
  });

  testWidgets('when everything is sent, it leaves without asking', (tester) async {
    useDesktopSize(tester);
    await pressLogOut(tester, feed: FakeFeed(snapshot()));

    expect(locationOf(router), Routes.login);
  });

  // Administrator nema LessonQueueBloc, pa Odjava ne sme ni da ga traži.
  testWidgets('the admin is never asked', (tester) async {
    useDesktopSize(tester);
    await pressLogOut(
      tester,
      user: admin,
      feed: FakeFeed(snapshot(waiting: twoLessons)),
    );

    expect(locationOf(router), Routes.login);
  });
}
