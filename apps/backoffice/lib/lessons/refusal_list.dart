import 'package:blocs/blocs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ui/ui.dart';
import 'package:use_cases/use_cases.dart';

import '../text/refusals.dart';

// Izmene koje je server odbio. Vide se u svakom tabu, dok profesor za svaku ne pritisne „U redu“.
class RefusalList extends StatelessWidget {
  const RefusalList({super.key, required this.state});

  final LessonQueueLoaded state;

  @override
  Widget build(BuildContext context) {
    // Kad ih je mnogo, skroluju se, da tabela ispod ne ostane bez mesta.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 200),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.px8,
          children: [
            for (final refusal in state.snapshot.refusals) _RefusalBox(refusal: refusal, text: _textOf(refusal)),
          ],
        ),
      ),
    );
  }

  String _textOf(RefusedChange refusal) {
    final lesson = state.snapshot.lessons.where((lesson) => lesson.id == refusal.lessonId).firstOrNull;
    return refusalText(refusal, lesson: lesson);
  }
}

class _RefusalBox extends StatelessWidget {
  const _RefusalBox({required this.refusal, required this.text});

  final RefusedChange refusal;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.lg)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.px12),
        child: Row(
          spacing: AppSpacing.px12,
          children: [
            Expanded(
              child: Text(text, style: AppTextStyles.bodySm.copyWith(color: colors.onErrorContainer)),
            ),
            OutlinedButton(
              onPressed: () => context.read<LessonQueueBloc>().add(RefusalDismissed(refusal.key)),
              child: const Text('U redu'),
            ),
          ],
        ),
      ),
    );
  }
}
