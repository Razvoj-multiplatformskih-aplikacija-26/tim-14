import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:domain/domain.dart';
import 'package:use_cases/use_cases.dart';

import '../action_notice.dart';
import 'lesson_queue_event.dart';
import 'lesson_queue_state.dart';

// Ekran „Časovi“. Podatke ne traži, nego ih sluša: sve što se promeni u LessonFeed stigne samo na ekran.
class LessonQueueBloc extends Bloc<LessonQueueEvent, LessonQueueState> {
  LessonQueueBloc(this._feed, this._me, this._confirm, this._reject, this._held, this._noShow)
    : super(const LessonQueueInitial()) {
    on<QueueRequested>(_onRequested);
    on<QueueRetried>(_onRetried);
    on<QueueRefreshed>(_onRefreshed);
    on<TabChanged>(_onTabChanged);
    on<RowSelected>(_onRowSelected);
    on<SelectionMoved>(_onSelectionMoved);
    on<ConfirmPressed>(_onConfirmPressed);
    on<RejectPressed>(_onRejectPressed);
    on<HeldPressed>(_onHeldPressed);
    on<NoShowPressed>(_onNoShowPressed);
    on<RefusalDismissed>(_onRefusalDismissed);
  }

  final LessonFeed _feed;
  final User _me;
  final ConfirmLesson _confirm;
  final RejectLesson _reject;
  final RecordHeld _held;
  final RecordNoShow _noShow;

  Timer? _timer;

  // Dok se jedna akcija čuva, ostali pritisci se ignorišu.
  bool _acting = false;

  // Dok jedno osvežavanje traje, drugo se ne pokreće.
  bool _refreshing = false;

  // Akcija se završila usred osvežavanja. Ono možda nosi listu od pre akcije, pa posle njega ide još jedno.
  bool _refreshAgain = false;

  // ----- Podaci -----

  Future<void> _onRequested(QueueRequested event, Emitter<LessonQueueState> emit) async {
    emit(const LessonQueueLoading());
    _timer = Timer.periodic(syncEvery, (_) => add(QueueRefreshed()));
    add(QueueRefreshed());
    // Sluša dok se Bloc ne zatvori: svaka promena u podacima stiže ovde.
    await emit.onEach(_feed.watch(_me.id), onData: (snapshot) => _showSnapshot(snapshot, emit));
  }

  void _showSnapshot(LessonSnapshot? snapshot, Emitter<LessonQueueState> emit) {
    // Lista na ovom računaru još nije preuzeta, pa nema šta da se prikaže.
    if (snapshot == null) return;

    final current = state;
    if (current is LessonQueueLoaded) {
      emit(_keepSelection(current, snapshot));
      return;
    }
    final first = LessonQueueLoaded(
      snapshot,
      tab: QueueTab.pending,
      // Bez mreže greška osvežavanja može da stigne pre sačuvane liste, pa je ovde prenosimo.
      refreshFailure: current is LessonQueueFailure ? current.failure : null,
    );
    emit(first.select(_firstVisible(first)));
  }

  Future<void> _onRefreshed(QueueRefreshed event, Emitter<LessonQueueState> emit) async {
    if (_refreshing) return;
    _refreshing = true;
    RepositoryFailure? failure;
    try {
      await _feed.refresh(_me.id);
    } on RepositoryException catch (e) {
      failure = e.failure;
    } finally {
      _refreshing = false;
    }

    final current = state;
    if (current is LessonQueueLoaded) {
      // Lista ostaje i kad osvežavanje ne uspe. Samo pamtimo zašto.
      emit(current.withRefreshFailure(failure));
    } else if (failure != null) {
      emit(LessonQueueFailure(failure));
    } else {
      // Uspelo je, a lista stiže kroz _showSnapshot.
      emit(const LessonQueueLoading());
    }

    if (_refreshAgain) {
      _refreshAgain = false;
      add(QueueRefreshed());
    }
  }

  void _onRetried(QueueRetried event, Emitter<LessonQueueState> emit) {
    emit(const LessonQueueLoading());
    add(QueueRefreshed());
  }

  // Stanje se ovde ne menja: feed posle brisanja pošalje novu listu, bez te poruke.
  Future<void> _onRefusalDismissed(RefusalDismissed event, Emitter<LessonQueueState> emit) =>
      _feed.dismissRefusal(event.key);

  // ----- Izbor -----

  void _onTabChanged(TabChanged event, Emitter<LessonQueueState> emit) {
    final current = state;
    if (current is! LessonQueueLoaded) return;
    final next = current.select(null, tab: event.tab);
    emit(next.select(_firstVisible(next)));
  }

  void _onRowSelected(RowSelected event, Emitter<LessonQueueState> emit) {
    final current = state;
    if (current is! LessonQueueLoaded) return;
    emit(current.select(event.id));
  }

  // Na prvom i poslednjem redu izbor ostaje gde je.
  void _onSelectionMoved(SelectionMoved event, Emitter<LessonQueueState> emit) {
    final current = state;
    if (current is! LessonQueueLoaded) return;
    final visible = current.visibleRows;
    if (visible.isEmpty) return;
    final index = visible.indexWhere((row) => row.lesson.id == current.selectedId);
    final next = (index + event.delta).clamp(0, visible.length - 1);
    emit(current.select(visible[next].lesson.id));
  }

  LessonId? _firstVisible(LessonQueueLoaded loaded) => loaded.visibleRows.firstOrNull?.lesson.id;

  // Novi podaci, isti tab. Izbor ostaje ako je red i dalje u ovom tabu. Ako nije, biramo red koji je sad
  // na njegovom mestu, pa posle P izbor stoji na sledećem zahtevu.
  LessonQueueLoaded _keepSelection(LessonQueueLoaded current, LessonSnapshot snapshot) {
    final next = LessonQueueLoaded(
      snapshot,
      tab: current.tab,
      selectedId: current.selectedId,
      refreshFailure: current.refreshFailure,
    );
    final visible = next.visibleRows;
    if (visible.any((row) => row.lesson.id == current.selectedId)) return next;
    if (visible.isEmpty) return next.select(null);

    final index = current.visibleRows.indexWhere((row) => row.lesson.id == current.selectedId);
    return next.select(visible[index.clamp(0, visible.length - 1)].lesson.id);
  }

  // ----- Akcije -----

  Future<void> _onConfirmPressed(ConfirmPressed event, Emitter<LessonQueueState> emit) =>
      _act(QueueAction.confirm, emit, _confirm.call);

  Future<void> _onRejectPressed(RejectPressed event, Emitter<LessonQueueState> emit) =>
      _act(QueueAction.reject, emit, _reject.call);

  // Dok je profesor kucao belešku, osvežavanje je možda pomerilo izbor, jer je čas na primer otkazan.
  // Beleška ne sme da završi na drugom času, pa tada ništa ne čuvamo, nego kažemo zašto.
  Future<void> _onHeldPressed(HeldPressed event, Emitter<LessonQueueState> emit) async {
    final current = state;
    if (current is LessonQueueLoaded && current.selectedId != event.lessonId) {
      _showNotice(const ActionRejected(LessonChanged()), emit);
      return;
    }
    await _act(QueueAction.held, emit, (lesson) => _held(lesson, note: event.note));
  }

  Future<void> _onNoShowPressed(NoShowPressed event, Emitter<LessonQueueState> emit) =>
      _act(QueueAction.noShow, emit, _noShow.call);

  // Zajedničko za sve četiri akcije. `run` je use case. Promenjen čas stiže na ekran kroz _showSnapshot.
  Future<void> _act(
    QueueAction action,
    Emitter<LessonQueueState> emit,
    Future<Result<Object>> Function(Lesson) run,
  ) async {
    final current = state;
    if (_acting || current is! LessonQueueLoaded) return;
    final row = current.selected;
    if (row == null || !row.actions.contains(action)) return;

    _acting = true;
    // Prvo obrišemo staru poruku. Inače bi ista greška drugi put dala jednako stanje,
    // Bloc bi ga odbacio i SnackBar se ne bi pokazao.
    emit(current.withNotice(null));
    try {
      final result = await run(row.lesson);
      // Pravilo je odbilo akciju, jer je lista na ekranu možda zastarela: kažemo zašto, pa osvežimo.
      final error = result.errorOrNull;
      if (error != null) _showNotice(ActionRejected(error), emit);
      _refreshAfterAction();
    } on RepositoryException catch (e) {
      // Veza je pukla usred akcije. Lista ostaje, a greška ide u SnackBar.
      _showNotice(ActionFailed(e.failure), emit);
    } finally {
      _acting = false;
    }
  }

  // Čitamo najnovije stanje, jer je profesor možda u međuvremenu pomerio izbor.
  void _showNotice(ActionNotice notice, Emitter<LessonQueueState> emit) {
    final latest = state;
    if (latest is LessonQueueLoaded) emit(latest.withNotice(notice));
  }

  // Osvežavanje ne čekamo: kad server visi, dugmad bi bila blokirana i do 20 sekundi.
  void _refreshAfterAction() {
    if (_refreshing) {
      _refreshAgain = true;
    } else if (!isClosed) {
      add(QueueRefreshed());
    }
  }

  // Prvo tajmer, da posle odjave više ništa ne pokrene.
  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
