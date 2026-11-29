import 'package:flutter/material.dart';

/// Asks for one line of text. Answers null when cancelled.
Future<String?> askText(BuildContext context, {required String title, required String label, String initial = ''}) =>
    showDialog<String>(
      context: context,
      builder: (context) => _TextDialog(title: title, label: label, initial: initial),
    );

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.label, required this.initial});

  final String title, label, initial;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _text,
          autofocus: true,
          maxLength: 100,
          onSubmitted: (_) => _done(),
          decoration: InputDecoration(labelText: widget.label),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: _done, child: const Text('OK')),
        ],
      );
}
