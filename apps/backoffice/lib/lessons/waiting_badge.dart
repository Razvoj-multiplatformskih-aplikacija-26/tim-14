import 'package:flutter/widgets.dart';
import 'package:ui/ui.dart';

// Stoji pored stanja časa dok izmena ne stigne na server.
class WaitingBadge extends StatelessWidget {
  const WaitingBadge({super.key});

  @override
  Widget build(BuildContext context) => const AppBadge(label: 'Čeka slanje', tone: BadgeTone.warning);
}
