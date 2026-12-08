import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fs.dart';
import 'trash.dart';
import 'ui.dart';
import 'viewer.dart';

class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key, required this.root});
  final String root;

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  late String cur;
  List<Entry> all = [];
  bool loading = true, grid = false, hidden = false, searching = false;
  SortBy sortBy = SortBy.name;
  bool asc = true;
  String query = '';
  final Set<String> sel = {};
  List<String> clip = [];
  bool clipCut = false;
  Set<String> favs = {};

  bool get selecting => sel.isNotEmpty;
  bool get atRoot => cur == widget.root;
  Color get fg => Theme.of(context).colorScheme.onSurface;
  Color get bg => Theme.of(context).colorScheme.surface;

  List<Entry> get shown => query.isEmpty
      ? all
      : all
          .where((e) => e.name.toLowerCase().contains(query.toLowerCase()))
          .toList();

  Entry? get oneSel {
    if (sel.length != 1) return null;
    for (final e in all) {
      if (e.path == sel.first) return e;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    cur = widget.root;
    _loadFavs();
    _load();
  }

  // ---- veri ----------------------------------------------------------------

  Future<void> _loadFavs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => favs = (prefs.getStringList('gox_favs') ?? []).toSet());
  }

  Future<void> _toggleFav(String path) async {
    final prefs = await SharedPreferences.getInstance();
    final s = {...favs};
    if (s.contains(path)) {
      s.remove(path);
    } else {
      s.add(path);
    }
    await prefs.setStringList('gox_favs', s.toList());
    if (mounted) setState(() => favs = s);
  }

  Future<void> _load() async {
    setState(() => loading = true);
    final l = await listDir(cur, showHidden: hidden);
    sortEntries(l, sortBy, asc);
    if (!mounted) return;
    setState(() {
      all = l;
      loading = false;
      sel.removeWhere((x) => !l.any((e) => e.path == x));
    });
  }

  void _resort() {
    sortEntries(all, sortBy, asc);
    setState(() {});
  }

  void _go(String dir) {
    setState(() {
      cur = dir;
      sel.clear();
      query = '';
      searching = false;
    });
    _load();
  }

  void _up() => _go(p.dirname(cur));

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
    if (selecting) {
      _toggle(e.path);
      return;
    }
    if (e.isDir) {
      _go(e.path);
      return;
    }
    await openEntry(context, e, shown);
  }

  void toastMsg(String m) => toast(context, m);

  // ---- işlemler ------------------------------------------------------------

  Future<void> _delete(List<String> paths) async {
    if (paths.isEmpty) return;
    final ok = await confirm(
      context,
      'Çöp kutusuna taşınsın mı?',
      '${paths.length} öğe çöp kutusuna taşınacak. 30 gün içinde geri alabilirsin.',
      ok: 'Taşı',
    );
    if (!ok || !mounted) return;
    await busy(context, 'Çöp kutusuna taşınıyor', (_) => Trash.put(paths));
    trashVersion.value++;
    setState(() => sel.clear());
    await _load();
  }

  void _clip(List<String> paths, {required bool cut}) {
    setState(() {
      clip = paths;
      clipCut = cut;
      sel.clear();
    });
    toastMsg(
        '${paths.length} öğe ${cut ? 'taşınmak' : 'kopyalanmak'} üzere seçildi. Gitmek istediğin klasörde "Buraya yapıştır"a bas.');
  }

  Future<void> _paste() async {
    final items = [...clip];
    final dest = cur;
    final cut = clipCut;
    var failed = 0;
    await busy(context, cut ? 'Taşınıyor' : 'Kopyalanıyor', (st) async {
      for (var i = 0; i < items.length; i++) {
        final src = items[i];
        st.value = '${i + 1} / ${items.length}  ${p.basename(src)}';
        // Klasörü kendi içine ya da aynı yere taşımayı engelle
        if (dest == src || dest.startsWith('$src${p.separator}')) {
          failed++;
          continue;
        }
        if (cut && p.dirname(src) == dest) continue;
        try {
          if (cut) {
            await movePath(src, dest);
          } else {
            await copyToDir(src, dest);
          }
        } catch (_) {
          failed++;
        }
      }
    });
    if (mounted && cut) {
      setState(() {
        clip = [];
        clipCut = false;
      });
    }
    await _load();
    if (failed > 0 && mounted) toastMsg('$failed öğe işlenemedi.');
  }

  Future<void> _rename(Entry e) async {
    final name = await askText(context, 'Yeni ad', e.name);
    if (name == null) return;
    final n = name.trim();
    if (n.isEmpty || n.contains('/') || n == e.name) return;
    try {
      await renamePath(e.path, n);
    } catch (err) {
      toastMsg('Yeniden adlandırılamadı: $err');
    }
    setState(() => sel.clear());
    await _load();
  }

  Future<void> _newFolder() async {
    final name = await askText(context, 'Yeni klasör', 'Yeni klasör');
    if (name == null || name.trim().isEmpty) return;
    try {
      await makeFolder(cur, name.trim());
    } catch (err) {
      toastMsg('Oluşturulamadı: $err');
    }
    await _load();
  }

  void _share(List<String> paths) {
    final files = paths.where((x) => !FileSystemEntity.isDirectorySync(x));
    final list = files.map((x) => XFile(x)).toList();
    if (list.isEmpty) {
      toastMsg('Klasör paylaşılamaz, dosya seç.');
      return;
    }
    Share.shareXFiles(list);
  }

  void _info(Entry e) {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(e.name),
        content: FutureBuilder<int>(
          future: pathSize(e.path),
          builder: (_, s) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row('Tür', kindLabel(e.kind)),
              _row('Konum', e.path),
              _row('Boyut', s.hasData ? fmtSize(s.data!) : 'hesaplanıyor…'),
              _row('Değiştirilme', fmtDate(e.modified)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text('$k: $v'),
      );

  // ---- menüler -------------------------------------------------------------

  void _itemAction(String v, Entry e) {
    switch (v) {
      case 'rename':
        _rename(e);
      case 'copy':
        _clip([e.path], cut: false);
      case 'cut':
        _clip([e.path], cut: true);
      case 'fav':
        _toggleFav(e.path);
      case 'share':
        _share([e.path]);
      case 'info':
        _info(e);
      case 'delete':
        _delete([e.path]);
    }
  }

  void _menu() {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Yeni klasör'),
              onTap: () {
                Navigator.pop(c);
                _newFolder();
              },
            ),
            if (clip.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.content_paste),
                title: Text('Yapıştır (${clip.length})'),
                onTap: () {
                  Navigator.pop(c);
                  _paste();
                },
              ),
            ListTile(
              leading: const Icon(Icons.star_outline),
              title: const Text('Favoriler'),
              onTap: () {
                Navigator.pop(c);
                _favSheet();
              },
            ),
            SwitchListTile(
              title: const Text('Gizli dosyaları göster'),
              value: hidden,
              onChanged: (v) {
                Navigator.pop(c);
                setState(() => hidden = v);
                _load();
              },
            ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('Yenile'),
              onTap: () {
                Navigator.pop(c);
                _load();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _favSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: favs.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                    'Henüz favori yok. Bir öğenin menüsünden "Favorilere ekle" de.'),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final f in favs)
                    ListTile(
                      leading: const Icon(Icons.star),
                      title: Text(p.basename(f)),
                      subtitle: Text(f,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () {
                        Navigator.pop(c);
                        _go(f);
                      },
                    ),
                ],
              ),
      ),
    );
  }

  void _sortSheet() {
    String label(SortBy s) => switch (s) {
          SortBy.name => 'Ada göre',
          SortBy.date => 'Tarihe göre',
          SortBy.size => 'Boyuta göre',
          SortBy.kind => 'Türe göre',
        };
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, refresh) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in SortBy.values)
                ListTile(
                  leading: Icon(sortBy == s
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off),
                  title: Text(label(s)),
                  onTap: () {
                    sortBy = s;
                    _resort();
                    refresh(() {});
                  },
                ),
              SwitchListTile(
                title: const Text('Artan sıra'),
                value: asc,
                onChanged: (v) {
                  asc = v;
                  _resort();
                  refresh(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- görünüm -------------------------------------------------------------

  String _rel() {
    final r = cur.startsWith(widget.root)
        ? cur.substring(widget.root.length)
        : cur;
    return r.isEmpty ? 'Dahili depolama' : 'Dahili depolama$r';
  }

  PreferredSizeWidget _appBar() {
    if (searching) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => setState(() {
            searching = false;
            query = '';
          }),
        ),
        title: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Bu klasörde ara',
            border: InputBorder.none,
          ),
          onChanged: (v) => setState(() => query = v),
        ),
      );
    }

    if (selecting) {
      final one = oneSel;
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(sel.clear),
        ),
        title: Text('${sel.length} seçili'),
        actions: [
          IconButton(
            tooltip: 'Tümünü seç',
            icon: const Icon(Icons.select_all),
            onPressed: () =>
                setState(() => sel.addAll(shown.map((e) => e.path))),
          ),
          IconButton(
            tooltip: 'Kopyala',
            icon: const Icon(Icons.copy_outlined),
            onPressed: () => _clip(sel.toList(), cut: false),
          ),
          IconButton(
            tooltip: 'Taşı',
            icon: const Icon(Icons.drive_file_move_outline),
            onPressed: () => _clip(sel.toList(), cut: true),
          ),
          IconButton(
            tooltip: 'Çöp kutusuna taşı',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(sel.toList()),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'share') _share(sel.toList());
              if (v == 'fav') _toggleFav(sel.first);
              if (v == 'rename' && one != null) _rename(one);
              if (v == 'info' && one != null) _info(one);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'share', child: Text('Paylaş')),
              if (one != null)
                const PopupMenuItem(value: 'rename', child: Text('Yeniden adlandır')),
              if (one != null)
                const PopupMenuItem(value: 'info', child: Text('Özellikler')),
              if (one != null)
                const PopupMenuItem(
                    value: 'fav', child: Text('Favorilere ekle / çıkar')),
            ],
          ),
        ],
      );
    }

    return AppBar(
      leading: atRoot
          ? null
          : IconButton(icon: const Icon(Icons.arrow_back), onPressed: _up),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            atRoot ? 'Dosyalar' : p.basename(cur),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            _rel(),
            style: TextStyle(fontSize: 12, color: fg.withValues(alpha: 0.6)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Ara',
          icon: const Icon(Icons.search),
          onPressed: () => setState(() => searching = true),
        ),
        IconButton(
          tooltip: 'Görünüm',
          icon: Icon(grid ? Icons.view_list_outlined : Icons.grid_view),
          onPressed: () => setState(() => grid = !grid),
        ),
        IconButton(
          tooltip: 'Sırala',
          icon: const Icon(Icons.sort),
          onPressed: _sortSheet,
        ),
        IconButton(
          tooltip: 'Menü',
          icon: const Icon(Icons.more_vert),
          onPressed: _menu,
        ),
      ],
    );
  }

  Widget _iconBox(Entry e, double size) => SizedBox(
        width: size,
        height: size,
        child: Icon(kindIcon(e.kind), size: size * 0.7, color: fg),
      );

  Widget _thumb(Entry e, {double size = 40}) {
    if (e.kind == Kind.image) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.file(
          File(e.path),
          width: size,
          height: size,
          cacheWidth: 160,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _iconBox(e, size),
        ),
      );
    }
    return _iconBox(e, size);
  }

  Widget _itemMenu(Entry e) => PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, size: 20),
        onSelected: (v) => _itemAction(v, e),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'rename', child: Text('Yeniden adlandır')),
          const PopupMenuItem(value: 'copy', child: Text('Kopyala')),
          const PopupMenuItem(value: 'cut', child: Text('Taşı (kes)')),
          const PopupMenuItem(
              value: 'fav', child: Text('Favorilere ekle / çıkar')),
          if (!e.isDir)
            const PopupMenuItem(value: 'share', child: Text('Paylaş')),
          const PopupMenuItem(value: 'info', child: Text('Özellikler')),
          const PopupMenuItem(value: 'delete', child: Text('Çöp kutusuna taşı')),
        ],
      );

  Widget _listTile(Entry e) {
    final on = sel.contains(e.path);
    final sub = e.isDir
        ? fmtDate(e.modified)
        : '${fmtSize(e.size)}  •  ${fmtDate(e.modified)}';
    return ListTile(
      selected: on,
      selectedTileColor: fg.withValues(alpha: 0.08),
      leading: on
          ? CircleAvatar(
              radius: 20,
              backgroundColor: fg,
              foregroundColor: bg,
              child: const Icon(Icons.check),
            )
          : _thumb(e),
      title: Text(
        (favs.contains(e.path) ? '★ ' : '') + e.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: selecting ? null : _itemMenu(e),
      onTap: () => _open(e),
      onLongPress: () => _toggle(e.path),
    );
  }

  Widget _gridTile(Entry e) {
    final on = sel.contains(e.path);
    return InkWell(
      onTap: () => _open(e),
      onLongPress: () => _toggle(e.path),
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (e.kind == Kind.image)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(e.path),
                      cacheWidth: 300,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          Center(child: Icon(kindIcon(e.kind), color: fg)),
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                        child: Icon(kindIcon(e.kind), size: 40, color: fg)),
                  ),
                if (on)
                  Container(
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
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
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              e.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pasteBar() => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                    '${clip.length} öğe ${clipCut ? 'taşınacak' : 'kopyalanacak'}'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  clip = [];
                  clipCut = false;
                }),
                child: const Text('İptal'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _paste,
                icon: const Icon(Icons.content_paste),
                label: const Text('Buraya yapıştır'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = shown;
    return PopScope(
      canPop: atRoot && !selecting && !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (searching) {
          setState(() {
            searching = false;
            query = '';
          });
          return;
        }
        if (selecting) {
          setState(sel.clear);
          return;
        }
        _up();
      },
      child: Scaffold(
        appBar: _appBar(),
        body: Column(
          children: [
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : list.isEmpty
                      ? Center(
                          child: Text(query.isEmpty
                              ? 'Bu klasör boş'
                              : 'Sonuç bulunamadı'))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: grid
                              ? GridView.builder(
                                  padding: const EdgeInsets.all(8),
                                  gridDelegate:
                                      const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 120,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                    childAspectRatio: 0.85,
                                  ),
                                  itemCount: list.length,
                                  itemBuilder: (_, i) => _gridTile(list[i]),
                                )
                              : ListView.builder(
                                  itemCount: list.length,
                                  itemBuilder: (_, i) => _listTile(list[i]),
                                ),
                        ),
            ),
            if (clip.isNotEmpty) _pasteBar(),
          ],
        ),
        floatingActionButton: selecting || clip.isNotEmpty
            ? null
            : FloatingActionButton(
                onPressed: _newFolder,
                child: const Icon(Icons.create_new_folder_outlined),
              ),
      ),
    );
  }
}
