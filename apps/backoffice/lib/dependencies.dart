import 'package:use_cases/use_cases.dart';

import 'data/demo_data.dart';
import 'data/fail_switch.dart';
import 'data/fake_lesson_repository.dart';
import 'data/fake_session_repository.dart';
import 'data/fake_verification_repository.dart';

// Svi repozitorijumi aplikacije na jednom mestu, kao @Configuration u Springu.
// Ekrani i Blocovi vide samo portove (LessonRepository, …), pa ne znaju da li ispod radi server ili lažni podaci.
// Za pravi server ih pravi serverDependencies, posebno za desktop i posebno za pregledač.
final class BackofficeDependencies {
  BackofficeDependencies({
    required this.lessons,
    required this.feed,
    required this.verifications,
    required this.sessions,
    this.failSwitch,
  });

  // Demo bez servera i testovi ekrana. Sva tri lažna repozitorijuma dele isti FailSwitch.
  factory BackofficeDependencies.fake(DateTime now, {Duration delay = const Duration(milliseconds: 800)}) {
    // „Simuliraj grešku“ se ponaša kao ugašen server.
    final failSwitch = FailSwitch()..failure = RepositoryFailure.unreachable;
    // Za prazan ekran na odbrani ovo se zameni sa const EmptyLessonRepository().
    final lessons = FakeLessonRepository(demoLessons(now), failSwitch, delay: delay);
    return BackofficeDependencies(
      lessons: lessons,
      feed: OnlineLessonFeed(lessons, const SystemClock()),
      verifications: FakeVerificationRepository(demoProfessors(now), failSwitch, delay: delay),
      sessions: FakeSessionRepository(failSwitch, delay: delay ~/ 2),
      failSwitch: failSwitch,
    );
  }

  // Dugmad pišu kroz lessons, a ekran „Časovi“ čita iz feed.
  final LessonRepository lessons;
  final LessonFeed feed;
  final VerificationRepository verifications;
  final SessionRepository sessions;

  // Postoji samo uz lažne podatke. Po njemu meni zna da li da ponudi „Simuliraj grešku“.
  final FailSwitch? failSwitch;
}
