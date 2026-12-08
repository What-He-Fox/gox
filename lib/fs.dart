import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const storageRoot = '/storage/emulated/0';
const trashDirName = '.gox_trash';

enum Kind { folder, image, video, audio, pdf, text, other }

enum SortBy { name, date, size, kind }

const _imgExt = {
  'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif', 'tif', 'tiff',
  'dng', 'cr2', 'nef', 'arw',
};
const _vidExt = {'mp4', 'mkv', 'webm', 'avi', 'mov', '3gp', 'flv', 'wmv', 'm4v', 'ts'};
const _audExt = {'mp3', 'wav', 'flac', 'ogg', 'opus', 'm4a', 'aac', 'wma', 'amr', 'mid'};
const _txtExt = {
  'txt', 'md', 'csv', 'json', 'xml', 'html', 'htm', 'log', 'yaml', 'yml', 'dart',
  'py', 'java', 'kt', 'js', 'css', 'ini', 'conf', 'srt', 'sh', 'sql',
};

String extOf(String path) {
  final e = p.extension(path);
  return e.isEmpty ? '' : e.substring(1).toLowerCase();
}

Kind kindOf(String path, bool isDir) {
  if (isDir) return Kind.folder;
  final e = extOf(path);
  if (_imgExt.contains(e)) return Kind.image;
  if (_vidExt.contains(e)) return Kind.video;
  if (_audExt.contains(e)) return Kind.audio;
  if (e == 'pdf') return Kind.pdf;
  if (_txtExt.contains(e)) return Kind.text;
  return Kind.other;
}

String kindLabel(Kind k) => switch (k) {
      Kind.folder => 'Klasör',
      Kind.image => 'Resim',
      Kind.video => 'Video',
      Kind.audio => 'Ses',
      Kind.pdf => 'PDF',
      Kind.text => 'Metin',
      Kind.other => 'Dosya',
    };

String fmtSize(int b) {
  if (b < 1024) return '$b B';
  if (b < 1048576) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1073741824) return '${(b / 1048576).toStringAsFixed(1)} MB';
  return '${(b / 1073741824).toStringAsFixed(2)} GB';
}

String two(int n) => n.toString().padLeft(2, '0');

String fmtDate(DateTime d) =>
    '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';

String fmtDur(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

class Entry {
  Entry(this.path, this.isDir, this.size, this.modified);
  final String path;
  final bool isDir;
  final int size;
  final DateTime modified;

  String get name => p.basename(path);
  Kind get kind => kindOf(path, isDir);
}

Future<List<Entry>> listDir(String dir, {bool showHidden = false}) async {
  final out = <Entry>[];
  try {
    await for (final e in Directory(dir).list(followLinks: false)) {
      final name = p.basename(e.path);
      if (!showHidden && name.startsWith('.')) continue;
      try {
        final st = await e.stat();
        out.add(Entry(
          e.path,
          st.type == FileSystemEntityType.directory,
          st.size,
          st.modified,
        ));
      } catch (_) {}
    }
  } catch (_) {}
  return out;
}

void sortEntries(List<Entry> list, SortBy by, bool asc) {
  list.sort((a, b) {
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1; // klasörler her zaman üstte
    final r = switch (by) {
      SortBy.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      SortBy.date => a.modified.compareTo(b.modified),
      SortBy.size => a.size.compareTo(b.size),
      SortBy.kind => extOf(a.path).compareTo(extOf(b.path)),
    };
    return asc ? r : -r;
  });
}

// ---------------------------------------------------------------------------
// Temel dosya işlemleri
// ---------------------------------------------------------------------------

Future<String> uniqueDest(String dir, String name) async {
  var candidate = p.join(dir, name);
  if (await FileSystemEntity.type(candidate) == FileSystemEntityType.notFound) {
    return candidate;
  }
  final ext = p.extension(name);
  final base = p.basenameWithoutExtension(name);
  for (var i = 1;; i++) {
    candidate = p.join(dir, '$base ($i)$ext');
    if (await FileSystemEntity.type(candidate) == FileSystemEntityType.notFound) {
      return candidate;
    }
  }
}

Future<void> copyPath(String src, String dest) async {
  if (await FileSystemEntity.isDirectory(src)) {
    await Directory(dest).create(recursive: true);
    await for (final e in Directory(src).list(followLinks: false)) {
      await copyPath(e.path, p.join(dest, p.basename(e.path)));
    }
  } else {
    await File(src).copy(dest);
  }
}

Future<void> deletePath(String path) async {
  if (await FileSystemEntity.isDirectory(path)) {
    await Directory(path).delete(recursive: true);
  } else {
    await File(path).delete();
  }
}

/// Tam hedef yolu verilerek taşır. Aynı disk içinde rename, değilse kopyala-sil.
Future<void> moveTo(String src, String dest) async {
  try {
    if (await FileSystemEntity.isDirectory(src)) {
      await Directory(src).rename(dest);
    } else {
      await File(src).rename(dest);
    }
  } catch (_) {
    await copyPath(src, dest);
    await deletePath(src);
  }
}

/// Klasöre taşır, çakışmada (1), (2) ekler. Yeni yolu döndürür.
Future<String> movePath(String src, String destDir) async {
  final dest = await uniqueDest(destDir, p.basename(src));
  await moveTo(src, dest);
  return dest;
}

Future<String> copyToDir(String src, String destDir) async {
  final dest = await uniqueDest(destDir, p.basename(src));
  await copyPath(src, dest);
  return dest;
}

Future<String> renamePath(String path, String newName) async {
  final dest = p.join(p.dirname(path), newName);
  await moveTo(path, dest);
  return dest;
}

Future<void> makeFolder(String parent, String name) async {
  await Directory(p.join(parent, name)).create();
}

Future<int> pathSize(String path) async {
  if (!await FileSystemEntity.isDirectory(path)) {
    try {
      return await File(path).length();
    } catch (_) {
      return 0;
    }
  }
  var total = 0;
  try {
    await for (final e
        in Directory(path).list(recursive: true, followLinks: false)) {
      if (e is File) {
        try {
          total += await e.length();
        } catch (_) {}
      }
    }
  } catch (_) {}
  return total;
}

// ---------------------------------------------------------------------------
// Çöp kutusu: silinenler .gox_trash içine taşınır, 30 gün sonra temizlenir
// ---------------------------------------------------------------------------

class TrashItem {
  TrashItem({
    required this.id,
    required this.name,
    required this.origPath,
    required this.deletedAt,
    required this.isDir,
  });

  final String id, name, origPath;
  final int deletedAt;
  final bool isDir;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'origPath': origPath,
        'deletedAt': deletedAt,
        'isDir': isDir,
      };

  factory TrashItem.fromJson(Map<String, dynamic> j) => TrashItem(
        id: j['id'] as String,
        name: j['name'] as String,
        origPath: j['origPath'] as String,
        deletedAt: j['deletedAt'] as int,
        isDir: j['isDir'] as bool,
      );
}

class Trash {
  static const _key = 'gox_trash_v1';

  static Future<Directory> dir() async {
    final d = Directory('$storageRoot/$trashDirName');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<List<TrashItem>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    final items = (jsonDecode(raw) as List)
        .map((e) => TrashItem.fromJson(e as Map<String, dynamic>))
        .toList();
    items.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return items;
  }

  static Future<void> _save(List<TrashItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  static Future<void> put(List<String> paths) async {
    final items = await list();
    final d = await dir();
    for (final src in paths) {
      if (await FileSystemEntity.type(src) == FileSystemEntityType.notFound) {
        continue;
      }
      final isDir = await FileSystemEntity.isDirectory(src);
      final id = '${DateTime.now().microsecondsSinceEpoch}_${items.length}';
      try {
        await moveTo(src, p.join(d.path, id));
      } catch (_) {
        continue;
      }
      items.add(TrashItem(
        id: id,
        name: p.basename(src),
        origPath: src,
        deletedAt: DateTime.now().millisecondsSinceEpoch,
        isDir: isDir,
      ));
    }
    await _save(items);
  }

  static Future<void> restore(TrashItem it) async {
    final parent = p.dirname(it.origPath);
    await Directory(parent).create(recursive: true);
    final target = await uniqueDest(parent, it.name);
    await moveTo(p.join((await dir()).path, it.id), target);
    final items = await list();
    items.removeWhere((e) => e.id == it.id);
    await _save(items);
  }

  static Future<void> purge(TrashItem it) async {
    final f = p.join((await dir()).path, it.id);
    if (await FileSystemEntity.type(f) != FileSystemEntityType.notFound) {
      await deletePath(f);
    }
    final items = await list();
    items.removeWhere((e) => e.id == it.id);
    await _save(items);
  }

  static Future<void> emptyAll() async {
    for (final it in await list()) {
      await purge(it);
    }
  }

  static Future<void> purgeOld({int days = 30}) async {
    final cut =
        DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    for (final it in await list()) {
      if (it.deletedAt < cut) await purge(it);
    }
  }
}
