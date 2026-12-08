import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'fs.dart';
import 'ui.dart';

/// Çöp kutusu her değiştiğinde artar; açık sayfalar kendini yeniler.
final trashVersion = ValueNotifier<int>(0);

class TrashPage extends StatefulWidget {
  const TrashPage({super.key});

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  List<TrashItem> items = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    trashVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    trashVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final l = await Trash.list();
    if (!mounted) return;
    setState(() {
      items = l;
      loading = false;
    });
  }

  String _left(TrashItem it) {
    final spent = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(it.deletedAt))
        .inDays;
    final days = 30 - spent;
    return days <= 0 ? 'Bugün silinecek' : '$days gün sonra silinecek';
  }

  Future<void> _restore(TrashItem it) async {
    try {
      await busy(context, 'Geri yükleniyor', (_) => Trash.restore(it));
      if (mounted) {
        toast(context, '"${it.name}" geri yüklendi');
      }
    } catch (e) {
      if (mounted) toast(context, 'Geri yüklenemedi: $e');
    }
    trashVersion.value++;
  }

  Future<void> _purge(TrashItem it) async {
    final ok = await confirm(
      context,
      'Kalıcı olarak silinsin mi?',
      '"${it.name}" geri alınamayacak şekilde silinecek.',
      ok: 'Sil',
    );
    if (!ok) return;
    await busy(context, 'Siliniyor', (_) => Trash.purge(it));
    trashVersion.value++;
  }

  Future<void> _emptyAll() async {
    if (items.isEmpty) return;
    final ok = await confirm(
      context,
      'Çöp kutusu boşaltılsın mı?',
      'Tüm öğeler (${items.length}) kalıcı olarak silinecek.',
      ok: 'Boşalt',
    );
    if (!ok) return;
    await busy(context, 'Boşaltılıyor', (_) => Trash.emptyAll());
    trashVersion.value++;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Çöp kutusu (${items.length})'),
        actions: [
          IconButton(
            tooltip: 'Hepsini boşalt',
            icon: const Icon(Icons.delete_forever_outlined),
            onPressed: items.isEmpty ? null : _emptyAll,
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Çöp kutusu boş.\nSilinen öğeler 30 gün burada kalır.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final it = items[i];
                      final when = fmtDate(
                          DateTime.fromMillisecondsSinceEpoch(it.deletedAt));
                      return ListTile(
                        leading: Icon(it.isDir
                            ? Icons.folder_outlined
                            : Icons.insert_drive_file_outlined),
                        title: Text(it.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${p.dirname(it.origPath)}\n$when • ${_left(it)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        isThreeLine: true,
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'restore') {
                              _restore(it);
                            } else {
                              _purge(it);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'restore', child: Text('Geri yükle')),
                            PopupMenuItem(
                                value: 'purge', child: Text('Kalıcı sil')),
                          ],
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
