import 'package:backoffice/data/fail_switch.dart';
import 'package:backoffice/lessons/lesson_detail.dart';
import 'package:backoffice/lessons/queue_list.dart';
import 'package:backoffice/lessons/queue_table.dart';
import 'package:blocs/blocs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui/ui.dart';
import 'package:use_cases/use_cases.dart';

import 'helpers.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    useNarrowSize(tester);
    await pumpBackoffice(tester, fakeDependencies());
    await tester.pumpAndSettle();
  }

  Finder inList(String text) => find.descendant(of: find.byType(QueueList), matching: find.text(text));
  Finder inTable(String text) => find.descendant(of: find.byType(QueueTable), matching: find.text(text));
  Finder inDetail(String text) => find.descendant(of: find.byType(LessonDetail), matching: find.text(text));

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> resize(WidgetTester tester, void Function(WidgetTester) useSize) async {
    useSize(tester);
    await tester.pumpAndSettle();
  }

  const luka = 'Osmi sam razred i spremam malu maturu. Najteži su mi zadaci sa procentima i površinama.';
  const teodora = 'Spremam prijemni na FTN u junu. Htela bih da radimo stare testove i vidimo gde gubim poene.';

  testWidgets('a narrow window shows the list instead of the table and the detail', (tester) async {
    await pumpApp(tester);

    expect(find.byType(QueueList), findsOneWidget);
    expect(find.byType(QueueTable), findsNothing);
    expect(find.byType(LessonDetail), findsNothing);
    for (final name in ['Ana Marković', 'Nikola Petrović', 'Marija Stojanović', 'Luka Ilić', 'Teodora Đorđević']) {
      expect(inList(name), findsOneWidget);
    }
  });

  // Kad nema mesta, linija pređe u novi red. Da je izašla iz prozora, Flutter bi oborio test.
  testWidgets('the connection line stays visible in a narrow window', (tester) async {
    final failSwitch = FailSwitch();
    useNarrowSize(tester);
    await pumpBackoffice(tester, fakeDependencies(failSwitch: failSwitch));
    await tester.pumpAndSettle();
    failSwitch
      ..failure = RepositoryFailure.unreachable
      ..failNext = true;

    await tapAndSettle(tester, find.byTooltip('Osveži'));

    final line = find.textContaining('Nema veze sa serverom · poslednje osvežavanje ');
    expect(line, findsOneWidget);
    final wideHeight = tester.getSize(line).height;

    await resize(tester, (tester) => tester.view.physicalSize = const Size(420, 900));
    expect(tester.getSize(line).height, greaterThan(wideHeight));
    expect(find.byTooltip('Osveži').hitTestable(), findsOneWidget);
  });

  testWidgets('tapping a card opens its detail, and Nazad goes back to the list', (tester) async {
    await pumpApp(tester);

    await tapAndSettle(tester, inList('Luka Ilić'));
    expect(find.byType(QueueList), findsNothing);
    expect(inDetail('Luka Ilić'), findsOneWidget);
    expect(inDetail(luka), findsOneWidget);

    await tapAndSettle(tester, find.text('Nazad'));
    expect(find.byType(LessonDetail), findsNothing);
    expect(inList('Luka Ilić'), findsOneWidget);
  });

  testWidgets('Enter on a focused card opens its detail', (tester) async {
    await pumpApp(tester);

    // Fokus je na InkWell-u kartice, kao posle Tab-a.
    Focus.of(tester.element(inList('Teodora Đorđević'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(inDetail('Teodora Đorđević'), findsOneWidget);
    expect(inDetail(teodora), findsOneWidget);
  });

  // Redosled kartica zavisi od današnjeg datuma, pa se ime izabranog čita iz Bloca.
  String selectedName(WidgetTester tester) {
    final state = tester.element(find.byType(QueueList)).read<LessonQueueBloc>().state as LessonQueueLoaded;
    return state.selected!.lesson.studentName;
  }

  Color cardBorderColor(WidgetTester tester, String name) {
    final card = tester.widget<Material>(find.ancestor(of: inList(name), matching: find.byType(Material)).first);
    return (card.shape! as RoundedRectangleBorder).side.color;
  }

  testWidgets('right after loading the selected card has the focus ring', (tester) async {
    await pumpApp(tester);

    expect(cardBorderColor(tester, selectedName(tester)), AppColors.ring);
  });

  testWidgets('Enter opens the selected lesson without Tab, and Esc goes back to the list', (tester) async {
    await pumpApp(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final name = selectedName(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(QueueList), findsNothing);
    expect(inDetail(name), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LessonDetail), findsNothing);
    expect(cardBorderColor(tester, name), AppColors.ring);
  });

  testWidgets('the selection stays when the window widens and narrows', (tester) async {
    await pumpApp(tester);

    // Otvoren u uskom, vidi se i u širokom.
    await tapAndSettle(tester, inList('Luka Ilić'));
    await resize(tester, useDesktopSize);
    expect(find.byType(QueueTable), findsOneWidget);
    expect(inDetail('Luka Ilić'), findsOneWidget);

    // Izabran u širokom, istaknut u uskom, pa opet u detalju širokog.
    await tapAndSettle(tester, inTable('Teodora Đorđević'));
    await resize(tester, useNarrowSize);
    expect(find.byType(LessonDetail), findsNothing);
    final card = tester.widget<Material>(
      find.ancestor(of: inList('Teodora Đorđević'), matching: find.byType(Material)).first,
    );
    expect(card.color, Theme.of(tester.element(find.byType(QueueList))).colorScheme.primaryContainer);

    await resize(tester, useDesktopSize);
    expect(inDetail('Teodora Đorđević'), findsOneWidget);
  });

  testWidgets('Potvrdi in the narrow detail goes back to the list without the other requests for that slot', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapAndSettle(tester, inList('Ana Marković'));

    await tapAndSettle(tester, find.text('Potvrdi'));

    expect(find.byType(LessonDetail), findsNothing);
    expect(inList('Ana Marković'), findsNothing);
    expect(inList('Nikola Petrović'), findsNothing);
    expect(inList('Marija Stojanović'), findsNothing);
    expect(inList('Luka Ilić'), findsOneWidget);
  });
}
