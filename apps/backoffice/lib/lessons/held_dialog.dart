import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../text/domain_errors.dart';

// Dugme „Označi kao održan“ i taster H zovu ovo. Dijalog samo skuplja belešku,
// a odluku šalje kao događaj Blocu, isto kao „Odbij uz razlog“ kod verifikacije.
Future<void> markHeld(BuildContext context) async {
  // Bloc uzimamo pre await-a. Posle zatvaranja dijaloga context možda više nije na ekranu.
  final bloc = context.read<LessonQueueBloc>();
  final state = bloc.state;
  if (state is! LessonQueueLoaded) return;
  // H može da se pritisne i na času koji nema ovo dugme, na primer na zahtevu na čekanju.
  final row = state.selected;
  if (row == null || !row.actions.contains(QueueAction.held)) return;
  final lesson = row.lesson;

  // Čas još nije počeo, pa beleška ne bi mogla da se sačuva. Ne pitamo za nju, a Bloc javlja zašto.
  if (!hasStarted(lesson, now: DateTime.now())) {
    bloc.add(HeldPressed(lesson.id));
    return;
  }

  final note = await showDialog<LessonNote>(
    context: context,
    builder: (context) => _HeldDialog(studentName: lesson.studentName),
  );
  // null znači da je profesor kliknuo Odustani ili zatvorio dijalog. Prazno polje nije null, nego prazna beleška.
  if (note == null) return;
  bloc.add(HeldPressed(lesson.id, note: note.isEmpty ? null : note));
}

class _HeldDialog extends StatefulWidget {
  const _HeldDialog({required this.studentName});

  final String studentName;

  @override
  State<_HeldDialog> createState() => _HeldDialogState();
}

class _HeldDialogState extends State<_HeldDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Predugačka beleška ostavlja dijalog otvoren, a greška već piše ispod polja.
  void _save() {
    final parsed = LessonNote.parse(_controller.text);
    if (parsed is Success<LessonNote>) Navigator.of(context).pop(parsed.value);
  }

  @override
  Widget build(BuildContext context) {
    final error = LessonNote.parse(_controller.text).errorOrNull;
    return AlertDialog(
      title: Text('Označi kao održan: ${widget.studentName}'),
      content: SizedBox(
        width: 400,
        child: TextField(
          controller: _controller,
          autofocus: true,
          minLines: 3,
          maxLines: 5,
          // Polje sa više redova bi na Enter prešlo u novi red. Ovako Enter čuva, pa su za čas bez beleške dovoljni H i Enter.
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          onEditingComplete: _save,
          // Svako slovo ponovo crta dijalog, pa se greška i dugme menjaju dok se kuca.
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Šta ste prešli na času?',
            helperText: 'Nije obavezno.',
            errorText: error?.message,
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Odustani')),
        FilledButton(onPressed: error == null ? _save : null, child: const Text('Sačuvaj')),
      ],
    );
  }
}
