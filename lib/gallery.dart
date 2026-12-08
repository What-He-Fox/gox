import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'fs.dart';
import 'trash.dart';
import 'ui.dart';
import 'viewer.dart';

/// Galeri, bu klasörlerdeki resim ve videoları tek ızgarada toplar.
const _mediaDirs = ['DCIM', 'Pictures', 'Movies', 'Download'];

class GalleryPage extends StatefulWidget {
  const GalleryPage({super.key});

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  List<Entry> items = [];
  bool loading = true;
  final Set<String> sel = {};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() => loading = true);
    final found = <Entry>[];
    for (final d in _mediaDirs) {
      final root = Directory(p.join(storageRoot, d));
      if (!await root.exists()) continue;
      try {
        await for (final f in root.list(recursive: true, followLinks: false)) {
          if (f is! File) continue;
          if (f.path.contains('/.')) continue; // gizli klasörler
          final k = kindOf(f.path, false);
          if (k != Kind.image && k != Kind.video) continue;
          try {
            final st = await f.stat();
            found.add(Entry(f.path, false, st.size, st.modified));
          } catch (_) {}
        }
      } catch (_) {}
    }
    found.sort((a, b) => b.modified.compareTo(a.modified));
    if (!mounted) return;
    setState(() {
      items = found;
      loading = false;
      sel.clear();
    });
  }

  void _toggle(String path) {
    setState(() {
      if (sel.contains(path)) {
        sel.remove(path);
      } else {
        sel.add(path);
      }
    });
  }

  Future<void> _open(Entry e) async {
    if (sel.isNotEmpty) {
      _toggle(e.path);
      return;
    }
    await openEntry(context, e, items);
  }

  Future<void> _delete() async {
    final paths = sel.toList();
    final ok = await confirm(
      context,
      'Çöp kutusuna taşınsın mı?',
      '${paths.length} öğe çöp kutusuna taşınacak.',
      ok: 'Taşı',
    );
    if (!ok || !mounted) return;
    await busy(context, 'Çöp kutusuna taşınıyor', (_) => Trash.put(paths));
    trashVersion.value++;
    await _scan();
  }

  void _share() {
    final list = sel
        .where((x) => !FileSystemEntity.isDirectorySync(x))
        .map((x) => XFile(x))
        .toList();
    if (list.isNotEmpty) Share.shareXFiles(list);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = cs.onSurface;
    final bg = cs.surface;
    final selecting = sel.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        leading: selecting
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(sel.clear),
              )
            : null,
        title: Text(selecting ? '${sel.length} seçili' : 'Galeri (${items.length})'),
        actions: selecting
            ? [
                IconButton(
                  tooltip: 'Tümünü seç',
                  icon: const Icon(Icons.select_all),
                  onPressed: () =>
                      setState(() => sel.addAll(items.map((e) => e.path))),
                ),
                IconButton(
                  tooltip: 'Paylaş',
                  icon: const Icon(Icons.share),
                  onPressed: _share,
                ),
                IconButton(
                  tooltip: 'Çöp kutusuna taşı',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _delete,
                ),
              ]
            : [
                IconButton(
                  tooltip: 'Yenile',
                  icon: const Icon(Icons.refresh),
                  onPressed: _scan,
                ),
              ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(child: Text('Galeride resim veya video yok'))
              : RefreshIndicator(
                  onRefresh: _scan,
                  child: GridView.builder(
                    padding: const EdgeInsets.all(4),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 2,
                      crossAxisSpacing: 2,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _tile(items[i], fg, bg),
                  ),
                ),
    );
  }

  Widget _tile(Entry e, Color fg, Color bg) {
    final on = sel.contains(e.path);
    return GestureDetector(
      onTap: () => _open(e),
      onLongPress: () => _toggle(e.path),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (e.kind == Kind.image)
            Image.file(
              File(e.path),
              cacheWidth: 300,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: fg.withValues(alpha: 0.08),
                child: Icon(Icons.broken_image_outlined, color: fg),
              ),
            )
          else
            Container(
              color: Colors.black87,
              child: const Center(
                child: Icon(Icons.play_circle_outline,
                    color: Colors.white, size: 40),
              ),
            ),
          if (e.kind == Kind.video)
            const Positioned(
              left: 4,
              bottom: 4,
              child: Icon(Icons.videocam, size: 16, color: Colors.white),
            ),
          if (on) Container(color: fg.withValues(alpha: 0.35)),
          if (on)
            Positioned(
              top: 6,
              right: 6,
              child: CircleAvatar(
                radius: 12,
                backgroundColor: fg,
                foregroundColor: bg,
                child: const Icon(Icons.check, size: 16),
              ),
            ),
        ],
      ),
    );
  }
}
