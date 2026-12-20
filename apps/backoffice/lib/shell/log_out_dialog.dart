import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../text/session.dart';

// Odjava iz menija. Profesora prvo pitamo ako neka izmena još nije poslata ili nema veze sa serverom.
Future<void> logOut(BuildContext context, User user) async {
  // Bloc uzimamo pre await-a. Posle zatvaranja dijaloga context možda više nije na ekranu.
  final session = context.read<SessionBloc>();
  // LessonQueueBloc postoji samo za profesora, pa ga za administratora ne smemo ni tražiti.
  final warning = user.role == Role.professor ? logOutWarning(context.read<LessonQueueBloc>().state) : null;

  if (warning != null) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _LogOutDialog(warning: warning),
    );
    // false: Odustani. null: dijalog je zatvoren bez odgovora.
    if (confirmed != true) return;
  }
  // Ruter sluša SessionBloc, pa sam prelazi na prijavu. Blocovi ovog korisnika se tada zatvore.
  session.add(const SessionLogOutRequested());
}

class _LogOutDialog extends StatelessWidget {
  const _LogOutDialog({required this.warning});

  final String warning;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Odjaviti se?'),
      content: SizedBox(width: 400, child: Text(warning)),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Odustani')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Odjavi se')),
      ],
    );
  }
}
