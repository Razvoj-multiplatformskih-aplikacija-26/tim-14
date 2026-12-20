import 'package:domain/domain.dart';

import 'lesson_queue_state.dart';

sealed class LessonQueueEvent {}

// Profesor se prijavio: počinje slušanje podataka i osvežavanje na svakih 15 sekundi.
class QueueRequested extends LessonQueueEvent {}

// Profesor je kliknuo "Pokušaj ponovo" posle greške.
class QueueRetried extends LessonQueueEvent {}

// Dugme Osveži, Ctrl+R / Cmd+R, ponovni ulazak u deo, tajmer ili kraj akcije. Lista ostaje na ekranu.
class QueueRefreshed extends LessonQueueEvent {}

class TabChanged extends LessonQueueEvent {
  TabChanged(this.tab);

  final QueueTab tab;
}

// Klik na red.
class RowSelected extends LessonQueueEvent {
  RowSelected(this.id);

  final LessonId id;
}

// Strelica gore (-1) ili dole (+1).
class SelectionMoved extends LessonQueueEvent {
  SelectionMoved(this.delta);

  final int delta;
}

// Ove akcije ne nose čas, rade nad izabranim redom. Zato dugme i taster šalju isti događaj.
class ConfirmPressed extends LessonQueueEvent {}

class RejectPressed extends LessonQueueEvent {}

class NoShowPressed extends LessonQueueEvent {}

// Održan nosi i čas, jer između pritiska na dugme i ovog događaja profesor kuca belešku, a izbor može da se pomeri.
class HeldPressed extends LessonQueueEvent {
  HeldPressed(this.lessonId, {this.note});

  final LessonId lessonId;

  // null: bez beleške.
  final LessonNote? note;
}

// Profesor je pročitao zašto je izmena odbijena i kliknuo „U redu“.
class RefusalDismissed extends LessonQueueEvent {
  RefusalDismissed(this.key);

  final String key;
}
