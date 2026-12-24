import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// White text on plum, a little softer for second lines (still above 4.5:1).
const onPlumSoft = Color(0xFFF3DDEA);

/// A title bar that runs into a [PlumHeader] below it. The same plum is used in light and dark mode.
AppBar plumAppBar(BuildContext context, {Widget? title, Widget? leading, List<Widget>? actions}) => AppBar(
      title: title,
      leading: leading,
      actions: actions,
      backgroundColor: AppColors.plum,
      foregroundColor: Colors.white,
      titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white),
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
    );

/// The full-width plum block at the top of a page.
class PlumHeader extends StatelessWidget {
  const PlumHeader({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: AppColors.plum,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: SizedBox(width: double.infinity, child: _onPlum(context, child)),
            ),
          ),
        ),
      );
}

/// The one highlighted card of a page: what to do or look at first.
class PlumCard extends StatelessWidget {
  const PlumCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(18)});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.plum,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.plum, AppColors.violet],
            ),
          ),
          child: InkWell(onTap: onTap, child: Padding(padding: padding, child: _onPlum(context, child))),
        ),
      );
}

Widget _onPlum(BuildContext context, Widget child) => DefaultTextStyle.merge(
      style: const TextStyle(color: Colors.white),
      child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child),
    );

/// A progress bar that shows up on plum.
class PlumProgress extends StatelessWidget {
  const PlumProgress(this.value, {super.key});

  final double value;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: value,
        minHeight: 8,
        borderRadius: BorderRadius.circular(4),
        color: Colors.white,
        backgroundColor: Colors.white.withValues(alpha: 0.25),
      );
}

/// Buttons that stay in reach at the bottom of a page.
class BottomActions extends StatelessWidget {
  const BottomActions({super.key, required this.children, this.color});

  final List<Widget> children;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// An empty page that says what belongs here and offers the way to start.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text, required this.actions});

  final IconData icon;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
          ],
        ),
      );
}
