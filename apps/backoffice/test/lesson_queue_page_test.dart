import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/data/empty_lesson_repository.dart';
import 'package:backoffice/data/fail_switch.dart';
import 'package:backoffice/data/fake_lesson_repository.dart';
import 'package:backoffice/lessons/connection_line.dart';
import 'package:backoffice/lessons/lesson_detail.dart';
import 'package:backoffice/lessons/lesson_queue_page.dart';
import 'package:backoffice/lessons/queue_table.dart';
import 'package:backoffice/text/domain_errors.dart';
import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

import 'helpers.dart';

void main() {
  late FailSwitch failSwitch;

  // Bez pumpAndSettle, da test može da vidi i stanje dok se učitava.
  Future<void> pumpApp(WidgetTester tester, {LessonRepository? lessons}) async {
    useDesktopSize(tester);
    await pumpBackoffice(tester, fakeDependencies(failSwitch: failSwitch, lessons: lessons));
  }

  Finder inTable(String text) => find.descendant(of: find.byType(QueueTable), matching: find.text(text));
  Finder inDetail(String text) => find.descendant(of: find.byType(LessonDetail), matching: find.text(text));

  // Linija nosi i vreme osvežavanja, koje test ne zna unapred, pa traži samo deo teksta.
  Finder inLine(String text) => find.descendant(of: find.byType(ConnectionLine), matching: find.textContaining(text));

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  setUp(() => failSwitch = FailSwitch());

  testWidgets('shows a spinner while loading, then the pending requests', (tester) async {
    final now = DateTime.now();
    await pumpApp(tester, lessons: FakeLessonRepository(demoLessons(now), failSwitch));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Povezivanje…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(inLine('Osveženo '), findsOneWidget);
    for (final name in ['Ana Marković', 'Nikola Petrović', 'Marija Stojanović', 'Luka Ilić', 'Teodora Đorđević']) {
      expect(inTable(name), findsOneWidget);
    }
    // Prvi red je izabran, pa detalj odmah nešto pokazuje.
    expect(find.text('Izaberite čas iz tabele.'), findsNothing);
  });

  testWidgets('a tab shows only its own lessons', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();

    await tapAndSettle(tester, find.text('Potvrđeni'));

    expect(inTable('Stefan Popović'), findsOneWidget);
    expect(inTable('Vuk Lazić'), findsOneWidget);
    expect(inTable('Nikola Petrović'), findsNothing);
  });

  // Red zahteva je poređan po terminu, a demo termini se računaju od danas. Zato testovi sami biraju red.
  testWidgets('clicking a row shows its message in the detail', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    const luka = 'Osmi sam razred i spremam malu maturu. Najteži su mi zadaci sa procentima i površinama.';
    const teodora = 'Spremam prijemni na FTN u junu. Htela bih da radimo stare testove i vidimo gde gubim poene.';

    await tapAndSettle(tester, inTable('Luka Ilić'));
    expect(inDetail('Luka Ilić'), findsOneWidget);
    expect(find.text(luka), findsOneWidget);

    await tapAndSettle(tester, inTable('Teodora Đorđević'));
    expect(inDetail('Teodora Đorđević'), findsOneWidget);
    expect(find.text(teodora), findsOneWidget);
    expect(find.text(luka), findsNothing);
  });

  testWidgets('Potvrdi on Ana also takes the other two requests for that slot out of Na čekanju', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    await tapAndSettle(tester, inTable('Ana Marković'));

    await tapAndSettle(tester, find.text('Potvrdi'));

    expect(inTable('Ana Marković'), findsNothing);
    expect(inTable('Nikola Petrović'), findsNothing);
    expect(inTable('Marija Stojanović'), findsNothing);
    expect(inTable('Luka Ilić'), findsOneWidget);
  });

  testWidgets('a held lesson that has not started yet shows the Serbian error', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Potvrđeni'));
    await tapAndSettle(tester, inTable('Ana Marković'));

    await tapAndSettle(tester, find.text('Označi kao održan'));

    expect(find.text(const LessonNotStarted().message), findsOneWidget);
    // Čas ostaje potvrđen.
    expect(inTable('Ana Marković'), findsOneWidget);
  });

  testWidgets('a failed load offers Pokušaj ponovo, which loads again', (tester) async {
    failSwitch.failNext = true;
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(find.text('Časovi nisu učitani.'), findsOneWidget);
    expect(inLine('Podaci trenutno nisu dostupni'), findsOneWidget);
    expect(inLine('poslednje osvežavanje'), findsNothing);

    await tapAndSettle(tester, find.text('Pokušaj ponovo'));

    expect(find.text('Časovi nisu učitani.'), findsNothing);
    expect(inLine('Osveženo '), findsOneWidget);
    expect(inTable('Ana Marković'), findsOneWidget);
  });

  testWidgets('a professor without lessons sees the empty state', (tester) async {
    await pumpApp(tester, lessons: const EmptyLessonRepository(delay: Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('Još nema zahteva za časove.'), findsOneWidget);
    expect(inLine('Osveženo '), findsOneWidget);
    expect(find.byType(QueueTable), findsNothing);
  });

  LessonQueueLoaded queueState(WidgetTester tester) =>
      tester.element(find.byType(LessonQueuePage)).read<LessonQueueBloc>().state as LessonQueueLoaded;

  const unavailable = 'Podaci trenutno nisu dostupni. Pokušaj ponovo.';

  testWidgets('a request the student withdrew meanwhile: Potvrdi says so and the row leaves Na čekanju', (
    tester,
  ) async {
    final lessons = FakeLessonRepository(demoLessons(DateTime.now()), failSwitch, delay: Duration.zero);
    await pumpApp(tester, lessons: lessons);
    await tester.pumpAndSettle();
    final stale = queueState(tester).selected!.lesson;

    // Drugi klijent: učenik povlači zahtev, a profesor i dalje gleda staru listu.
    final withdrawn = stale.copyWith(
      status: Cancelled(by: stale.studentId, at: DateTime.now().toUtc()),
    );
    await lessons.save(withdrawn, from: const Pending());

    await tapAndSettle(tester, find.text('Potvrdi'));

    expect(find.text('Čas je u međuvremenu promenjen. Lista je osvežena.'), findsOneWidget);
    // Lista je tiho osvežena: tabela je i dalje tu, a povučen zahtev više nije među zahtevima na čekanju.
    expect(find.byType(QueueTable), findsOneWidget);
    expect(queueState(tester).visibleRows.map((row) => row.lesson.id), isNot(contains(stale.id)));
  });

  testWidgets('a failed action keeps the table and shows the failure text', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    failSwitch.failNext = true;

    await tapAndSettle(tester, find.text('Potvrdi'));

    expect(find.text(unavailable), findsOneWidget);
    expect(find.text('Časovi nisu učitani.'), findsNothing);
    expect(inTable('Ana Marković'), findsOneWidget);
  });

  testWidgets('Osveži reloads in place: even a failed reload keeps the table', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    failSwitch.failNext = true;

    await tapAndSettle(tester, find.byTooltip('Osveži'));

    // Osvežavanje je stiglo do repozitorijuma (potrošilo je grešku), a tabela je ostala.
    expect(failSwitch.failNext, isFalse);
    expect(inLine('Podaci trenutno nisu dostupni · poslednje osvežavanje '), findsOneWidget);
    expect(inTable('Ana Marković'), findsOneWidget);
  });

  // U KT2 je ovde umesto tabele bio ekran sa greškom. Sada lista ostaje, i kad server ne radi.
  testWidgets('Osveži with the server stopped keeps the table and says why, until the next good refresh', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    failSwitch
      ..failure = RepositoryFailure.unreachable
      ..failNext = true;

    await tapAndSettle(tester, find.byTooltip('Osveži'));

    expect(find.text('Časovi nisu učitani.'), findsNothing);
    expect(inTable('Ana Marković'), findsOneWidget);
    expect(inLine('Nema veze sa serverom · poslednje osvežavanje '), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Osveži'));

    expect(inLine('Nema veze sa serverom'), findsNothing);
    expect(inLine('Osveženo '), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
  });

  testWidgets('without a connection Potvrdi says beforehand that it needs one, and afterwards that nothing was saved', (
    tester,
  ) async {
    const hint = 'Potvrda traži vezu: o terminu odlučuje server.';
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);
    failSwitch
      ..failure = RepositoryFailure.unreachable
      ..failNext = true;

    await tapAndSettle(tester, find.byTooltip('Osveži'));
    expect(find.text(hint), findsOneWidget);
    // Ostala dugmad ne traže vezu.
    await tapAndSettle(tester, find.text('Potvrđeni'));
    expect(find.text(hint), findsNothing);

    await tapAndSettle(tester, find.text('Na čekanju').first);
    final lesson = queueState(tester).selected!.lesson;
    failSwitch.failNext = true;
    await tapAndSettle(tester, find.text('Potvrdi'));
    expect(find.text('Nema veze sa serverom. Izmena nije sačuvana.'), findsOneWidget);
    expect(queueState(tester).selected!.lesson, lesson);

    await tapAndSettle(tester, find.byTooltip('Osveži'));
    expect(find.text(hint), findsNothing);
  });

  testWidgets('the app refreshes by itself every 15 seconds', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    failSwitch.failNext = true;

    await tester.pump(syncEvery - const Duration(seconds: 1));
    expect(failSwitch.failNext, isTrue);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(failSwitch.failNext, isFalse);
  });

  testWidgets('Ctrl+R and Cmd+R refresh like the button', (tester) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();

    for (final modifier in [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.metaLeft]) {
      failSwitch.failNext = true;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();

      expect(failSwitch.failNext, isFalse, reason: '$modifier+R did not reach the repository');
    }
    expect(inTable('Ana Marković'), findsOneWidget);
  });
}
