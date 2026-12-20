import 'package:domain/domain.dart';
import 'package:equatable/equatable.dart';
import 'package:use_cases/use_cases.dart';

import '../action_notice.dart';

// Na čekanju, Potvrđeni, Održani, Arhiva.
enum QueueTab { pending, confirmed, held, archive }

enum QueueAction { confirm, reject, held, noShow }

// Jedan red u redu zahteva.
class QueueRow extends Equatable {
  const QueueRow(this.lesson, {this.waiting = false});

  final Lesson lesson;

  // Izmena ovog časa je sačuvana na ovom računaru, a server za nju još ne zna.
  final bool waiting;

  // Dugmad koja red nudi. Zavise samo od statusa: da li je čas već počeo proverava domen tek kad se dugme pritisne.
  List<QueueAction> get actions => switch (lesson.status) {
    Pending() => const [QueueAction.confirm, QueueAction.reject],
    Confirmed() => const [QueueAction.held, QueueAction.noShow],
    _ => const [],
  };

  QueueTab get tab => switch (lesson.status) {
    Pending() => QueueTab.pending,
    Confirmed() => QueueTab.confirmed,
    Held() => QueueTab.held,
    Rejected() || Cancelled() || NoShow() => QueueTab.archive,
  };

  @override
  List<Object?> get props => [lesson, waiting];
}

sealed class LessonQueueState extends Equatable {
  const LessonQueueState();

  // Poslednje osvežavanje nije uspelo, sa listom na ekranu ili bez nje.
  bool get refreshFailed => false;

  @override
  List<Object?> get props => [];
}

class LessonQueueInitial extends LessonQueueState {
  const LessonQueueInitial();
}

class LessonQueueLoading extends LessonQueueState {
  const LessonQueueLoading();
}

// Osvežavanje nije uspelo, a nema ni ranije sačuvane liste. Nosi samo vrstu greške, a tekst za ekran pravi aplikacija.
class LessonQueueFailure extends LessonQueueState {
  const LessonQueueFailure(this.failure);

  final RepositoryFailure failure;

  @override
  bool get refreshFailed => true;

  @override
  List<Object?> get props => [failure];
}

// Lista je na ekranu. Može da bude i prazna, i može da bude stara, ako poslednje osvežavanje nije uspelo.
class LessonQueueLoaded extends LessonQueueState {
  const LessonQueueLoaded(this.snapshot, {required this.tab, this.selectedId, this.refreshFailure, this.notice});

  // Poslednje što je stiglo iz LessonFeed: svi časovi iz svih tabova i kada su preuzeti.
  final LessonSnapshot snapshot;
  final QueueTab tab;

  // Izabrani red. Drži ga Bloc, pa ostaje izabran i kad se tabela pretvori u listu.
  final LessonId? selectedId;

  // Zašto poslednje osvežavanje nije uspelo. null: uspelo je.
  final RepositoryFailure? refreshFailure;

  @override
  bool get refreshFailed => refreshFailure != null;

  // Ishod poslednje akcije koji ekran prikaže kao SnackBar: odbijeno pravilo ili greška veze.
  final ActionNotice? notice;

  List<QueueRow> get rows => [
    for (final lesson in snapshot.lessons) QueueRow(lesson, waiting: snapshot.waiting.contains(lesson.id)),
  ];

  List<QueueRow> get visibleRows => rows.where((row) => row.tab == tab).toList();

  QueueRow? get selected => rows.where((row) => row.lesson.id == selectedId).firstOrNull;

  // Kopije sa jednom izmenom. Bez notice, inače bi se isti SnackBar pokazao ponovo.

  LessonQueueLoaded select(LessonId? id, {QueueTab? tab}) =>
      LessonQueueLoaded(snapshot, tab: tab ?? this.tab, selectedId: id, refreshFailure: refreshFailure);

  LessonQueueLoaded withRefreshFailure(RepositoryFailure? failure) =>
      LessonQueueLoaded(snapshot, tab: tab, selectedId: selectedId, refreshFailure: failure);

  LessonQueueLoaded withNotice(ActionNotice? notice) =>
      LessonQueueLoaded(snapshot, tab: tab, selectedId: selectedId, refreshFailure: refreshFailure, notice: notice);

  @override
  List<Object?> get props => [
    snapshot.lessons,
    snapshot.refreshedAt,
    snapshot.waiting,
    snapshot.refusals,
    tab,
    selectedId,
    refreshFailure,
    notice,
  ];
}
