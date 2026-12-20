import 'package:blocs/blocs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ui/ui.dart';

import '../text/connection.dart';

// Uvek vidljiva, pa profesor zna da li gleda novu ili staru listu. Tekst pravi connectionText, ovde se samo crta.
class ConnectionLine extends StatelessWidget {
  const ConnectionLine({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LessonQueueBloc, LessonQueueState>(
      builder: (context, state) {
        final failed = switch (state) {
          LessonQueueInitial() || LessonQueueLoading() => false,
          LessonQueueFailure() => true,
          LessonQueueLoaded() => state.refreshFailure != null,
        };
        final color = failed
            ? AppExtraColors.of(context).warningForeground
            : Theme.of(context).colorScheme.onSurfaceVariant;
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.px8,
          children: [
            if (failed) Icon(Icons.cloud_off_outlined, size: 16, color: color),
            // Flexible: kad nema mesta, tekst pređe u novi red umesto da izađe iz prozora.
            Flexible(
              child: Text(
                connectionText(state, now: DateTime.now()),
                textAlign: TextAlign.end,
                style: AppTextStyles.bodySm.copyWith(color: color),
              ),
            ),
          ],
        );
      },
    );
  }
}
