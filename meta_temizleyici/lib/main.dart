import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/instagram.dart';
import 'screens/cleaner_screen.dart';
import 'screens/downloader_screen.dart';
import 'services/cleaner_controller.dart';
import 'services/downloader_controller.dart';
import 'services/share_receiver.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ShareReceiver.init();
  runApp(const MetaTemizleyiciApp());
}

class MetaTemizleyiciApp extends StatelessWidget {
  const MetaTemizleyiciApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF2E7D6B), brightness: b),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
        );
    return MaterialApp(
      title: 'Meta Temizleyici',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _cleaner = CleanerController();
  final _downloader = DownloaderController();
  StreamSubscription<SharedPayload>? _shareSub;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _shareSub = ShareReceiver.stream.listen(_handleShare);
    ShareReceiver.initial().then((p) {
      if (p != null) _handleShare(p);
    });
  }

  void _handleShare(SharedPayload p) {
    if (p.files.isNotEmpty) {
      setState(() => _tab = 0);
      _cleaner.addPaths(p.files);
      return;
    }
    final link = p.text == null ? null : InstagramFetcher.findLink(p.text!);
    if (link != null && InstagramFetcher.shortcodeOf(link) != null) {
      setState(() => _tab = 1);
      _downloader.start(link);
    } else if (p.text != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Paylaşılan metinde Instagram bağlantısı yok.')));
    }
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    _cleaner.dispose();
    _downloader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          CleanerScreen(controller: _cleaner),
          DownloaderScreen(controller: _downloader),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.cleaning_services_outlined),
            selectedIcon: Icon(Icons.cleaning_services),
            label: 'Temizle',
          ),
          NavigationDestination(
            icon: Icon(Icons.download_outlined),
            selectedIcon: Icon(Icons.download),
            label: 'Reels İndir',
          ),
        ],
      ),
    );
  }
}
