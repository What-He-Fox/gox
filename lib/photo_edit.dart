import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'fs.dart';
import 'ui.dart';

const _ratios = <String, double>{
  'Serbest': 0,
  '1:1': 1,
  '4:3': 4 / 3,
  '16:9': 16 / 9,
  '3:4': 3 / 4,
};

/// Fotoğrafı kırpar, döndürür, çevirir, parlaklık/kontrast/doygunluk ayarlar.
/// Orijinal dosyaya dokunmaz, yanına "_duzenlenmis" kopyası kaydeder.
class PhotoEditPage extends StatefulWidget {
  const PhotoEditPage({super.key, required this.path});
  final String path;

  @override
  State<PhotoEditPage> createState() => _PhotoEditPageState();
}

class _PhotoEditPageState extends State<PhotoEditPage> {
  int rot = 0; // çeyrek tur sayısı (0-3)
  bool flip = false;
  String ratioName = 'Serbest';
  double bright = 0, contrast = 0, sat = 0;

  List<double> get _matrix {
    final c = 1 + contrast;
    final s = 1 + sat;
    final off = bright * 255 + 128 * (1 - c);
    const rw = 0.299, gw = 0.587, bw = 0.114;
    final r0 = (rw * (1 - s) + s) * c, r1 = gw * (1 - s) * c, r2 = bw * (1 - s) * c;
    final g0 = rw * (1 - s) * c, g1 = (gw * (1 - s) + s) * c, g2 = bw * (1 - s) * c;
    final b0 = rw * (1 - s) * c, b1 = gw * (1 - s) * c, b2 = (bw * (1 - s) + s) * c;
    return [r0, r1, r2, 0, off, g0, g1, g2, 0, off, b0, b1, b2, 0, off, 0, 0, 0, 1, 0];
  }

  void _reset() => setState(() {
        rot = 0;
        flip = false;
        ratioName = 'Serbest';
        bright = contrast = sat = 0;
      });

  Future<void> _save() async {
    final src = widget.path;
    final dir = p.dirname(src);
    final ext = p.extension(src);
    final name = '${p.basenameWithoutExtension(src)}_duzenlenmis$ext';
    final dst = await uniqueDest(dir, name);
    final args = {
      'src': src,
      'dst': dst,
      'rot': rot,
      'flip': flip,
      'ratio': _ratios[ratioName] ?? 0.0,
      'bright': bright,
      'contrast': contrast,
      'sat': sat,
    };
    try {
      final out = await busy(context, 'Kaydediliyor', (_) => compute(_process, args));
      if (!mounted) return;
      toast(context, 'Kopya kaydedildi: ${p.basename(out)}');
      Navigator.pop(context, out);
    } catch (e) {
      if (mounted) toast(context, 'Kaydedilemedi: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ratio = _ratios[ratioName] ?? 0;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Düzenle', style: TextStyle(fontSize: 16)),
        actions: [
          TextButton(
            onPressed: _reset,
            child: const Text('Sıfırla', style: TextStyle(color: Colors.white)),
          ),
          FilledButton(
            onPressed: _save,
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
            child: const Text('Kaydet'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(flip ? -1 : 1, 1, 1),
                    child: RotatedBox(
                      quarterTurns: rot,
                      child: ColorFiltered(
                        colorFilter: ColorFilter.matrix(_matrix),
                        child: Image.file(File(widget.path), fit: BoxFit.contain),
                      ),
                    ),
                  ),
                  if (ratio > 0)
                    IgnorePointer(
                      child: AspectRatio(
                        aspectRatio: ratio,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Container(
            color: const Color(0xFF111111),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _tool(Icons.rotate_left, 'Sola döndür',
                          () => setState(() => rot = (rot + 3) % 4)),
                      _tool(Icons.rotate_right, 'Sağa döndür',
                          () => setState(() => rot = (rot + 1) % 4)),
                      _tool(Icons.flip, 'Yatay çevir',
                          () => setState(() => flip = !flip)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final r in _ratios.keys)
                        ChoiceChip(
                          label: Text(r),
                          selected: ratioName == r,
                          onSelected: (_) => setState(() => ratioName = r),
                        ),
                    ],
                  ),
                  _slider('Parlaklık', bright, (v) => setState(() => bright = v)),
                  _slider('Kontrast', contrast, (v) => setState(() => contrast = v)),
                  _slider('Doygunluk', sat, (v) => setState(() => sat = v)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tool(IconData i, String tip, VoidCallback onTap) => IconButton(
        tooltip: tip,
        icon: Icon(i, color: Colors.white, size: 28),
        onPressed: onTap,
      );

  Widget _slider(String label, double v, ValueChanged<double> onChanged) => Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(label, style: const TextStyle(color: Colors.white70)),
          ),
          Expanded(
            child: Slider(
              value: v,
              min: -1,
              max: 1,
              onChanged: onChanged,
            ),
          ),
        ],
      );
}

/// Arka planda çalışır (compute). Üst düzey fonksiyon olmak zorunda.
String _process(Map<String, dynamic> a) {
  final bytes = File(a['src'] as String).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw 'Resim çözülemedi';
  img.Image im = decoded;

  final rot = a['rot'] as int;
  if (rot != 0) im = img.copyRotate(im, angle: rot * 90);
  if (a['flip'] as bool) im = img.flipHorizontal(im);

  final ratio = a['ratio'] as double;
  if (ratio > 0) {
    final w = im.width, h = im.height;
    var cw = w, ch = h;
    if (w / h > ratio) {
      cw = (h * ratio).round();
    } else {
      ch = (w / ratio).round();
    }
    final x = (w - cw) ~/ 2, y = (h - ch) ~/ 2;
    im = img.copyCrop(im, x: x, y: y, width: cw, height: ch);
  }

  final br = (a['bright'] as double) * 255;
  final c = 1 + (a['contrast'] as double);
  final s = 1 + (a['sat'] as double);
  if (br != 0 || c != 1 || s != 1) {
    for (var y = 0; y < im.height; y++) {
      for (var x = 0; x < im.width; x++) {
        final px = im.getPixel(x, y);
        var r = px.r.toDouble(), g = px.g.toDouble(), b = px.b.toDouble();
        r = (r - 128) * c + 128 + br;
        g = (g - 128) * c + 128 + br;
        b = (b - 128) * c + 128 + br;
        final gray = 0.299 * r + 0.587 * g + 0.114 * b;
        r = gray + (r - gray) * s;
        g = gray + (g - gray) * s;
        b = gray + (b - gray) * s;
        im.setPixelRgba(
          x,
          y,
          max(0, min(255, r)).round(),
          max(0, min(255, g)).round(),
          max(0, min(255, b)).round(),
          px.a.toInt(),
        );
      }
    }
  }

  final dst = a['dst'] as String;
  final isPng = p.extension(a['src'] as String).toLowerCase() == '.png';
  final data = isPng ? img.encodePng(im) : img.encodeJpg(im, quality: 92);
  File(dst).writeAsBytesSync(data);
  return dst;
}
