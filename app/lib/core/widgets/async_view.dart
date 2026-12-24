import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/api_exception.dart';
import 'form_widgets.dart';

/// Loading, error (with retry) and data states of one request.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.onRetry, required this.builder});

  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          message: e is ApiException ? e.message : 'Something went wrong. Please try again.',
          onRetry: onRetry,
        ),
        data: builder,
      );
}

/// A pull-to-refresh list that stays readable on tablets.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.onRefresh, this.controller, this.header});

  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;

  /// Runs edge to edge above [children], and scrolls with them.
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final top = header == null ? 0 : 1;
    final list = ListView.builder(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: header == null ? 16 : 0, bottom: 16),
      itemCount: children.length + top,
      itemBuilder: (context, i) => i < top
          ? Padding(padding: const EdgeInsets.only(bottom: 16), child: header)
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: SizedBox(width: double.infinity, child: children[i - top]),
                ),
              ),
            ),
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 12),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      );
}
