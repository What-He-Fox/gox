import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import 'fs.dart';
import 'photo_edit.dart';
import 'ui.dart';

const _speeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
const _fits = [BoxFit.contain, BoxFit.cover, BoxFit.fill];
const _fitNames = ['Sığdır', 'Doldur', 'Esnet'];

/// Dosyayı türüne göre uygulama içinde açar.
Future<void> openEntry(BuildContext ctx, Entry e, List<Entry> siblings) async {
  switch (e.kind) {
    case Kind.folder:
      return;
    case Kind.image:
      final imgs = siblings
          .where((x) => x.kind == Kind.image)
          .map((x) => x.path)
          .toList();
      if (!imgs.contains(e.path)) imgs.insert(0, e.path);
      await _push(ctx, ImageViewer(paths: imgs, initial: imgs.indexOf(e.path)));
    case Kind.video:
      await _push(ctx, VideoViewer(path: e.path));
    case Kind.audio:
      await _push(ctx, AudioViewer(path: e.path));
    case Kind.pdf:
      await _push(ctx, PdfViewer(path: e.path));
    case Kind.text:
      await _push(ctx, TextViewer(path: e.path));
    case Kind.other:
      await OpenFilex.open(e.path);
  }
}

Future<void> _push(BuildContext ctx, Widget w) =>
    Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => w));

/// Bilgi (i) penceresi: ad, tür, boyut, tarih, konum ve türe özel bilgiler.
Future<void> showFileInfo(BuildContext ctx, String path,
    {Map<String, String> extra = const {}}) async {
  final kind = kindOf(path, false);
  final st = await File(path).stat();
  final rows = <MapEntry<String, String>>[
    MapEntry('Ad', p.basename(path)),
    MapEntry('Tür', kindLabel(kind)),
    MapEntry('Boyut', fmtSize(st.size)),
    MapEntry('Değiştirilme', fmtDate(st.modified)),
    MapEntry('Konum', p.dirname(path)),
  ];
  if (kind == Kind.image) {
    try {
      final im = await decodeImageFromList(await File(path).readAsBytes());
      rows.add(MapEntry('Çözünürlük', '${im.width} × ${im.height}'));
      im.dispose();
    } catch (_) {}
  }
  rows.addAll(extra.entries);
  if (!ctx.mounted) return;
  await showDialog<void>(
    context: ctx,
    builder: (c) => AlertDialog(
      title: const Text('Bilgi'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SelectableText('${r.key}: ${r.value}'),
              ),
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

IconThemeData _whiteIcons() => const IconThemeData(color: Colors.white);

// ---------------------------------------------------------------------------
// Fotoğraf: kaydır, yakınlaştır, bilgi, düzenle
// ---------------------------------------------------------------------------
class ImageViewer extends StatefulWidget {
  const ImageViewer({super.key, required this.paths, required this.initial});
  final List<String> paths;
  final int initial;

  @override
  State<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<ImageViewer> {
  late final PageController pc = PageController(initialPage: widget.initial);
  late int idx = widget.initial;

  @override
  void dispose() {
    pc.dispose();
    super.dispose();
  }

  Future<void> _edit(String path) async {
    final out = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => PhotoEditPage(path: path)),
    );
    if (out != null && mounted) {
      setState(() {
        widget.paths.insert(idx + 1, out);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.paths[idx];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          '${idx + 1} / ${widget.paths.length}  •  ${p.basename(path)}',
          style: const TextStyle(fontSize: 14),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showFileInfo(context, path),
          ),
          IconButton(
            tooltip: 'Düzenle',
            icon: const Icon(Icons.tune),
            onPressed: () => _edit(path),
          ),
          IconButton(
            tooltip: 'Paylaş',
            icon: const Icon(Icons.share),
            onPressed: () => Share.shareXFiles([XFile(path)]),
          ),
        ],
      ),
      body: PageView.builder(
        controller: pc,
        itemCount: widget.paths.length,
        onPageChanged: (i) => setState(() => idx = i),
        itemBuilder: (_, i) => InteractiveViewer(
          minScale: 1,
          maxScale: 6,
          child: Center(
            child: Image.file(
              File(widget.paths[i]),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white,
                size: 64,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Video: VLC benzeri kontroller
// ---------------------------------------------------------------------------
class VideoViewer extends StatefulWidget {
  const VideoViewer({super.key, required this.path});
  final String path;

  @override
  State<VideoViewer> createState() => _VideoViewerState();
}

class _VideoViewerState extends State<VideoViewer> {
  late final VideoPlayerController vc;
  bool ready = false, error = false, showCtrl = true, showVol = false;
  bool muted = false, loop = false;
  double vol = 1;
  int speedIdx = 3, fitIdx = 0;
  Timer? hideT;
  Offset? dtPos;

  @override
  void initState() {
    super.initState();
    vc = VideoPlayerController.file(File(widget.path));
    vc.initialize().then((_) {
      if (!mounted) return;
      setState(() => ready = true);
      vc.setLooping(loop);
      vc.play();
      _kickHide();
    }).catchError((_) {
      if (mounted) setState(() => error = true);
    });
  }

  @override
  void dispose() {
    hideT?.cancel();
    vc.dispose();
    super.dispose();
  }

  void _kickHide() {
    hideT?.cancel();
    hideT = Timer(const Duration(seconds: 3), () {
      if (mounted && vc.value.isPlaying && !showVol) {
        setState(() => showCtrl = false);
      }
    });
  }

  void _tap() {
    setState(() => showCtrl = !showCtrl);
    if (showCtrl) _kickHide();
  }

  void _seekBy(int sec) {
    final v = vc.value;
    var t = v.position + Duration(seconds: sec);
    if (t < Duration.zero) t = Duration.zero;
    if (t > v.duration) t = v.duration;
    vc.seekTo(t);
    _kickHide();
  }

  void _applyVol() => vc.setVolume(muted ? 0 : vol);

  void _playPause() {
    if (vc.value.isPlaying) {
      vc.pause();
    } else {
      vc.play();
    }
    _kickHide();
  }

  void _cycleSpeed() {
    speedIdx = (speedIdx + 1) % _speeds.length;
    vc.setPlaybackSpeed(_speeds[speedIdx]);
    setState(() {});
    _kickHide();
  }

  void _toggleLoop() {
    setState(() => loop = !loop);
    vc.setLooping(loop);
    _kickHide();
  }

  Map<String, String> get _extra => {
        if (ready) 'Çözünürlük':
            '${vc.value.size.width.toInt()} × ${vc.value.size.height.toInt()}',
        if (ready) 'Süre': fmtDur(vc.value.duration),
      };

  Widget _msg(String t) => Center(
        child: Text(t, style: const TextStyle(color: Colors.white)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: error
          ? _msg('Video açılamadı')
          : !ready
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white))
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _tap,
                  onDoubleTapDown: (d) => dtPos = d.localPosition,
                  onDoubleTap: () {
                    final w = MediaQuery.sizeOf(context).width;
                    final left = dtPos != null && dtPos!.dx < w / 2;
                    _seekBy(left ? -10 : 10);
                  },
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: FittedBox(
                          fit: _fits[fitIdx],
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: vc.value.size.width,
                            height: vc.value.size.height,
                            child: VideoPlayer(vc),
                          ),
                        ),
                      ),
                      if (showCtrl)
                        Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: _topBar(context)),
                      if (showCtrl)
                        Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: _bottomBar()),
                    ],
                  ),
                ),
    );
  }

  Widget _topBar(BuildContext context) => IconTheme(
        data: _whiteIcons(),
        child: Container(
          color: Colors.black54,
          child: SafeArea(
            bottom: false,
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.pop(context),
                ),
                Expanded(
                  child: Text(
                    p.basename(widget.path),
                    style: const TextStyle(color: Colors.white),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Bilgi',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => showFileInfo(context, widget.path,
                      extra: _extra),
                ),
                IconButton(
                  tooltip: 'Paylaş',
                  icon: const Icon(Icons.share),
                  onPressed: () => Share.shareXFiles([XFile(widget.path)]),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _bottomBar() => IconTheme(
        data: _whiteIcons(),
        child: Container(
          color: Colors.black54,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showVol)
                  Row(
                    children: [
                      const SizedBox(width: 12),
                      const Icon(Icons.volume_down),
                      Expanded(
                        child: Slider(
                          value: muted ? 0 : vol,
                          onChanged: (x) {
                            setState(() {
                              vol = x;
                              muted = x == 0;
                            });
                            _applyVol();
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: vc,
                  builder: (_, v, __) {
                    final dur = v.duration.inMilliseconds.toDouble();
                    final pos = v.position.inMilliseconds
                        .toDouble()
                        .clamp(0.0, dur > 0 ? dur : 1.0);
                    return Column(
                      children: [
                        Slider(
                          value: pos,
                          max: dur > 0 ? dur : 1,
                          onChanged: (x) =>
                              vc.seekTo(Duration(milliseconds: x.round())),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              Text(fmtDur(v.position),
                                  style: const TextStyle(color: Colors.white)),
                              const Spacer(),
                              Text(fmtDur(v.duration),
                                  style: const TextStyle(color: Colors.white)),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: 'Döngü',
                      icon: Icon(Icons.repeat,
                          color: loop ? Colors.white : Colors.white38),
                      onPressed: _toggleLoop,
                    ),
                    IconButton(
                      tooltip: '10 sn geri',
                      icon: const Icon(Icons.replay_10),
                      onPressed: () => _seekBy(-10),
                    ),
                    ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: vc,
                      builder: (_, v, __) => IconButton(
                        iconSize: 44,
                        tooltip: v.isPlaying ? 'Duraklat' : 'Oynat',
                        icon: Icon(v.isPlaying
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_filled),
                        onPressed: _playPause,
                      ),
                    ),
                    IconButton(
                      tooltip: '10 sn ileri',
                      icon: const Icon(Icons.forward_10),
                      onPressed: () => _seekBy(10),
                    ),
                    TextButton(
                      onPressed: _cycleSpeed,
                      child: Text('${_speeds[speedIdx]}x',
                          style: const TextStyle(color: Colors.white)),
                    ),
                    IconButton(
                      tooltip: _fitNames[fitIdx],
                      icon: const Icon(Icons.aspect_ratio),
                      onPressed: () {
                        setState(() => fitIdx = (fitIdx + 1) % _fits.length);
                        _kickHide();
                      },
                    ),
                    GestureDetector(
                      onTap: () {
                        setState(() => muted = !muted);
                        _applyVol();
                        _kickHide();
                      },
                      onLongPress: () => setState(() => showVol = !showVol),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Icon(muted || vol == 0
                            ? Icons.volume_off
                            : Icons.volume_up),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Ses: hız, döngü, 10 sn atlama, ses ayarı, bilgi
// ---------------------------------------------------------------------------
class AudioViewer extends StatefulWidget {
  const AudioViewer({super.key, required this.path});
  final String path;

  @override
  State<AudioViewer> createState() => _AudioViewerState();
}

class _AudioViewerState extends State<AudioViewer> {
  final player = AudioPlayer();
  bool err = false, loop = false, muted = false, showVol = false;
  double vol = 1;
  int speedIdx = 3;

  @override
  void initState() {
    super.initState();
    player.setFilePath(widget.path).then((_) => player.play()).catchError((_) {
      if (mounted) setState(() => err = true);
      return null;
    });
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  void _seekBy(Duration cur, Duration total, int sec) {
    var t = cur + Duration(seconds: sec);
    if (t < Duration.zero) t = Duration.zero;
    if (t > total) t = total;
    player.seek(t);
  }

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.path),
            style: const TextStyle(fontSize: 14)),
        actions: [
          IconButton(
            tooltip: 'Bilgi',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showFileInfo(context, widget.path),
          ),
          IconButton(
            tooltip: 'Paylaş',
            icon: const Icon(Icons.share),
            onPressed: () => Share.shareXFiles([XFile(widget.path)]),
          ),
        ],
      ),
      body: err
          ? const Center(child: Text('Ses açılamadı'))
          : StreamBuilder<Duration?>(
              stream: player.durationStream,
              builder: (_, dSnap) {
                final dur = dSnap.data ?? Duration.zero;
                return StreamBuilder<Duration>(
                  stream: player.positionStream,
                  builder: (_, pSnap) {
                    final pos = pSnap.data ?? Duration.zero;
                    final top = max(1, dur.inMilliseconds).toDouble();
                    final val = min(pos.inMilliseconds.toDouble(), top);
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.music_note, size: 130, color: fg),
                          const SizedBox(height: 28),
                          Text(p.basename(widget.path),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 20),
                          Slider(
                            value: val,
                            max: top,
                            onChanged: (v) =>
                                player.seek(Duration(milliseconds: v.round())),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [Text(fmtDur(pos)), Text(fmtDur(dur))],
                          ),
                          if (showVol)
                            Row(
                              children: [
                                const Icon(Icons.volume_down),
                                Expanded(
                                  child: Slider(
                                    value: muted ? 0 : vol,
                                    onChanged: (x) {
                                      setState(() {
                                        vol = x;
                                        muted = x == 0;
                                      });
                                      player.setVolume(muted ? 0 : vol);
                                    },
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: 8),
                          StreamBuilder<bool>(
                            stream: player.playingStream,
                            initialData: false,
                            builder: (_, s) {
                              final playing = s.data ?? false;
                              return Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  IconButton(
                                    tooltip: 'Döngü',
                                    icon: Icon(Icons.repeat,
                                        color: loop ? fg : fg.withValues(alpha: 0.3)),
                                    onPressed: () {
                                      setState(() => loop = !loop);
                                      player.setLoopMode(
                                          loop ? LoopMode.one : LoopMode.off);
                                    },
                                  ),
                                  IconButton(
                                    tooltip: '10 sn geri',
                                    icon: const Icon(Icons.replay_10),
                                    onPressed: () => _seekBy(pos, dur, -10),
                                  ),
                                  IconButton.filled(
                                    iconSize: 40,
                                    onPressed: () {
                                      if (playing) {
                                        player.pause();
                                      } else {
                                        player.play();
                                      }
                                    },
                                    icon: Icon(playing
                                        ? Icons.pause
                                        : Icons.play_arrow),
                                  ),
                                  IconButton(
                                    tooltip: '10 sn ileri',
                                    icon: const Icon(Icons.forward_10),
                                    onPressed: () => _seekBy(pos, dur, 10),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      speedIdx = (speedIdx + 1) % _speeds.length;
                                      player.setSpeed(_speeds[speedIdx]);
                                      setState(() {});
                                    },
                                    child: Text('${_speeds[speedIdx]}x'),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      setState(() => muted = !muted);
                                      player.setVolume(muted ? 0 : vol);
                                    },
                                    onLongPress: () =>
                                        setState(() => showVol = !showVol),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Icon(muted || vol == 0
                                          ? Icons.volume_off
                                          : Icons.volume_up),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// PDF
// ---------------------------------------------------------------------------
class PdfViewer extends StatefulWidget {
  const PdfViewer({super.key, required this.path});
  final String path;

  @override
  State<PdfViewer> createState() => _PdfViewerState();
}

class _PdfViewerState extends State<PdfViewer> {
  late final PdfController pc =
      PdfController(document: PdfDocument.openFile(widget.path));

  @override
  void dispose() {
    pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(p.basename(widget.path),
              style: const TextStyle(fontSize: 14)),
          actions: [
            IconButton(
              tooltip: 'Bilgi',
              icon: const Icon(Icons.info_outline),
              onPressed: () => showFileInfo(context, widget.path),
            ),
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: () => Share.shareXFiles([XFile(widget.path)]),
            ),
          ],
        ),
        body: PdfView(controller: pc),
      );
}

// ---------------------------------------------------------------------------
// Metin (ilk 2 MB)
// ---------------------------------------------------------------------------
class TextViewer extends StatefulWidget {
  const TextViewer({super.key, required this.path});
  final String path;

  @override
  State<TextViewer> createState() => _TextViewerState();
}

class _TextViewerState extends State<TextViewer> {
  late final Future<String> content = _read();

  Future<String> _read() async {
    const limit = 2 * 1024 * 1024;
    final f = File(widget.path);
    final len = await f.length();
    final raf = await f.open();
    try {
      final bytes = await raf.read(min(len, limit));
      final text = utf8.decode(bytes, allowMalformed: true);
      return len > limit
          ? '$text\n\n… (dosyanın ilk 2 MB\'si gösteriliyor)'
          : text;
    } finally {
      await raf.close();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(p.basename(widget.path),
              style: const TextStyle(fontSize: 14)),
          actions: [
            IconButton(
              tooltip: 'Bilgi',
              icon: const Icon(Icons.info_outline),
              onPressed: () => showFileInfo(context, widget.path),
            ),
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: () => Share.shareXFiles([XFile(widget.path)]),
            ),
          ],
        ),
        body: FutureBuilder<String>(
          future: content,
          builder: (_, s) {
            if (s.hasError) {
              return const Center(child: Text('Metin okunamadı'));
            }
            if (!s.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                s.data!,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
            );
          },
        ),
      );
}
