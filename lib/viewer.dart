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

/// Dosyayı türüne göre uygulama içinde açar. Resimlerde yanındaki resimler de kaydırılarak gezilir.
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

// ---------------------------------------------------------------------------
// Resim: kaydır, yakınlaştır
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
// Video
// ---------------------------------------------------------------------------
class VideoViewer extends StatefulWidget {
  const VideoViewer({super.key, required this.path});
  final String path;

  @override
  State<VideoViewer> createState() => _VideoViewerState();
}

class _VideoViewerState extends State<VideoViewer> {
  late final VideoPlayerController vc;
  bool ready = false, error = false;

  @override
  void initState() {
    super.initState();
    vc = VideoPlayerController.file(File(widget.path));
    vc.initialize().then((_) {
      if (!mounted) return;
      setState(() => ready = true);
      vc.play();
    }).catchError((_) {
      if (mounted) setState(() => error = true);
    });
  }

  @override
  void dispose() {
    vc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(p.basename(widget.path),
            style: const TextStyle(fontSize: 14)),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => Share.shareXFiles([XFile(widget.path)]),
          ),
        ],
      ),
      body: error
          ? const Center(
              child: Text('Video açılamadı',
                  style: TextStyle(color: Colors.white)))
          : !ready
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white))
              : GestureDetector(
                  onTap: () {
                    if (vc.value.isPlaying) {
                      vc.pause();
                    } else {
                      vc.play();
                    }
                  },
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: AspectRatio(
                          aspectRatio: vc.value.aspectRatio,
                          child: VideoPlayer(vc),
                        ),
                      ),
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: vc,
                        builder: (_, v, __) => v.isPlaying
                            ? const SizedBox.shrink()
                            : const Icon(Icons.play_circle_fill,
                                size: 72, color: Colors.white70),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 16,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VideoProgressIndicator(
                              vc,
                              allowScrubbing: true,
                              colors: const VideoProgressColors(
                                playedColor: Colors.white,
                                bufferedColor: Colors.white24,
                                backgroundColor: Colors.white12,
                              ),
                            ),
                            ValueListenableBuilder<VideoPlayerValue>(
                              valueListenable: vc,
                              builder: (_, v, __) => Text(
                                '${fmtDur(v.position)} / ${fmtDur(v.duration)}',
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ses
// ---------------------------------------------------------------------------
class AudioViewer extends StatefulWidget {
  const AudioViewer({super.key, required this.path});
  final String path;

  @override
  State<AudioViewer> createState() => _AudioViewerState();
}

class _AudioViewerState extends State<AudioViewer> {
  final player = AudioPlayer();
  bool err = false;

  @override
  void initState() {
    super.initState();
    player.setFilePath(widget.path).catchError((_) {
      if (mounted) setState(() => err = true);
      return null;
    });
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.path),
            style: const TextStyle(fontSize: 14)),
      ),
      body: err
          ? const Center(child: Text('Ses açılamadı'))
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.music_note, size: 140, color: fg),
                  const SizedBox(height: 32),
                  Text(
                    p.basename(widget.path),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 24),
                  StreamBuilder<Duration?>(
                    stream: player.durationStream,
                    builder: (_, dSnap) {
                      final dur = dSnap.data ?? Duration.zero;
                      return StreamBuilder<Duration>(
                        stream: player.positionStream,
                        builder: (_, pSnap) {
                          final pos = pSnap.data ?? Duration.zero;
                          final top = max(1, dur.inMilliseconds).toDouble();
                          final val =
                              min(pos.inMilliseconds.toDouble(), top);
                          return Column(
                            children: [
                              Slider(
                                value: val,
                                max: top,
                                onChanged: (v) => player
                                    .seek(Duration(milliseconds: v.round())),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(fmtDur(pos)),
                                  Text(fmtDur(dur)),
                                ],
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                  StreamBuilder<bool>(
                    stream: player.playingStream,
                    initialData: false,
                    builder: (_, s) {
                      final playing = s.data ?? false;
                      return IconButton.filled(
                        iconSize: 40,
                        onPressed: () {
                          if (playing) {
                            player.pause();
                          } else {
                            player.play();
                          }
                        },
                        icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                      );
                    },
                  ),
                ],
              ),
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
