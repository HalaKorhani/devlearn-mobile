import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../learning/domain/models.dart';

/// Code scrolls sideways instead of wrapping, and can be copied.
class CodeView extends StatelessWidget {
  const CodeView(this.code, {super.key, this.label});

  final String code;
  final String? label;

  @override
  Widget build(BuildContext context) {
    const background = Color(0xFF2A1A31);
    const foreground = Color(0xFFF4E9F0);
    return Container(
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 12),
              Expanded(child: Text(label ?? 'code', style: const TextStyle(color: foreground, fontSize: 12))),
              IconButton(
                tooltip: 'Copy code',
                color: foreground,
                iconSize: 18,
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: code));
                  messenger.showSnackBar(const SnackBar(content: Text('Code copied')));
                },
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Text(code, style: const TextStyle(color: foreground, fontFamily: 'monospace', fontSize: 13, height: 1.5)),
          ),
        ],
      ),
    );
  }
}

/// One block of a lesson, in the same types as the website.
class BlockView extends StatelessWidget {
  const BlockView(this.block, {super.key});

  final Block block;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge?.copyWith(height: 1.6);
    final language = block.text('language');
    final title = block.text('title');

    Widget box(Color color, IconData icon, String heading, String text) => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(heading, style: theme.textTheme.titleSmall)),
              ]),
              const SizedBox(height: 6),
              Text(text, style: body),
            ],
          ),
        );

    switch (block.type) {
      case 'text':
        return Text(block.text('text'), style: body);
      case 'heading':
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(block.text('text'), style: theme.textTheme.titleLarge),
        );
      case 'code':
        final file = block.text('filename');
        return CodeView(block.text('source'), label: file.isNotEmpty ? file : language);
      case 'callout':
        final (color, icon, name) = switch (block.text('kind')) {
          'tip' => (theme.colorScheme.primary, Icons.lightbulb_outline, 'Tip'),
          'warning' => (const Color(0xFFC47A12), Icons.warning_amber, 'Warning'),
          'success' => (theme.colorScheme.success, Icons.check_circle_outline, 'Good to know'),
          'danger' => (theme.colorScheme.error, Icons.error_outline, 'Careful'),
          _ => (const Color(0xFF2F62B5), Icons.info_outline, 'Note'),
        };
        return box(color, icon, title.isEmpty ? name : title, block.text('text'));
      case 'steps':
        final items = block.data['items'] as List? ?? const [];
        return Column(
          children: [
            for (var i = 0; i < items.length; i++)
              if (items[i] is Map)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
                  title: Text('${(items[i] as Map)['title'] ?? ''}'),
                  subtitle: Text('${(items[i] as Map)['text'] ?? ''}'),
                ),
          ],
        );
      case 'scenario':
        return box(theme.colorScheme.secondary, Icons.public, title.isEmpty ? 'In real life' : title, block.text('text'));
      case 'exercise':
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title.isEmpty ? 'Exercise' : title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(block.text('text'), style: body),
                if (block.text('starter').isNotEmpty) ...[
                  const SizedBox(height: 12),
                  CodeView(block.text('starter'), label: 'Starter code'),
                ],
                if (block.text('output').isNotEmpty) ...[
                  const SizedBox(height: 12),
                  CodeView(block.text('output'), label: 'Expected output'),
                ],
              ],
            ),
          ),
        );
      case 'image' || 'video':
        // the website shows a placeholder for these too
        final caption = block.text('caption');
        return Card(
          child: ListTile(
            leading: Icon(block.type == 'image' ? Icons.image_outlined : Icons.smart_display_outlined),
            title: Text(caption.isEmpty ? 'Media coming soon' : caption),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
