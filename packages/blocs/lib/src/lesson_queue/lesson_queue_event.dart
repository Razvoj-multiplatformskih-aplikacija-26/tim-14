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

// Akcije nemaju čas, rade nad izabranim redom. Zato dugme i taster šalju isti događaj.
class ConfirmPressed extends LessonQueueEvent {}

class RejectPressed extends LessonQueueEvent {}

class HeldPressed extends LessonQueueEvent {}

class NoShowPressed extends LessonQueueEvent {}

// Profesor je pročitao zašto je izmena odbijena i kliknuo „U redu“.
class RefusalDismissed extends LessonQueueEvent {
  RefusalDismissed(this.key);

  final String key;
}
