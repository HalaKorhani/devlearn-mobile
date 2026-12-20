import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/routes.dart';

/// The CV / Interviews switch at the top of the Career tab.
class CareerSwitcher extends StatelessWidget implements PreferredSizeWidget {
  const CareerSwitcher(this.current, {super.key});

  /// [Routes.cv] or [Routes.interview].
  final String current;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: Routes.cv, label: Text('CV'), icon: Icon(Icons.description_outlined)),
              ButtonSegment(value: Routes.interview, label: Text('Interviews'), icon: Icon(Icons.mic_none)),
            ],
            selected: {current},
            onSelectionChanged: (s) {
              if (s.first != current) context.go(s.first);
            },
          ),
        ),
      );
}
