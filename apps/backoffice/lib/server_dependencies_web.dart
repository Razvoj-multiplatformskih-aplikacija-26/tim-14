import 'package:api_client/api_client.dart';
import 'package:use_cases/use_cases.dart';

import 'dependencies.dart';

// Pregledač: samo uz mrežu. Sesiju nosi HttpOnly kolačić, pa token ne čuvamo nigde.
BackofficeDependencies serverDependencies(Uri baseUri) {
  final api = ApiClient(baseUri: baseUri, tokens: MemoryTokenStore());
  final lessons = HttpLessonRepository(api);
  return BackofficeDependencies(
    lessons: lessons,
    feed: OnlineLessonFeed(lessons, const SystemClock()),
    verifications: HttpVerificationRepository(api),
    sessions: HttpSessionRepository(api),
  );
}
