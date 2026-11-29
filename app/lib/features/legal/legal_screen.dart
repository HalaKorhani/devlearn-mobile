import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/widgets/async_view.dart';

const legalTitles = {'terms': 'Terms of Use', 'privacy': 'Privacy Policy', 'cookies': 'Cookie Policy'};

/// The website's Terms, Privacy and Cookie texts (assets/legal/legal.json, copied from its src/features/legal).
class LegalScreen extends StatefulWidget {
  const LegalScreen({super.key, required this.slug});

  final String slug;

  @override
  State<LegalScreen> createState() => _LegalScreenState();
}

class _LegalScreenState extends State<LegalScreen> {
  late final Future<Map<String, dynamic>> _text =
      rootBundle.loadString('assets/legal/legal.json').then((s) => jsonDecode(s) as Map<String, dynamic>);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(legalTitles[widget.slug] ?? 'Legal')),
      body: FutureBuilder(
        future: _text,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('This text could not be opened.'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final all = snapshot.data!;
          final doc = (all['documents'] as List)
              .cast<Map<String, dynamic>>()
              .where((d) => d['slug'] == widget.slug)
              .firstOrNull;
          if (doc == null) return const Center(child: Text('This text could not be opened.'));
          Widget gap(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 10), child: child);
          return SelectionArea(
            child: PageList(
              children: [
                Text('Last updated ${all['updated']}', style: theme.textTheme.bodySmall),
                if (all['draft'] == true)
                  gap(const Text('Draft. This text is a plain-language starting point and is being reviewed. It may '
                      'change before launch.')),
                gap(Text('${doc['intro']}')),
                for (final section in (doc['sections'] as List).cast<Map<String, dynamic>>()) ...[
                  SectionTitle('${section['heading']}'),
                  for (final p in section['paragraphs'] as List? ?? const []) gap(Text('$p')),
                  for (final b in section['bullets'] as List? ?? const [])
                    gap(Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [const Text('•  '), Expanded(child: Text('$b'))],
                    )),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
