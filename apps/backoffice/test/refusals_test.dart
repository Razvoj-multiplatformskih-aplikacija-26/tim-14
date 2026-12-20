import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/text/refusals.dart';
import 'package:domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

void main() {
  final at = DateTime.utc(2026, 12, 21, 13);
  final note = LessonNote.parse('Razlomci').valueOrNull!;
  final held = Held(at: at, note: note);
  final noShow = NoShow(at: at);
  final rejected = Rejected(cause: RejectionCause.byProfessor, at: at);

  // Stefanov čas u demo podacima počinje sat vremena pre zadatog, dakle 21. decembra u 13:00.
  final lesson = demoLessons(DateTime(2026, 12, 21, 14)).firstWhere((lesson) => lesson.id == const LessonId('c-06'));

  String textOf(LessonStatus intended, {DomainError? reason, Lesson? lesson}) => refusalText(
    RefusedChange(key: 'k', lessonId: const LessonId('c-06'), intended: intended, reason: reason),
    lesson: lesson,
  );

  test('says what was refused, why, and what is shown now', () {
    final reason = InvalidTransition(
      from: Held(at: at),
      to: noShow,
    );

    expect(
      textOf(noShow, reason: reason, lesson: lesson),
      'Server nije prihvatio izmenu „Neodržan“ (Stefan Popović, 21. dec 13:00). '
      'Čas je u međuvremenu označen kao održan. Prikazano je stanje sa servera.',
    );
  });

  test('a refused "held" also gives the note back', () {
    expect(
      textOf(
        held,
        reason: InvalidTransition(from: noShow, to: held),
        lesson: lesson,
      ),
      'Server nije prihvatio izmenu „Održan“ (Stefan Popović, 21. dec 13:00). '
      'Čas je u međuvremenu označen kao neodržan. Prikazano je stanje sa servera. Tvoja beleška: „Razlomci“',
    );
    expect(textOf(Held(at: at), lesson: lesson), isNot(contains('beleška')));
  });

  test('a refused rejection', () {
    final reason = InvalidTransition(
      from: Confirmed(at: at),
      to: rejected,
    );

    expect(
      textOf(rejected, reason: reason, lesson: lesson),
      'Server nije prihvatio izmenu „Odbijen“ (Stefan Popović, 21. dec 13:00). '
      'Zahtev je u međuvremenu potvrđen. Prikazano je stanje sa servera.',
    );
  });

  // Server je noviji od aplikacije i javio je grešku za koju ona ne zna.
  test('an unknown reason says so', () {
    expect(textOf(noShow, lesson: lesson), contains('). Razlog nije poznat ovoj verziji aplikacije. Prikazano'));
  });

  test('without the lesson, the name and the time are left out', () {
    expect(
      textOf(noShow, reason: const NotFound()),
      'Server nije prihvatio izmenu „Neodržan“. Zapis više ne postoji. Prikazano je stanje sa servera.',
    );
  });
}
