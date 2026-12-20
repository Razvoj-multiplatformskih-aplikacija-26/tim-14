import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/data/fail_switch.dart';
import 'package:backoffice/data/fake_lesson_repository.dart';
import 'package:backoffice/lessons/lesson_detail.dart';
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
  late FakeLessonRepository lessons;

  // Stefan (c-06) i Mina (c-09) imaju potvrđene časove koji su već počeli. Minin je raniji, pa je prvi u tabu.
  setUp(() {
    final now = DateTime.now();
    lessons = FakeLessonRepository(
      [
        for (final lesson in demoLessons(now))
          lesson.id == const LessonId('c-09') ? lesson.copyWith(status: Confirmed(at: lesson.createdAt)) : lesson,
      ],
      FailSwitch(),
      delay: Duration.zero,
    );
  });

  Finder inTable(String text) => find.descendant(of: find.byType(QueueTable), matching: find.text(text));
  Finder inDetail(String text) => find.descendant(of: find.byType(LessonDetail), matching: find.text(text));
  Future<LessonStatus> statusOf(String id) async => (await lessons.find(LessonId(id)))!.status;

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> pressAndSettle(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  // Tab Potvrđeni, izabran je Stefan.
  Future<void> openOnStefan(WidgetTester tester) async {
    useDesktopSize(tester);
    await pumpBackoffice(tester, fakeDependencies(lessons: lessons));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Potvrđeni'));
    await tapAndSettle(tester, inTable('Stefan Popović'));
  }

  Future<void> openDialog(WidgetTester tester) async {
    await openOnStefan(tester);
    await tapAndSettle(tester, find.text('Označi kao održan'));
    expect(find.text('Označi kao održan: Stefan Popović'), findsOneWidget);
  }

  testWidgets('the note typed in the dialog is later shown in the detail', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), '  Razlomci i procenti  ');
    await tapAndSettle(tester, find.text('Sačuvaj'));

    expect(find.byType(AlertDialog), findsNothing);
    expect(inTable('Stefan Popović'), findsNothing);
    await tapAndSettle(tester, find.text('Održani'));
    await tapAndSettle(tester, inTable('Stefan Popović'));
    expect(inDetail('BELEŠKA'), findsOneWidget);
    expect(inDetail('Razlomci i procenti'), findsOneWidget);
    expect(await statusOf('c-09'), isA<Confirmed>());
  });

  // „Bez beleške“ je null, a ne prazna beleška: na tome server razlikuje istu nameru od druge beleške.
  testWidgets('an empty field saves the lesson without a note', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), '   ');
    await tapAndSettle(tester, find.text('Sačuvaj'));

    expect((await statusOf('c-06') as Held).note, isNull);
    await tapAndSettle(tester, find.text('Održani'));
    await tapAndSettle(tester, inTable('Stefan Popović'));
    expect(inDetail('BELEŠKA'), findsNothing);
  });

  testWidgets('Enter saves the note too', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), 'Razlomci');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect((await statusOf('c-06') as Held).note?.text, 'Razlomci');
  });

  testWidgets('Odustani changes nothing, and the arrows still move the selection', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), 'Razlomci');
    await tapAndSettle(tester, find.text('Odustani'));

    expect(await statusOf('c-06'), isA<Confirmed>());
    expect(inDetail('Stefan Popović'), findsOneWidget);
    await pressAndSettle(tester, LogicalKeyboardKey.arrowUp);
    expect(inDetail('Mina Kostić'), findsOneWidget);
  });

  testWidgets('a note that is too long shows the Serbian error and cannot be saved', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField), 'a' * 501);
    await tester.pump();

    expect(find.text(const NoteTooLong(501, max: LessonNote.maxLength).message), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Sačuvaj')).onPressed, isNull);
    // Ni Enter ne prolazi. Dijalog ostaje otvoren, pa tekst nije izgubljen.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(await statusOf('c-06'), isA<Confirmed>());

    await tester.enterText(find.byType(TextField), 'a' * 500);
    await tester.pump();
    await tapAndSettle(tester, find.text('Sačuvaj'));
    expect(await statusOf('c-06'), isA<Held>());
  });

  testWidgets('the letters typed in the dialog do not reach the shortcuts of the page', (tester) async {
    await openDialog(tester);

    for (final key in [
      LogicalKeyboardKey.keyN,
      LogicalKeyboardKey.keyH,
      LogicalKeyboardKey.keyP,
      LogicalKeyboardKey.keyO,
    ]) {
      await pressAndSettle(tester, key);
    }

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(await statusOf('c-06'), isA<Confirmed>());
  });

  // Dok Milica kuca, Stefan otkaže čas, a osvežavanje na 15 sekundi izabere Minin.
  testWidgets('when the student cancels meanwhile, the note does not land on another lesson', (tester) async {
    await openDialog(tester);
    final stefan = (await lessons.find(const LessonId('c-06')))!;
    final cancelled = stefan.copyWith(
      status: Cancelled(by: stefan.studentId, at: DateTime.now().toUtc()),
    );
    await lessons.save(cancelled, from: stefan.status);
    await tester.pump(syncEvery);
    await tester.pumpAndSettle();
    final state = tester.element(find.byType(QueueTable)).read<LessonQueueBloc>().state as LessonQueueLoaded;
    expect(state.selected, isNotNull);
    expect(state.selectedId, isNot(stefan.id));

    await tester.enterText(find.byType(TextField), 'Razlomci');
    await tapAndSettle(tester, find.text('Sačuvaj'));

    expect(find.text(const LessonChanged().message), findsOneWidget);
    expect(await statusOf('c-06'), isA<Cancelled>());
    expect(await statusOf('c-09'), isA<Confirmed>());
  });

  testWidgets('H does not open the dialog on a pending request or on a lesson that is already held', (tester) async {
    useDesktopSize(tester);
    await pumpBackoffice(tester, fakeDependencies(lessons: lessons));
    await tester.pumpAndSettle();

    for (final tab in ['Na čekanju', 'Održani']) {
      await tapAndSettle(tester, find.text(tab).first);
      await pressAndSettle(tester, LogicalKeyboardKey.keyH);

      expect(find.byType(AlertDialog), findsNothing, reason: tab);
    }
  });

  testWidgets('works from the detail in a narrow window', (tester) async {
    useNarrowSize(tester);
    await pumpBackoffice(tester, fakeDependencies(lessons: lessons));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Potvrđeni'));
    await tapAndSettle(tester, find.text('Stefan Popović'));
    await tapAndSettle(tester, find.text('Označi kao održan'));

    await tester.enterText(find.byType(TextField), 'Razlomci');
    await tapAndSettle(tester, find.text('Sačuvaj'));

    // Čas je izašao iz taba, pa se detalj zatvara i vraća se lista.
    expect(find.byType(LessonDetail), findsNothing);
    expect((await statusOf('c-06') as Held).note?.text, 'Razlomci');
  });
}
