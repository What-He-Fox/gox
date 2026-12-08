import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'browser.dart';
import 'fs.dart';
import 'gallery.dart';
import 'logo.dart';
import 'trash.dart';

void main() => runApp(const GoxApp());

class GoxApp extends StatelessWidget {
  const GoxApp({super.key});

  // Yalnızca siyah ve beyaz. Açık ve koyu tema.
  static ThemeData _theme(Brightness b) {
    final dark = b == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    final bg = dark ? Colors.black : Colors.white;
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme(
        brightness: b,
        primary: fg,
        onPrimary: bg,
        secondary: fg,
        onSecondary: bg,
        error: const Color(0xFFB3261E),
        onError: Colors.white,
        surface: bg,
        onSurface: fg,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: fg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: bg,
        indicatorColor: fg.withValues(alpha: 0.12),
        iconTheme: WidgetStatePropertyAll(IconThemeData(color: fg)),
      ),
      dividerTheme: DividerThemeData(color: fg.withValues(alpha: 0.12)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: fg,
        foregroundColor: bg,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Gox',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  bool? granted;
  int tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
    Trash.purgeOld(); // 30 günden eski çöp öğelerini sil
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Ayarlardan dönünce izni yeniden kontrol et
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final ok = await Permission.manageExternalStorage.isGranted;
    if (mounted) setState(() => granted = ok);
  }

  Future<void> _ask() async {
    await Permission.manageExternalStorage.request();
    await Permission.storage.request();
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    if (granted == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (granted == false) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GoxLogo(size: 72),
                const SizedBox(height: 24),
                const Text(
                  'Gox dosyalarını gösterebilmek için '
                  '"Tüm dosyalara erişim" iznine ihtiyaç duyar.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(onPressed: _ask, child: const Text('İzin ver')),
                TextButton(
                  onPressed: () => openAppSettings(),
                  child: const Text('Ayarları aç'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: [
          const GalleryPage(),
          BrowserPage(root: storageRoot),
          const TrashPage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            selectedIcon: Icon(Icons.photo_library),
            label: 'Galeri',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder),
            label: 'Dosyalar',
          ),
          NavigationDestination(
            icon: Icon(Icons.delete_outline),
            selectedIcon: Icon(Icons.delete),
            label: 'Çöp kutusu',
          ),
        ],
      ),
    );
  }
}
