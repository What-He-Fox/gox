import 'package:flutter/material.dart';

import 'fs.dart';

IconData kindIcon(Kind k) => switch (k) {
      Kind.folder => Icons.folder,
      Kind.image => Icons.image_outlined,
      Kind.video => Icons.movie_outlined,
      Kind.audio => Icons.music_note_outlined,
      Kind.pdf => Icons.picture_as_pdf_outlined,
      Kind.text => Icons.description_outlined,
      Kind.other => Icons.insert_drive_file_outlined,
    };

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String body, {
  String ok = 'Tamam',
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r == true;
}

Future<String?> askText(BuildContext context, String title, String initial) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(controller: ctl, autofocus: true),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, ctl.text),
          child: const Text('Tamam'),
        ),
      ],
    ),
  ).whenComplete(ctl.dispose);
}

/// Üstte dönen gösterge ve durum yazısıyla bekletir. İş bitince pencereyi kapatır.
Future<T> busy<T>(
  BuildContext context,
  String title,
  Future<T> Function(ValueNotifier<String> status) fn,
) async {
  final status = ValueNotifier<String>('');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(title),
        content: Row(
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: ValueListenableBuilder<String>(
                valueListenable: status,
                builder: (_, s, __) =>
                    Text(s, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  try {
    return await fn(status);
  } finally {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    Future.delayed(const Duration(milliseconds: 300), status.dispose);
  }
}
