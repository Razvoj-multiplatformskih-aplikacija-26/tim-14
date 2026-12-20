import 'package:domain/domain.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  final statuses = <LessonStatus>[
    const Pending(),
    Confirmed(at: now),
    Rejected(cause: RejectionCause.byProfessor, at: now),
    Cancelled(by: student.id, at: now),
    Held(at: now),
    NoShow(at: now),
  ];
  final allowed = {
    (Pending, Confirmed),
    (Pending, Rejected),
    (Pending, Cancelled),
    (Confirmed, Cancelled),
    (Confirmed, Held),
    (Confirmed, NoShow),
  };

  group('canTransitionTo', () {
    for (final from in statuses) {
      for (final to in statuses) {
        final expected = allowed.contains((from.runtimeType, to.runtimeType));
        test('${from.runtimeType} -> ${to.runtimeType} is ${expected ? 'allowed' : 'refused'}', () {
          expect(from.canTransitionTo(to), expected);
        });
      }
    }
  });

  test('only pending and confirmed lessons are still open', () {
    expect(
      [
        for (final status in statuses)
          if (!status.isFinal) status.runtimeType,
      ],
      [Pending, Confirmed],
    );
  });

  group('sameIntent', () {
    final later = now.add(const Duration(hours: 1));
    final fractions = LessonNote.parse('Razlomci').valueOrNull!;
    final integrals = LessonNote.parse('Integrali').valueOrNull!;
    final held = Held(at: now, note: fractions);

    test('held with the same note, or without a new note, is the same', () {
      expect(sameIntent(held, Held(at: later, note: fractions)), isTrue);
      expect(sameIntent(held, Held(at: later)), isTrue);
    });

    test('held with another note is a conflict, so no note disappears silently', () {
      expect(sameIntent(held, Held(at: later, note: integrals)), isFalse);
      expect(sameIntent(Held(at: now), Held(at: later, note: integrals)), isFalse);
    });

    test('a repeated no-show or rejection is the same', () {
      expect(sameIntent(NoShow(at: now), NoShow(at: later)), isTrue);
      expect(
        sameIntent(
          Rejected(cause: RejectionCause.byProfessor, at: now),
          Rejected(cause: RejectionCause.byProfessor, at: later),
        ),
        isTrue,
      );
    });

    test('held and no-show are a conflict', () {
      expect(sameIntent(held, NoShow(at: later)), isFalse);
      expect(sameIntent(NoShow(at: now), Held(at: later)), isFalse);
    });
  });
}
