import 'package:material_ui/material_ui.dart';

import 'models/printer_config.dart';
import 'models/sliced_file.dart';
import 'screens/files_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/slice_screen.dart';
import 'services/bambu_mqtt_service.dart';
import 'services/file_library_service.dart';
import 'services/ftps_service.dart';
import 'services/github_slicer_service.dart';
import 'services/slicer_api_service.dart';
import 'widgets/printer_status_bar.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const X1cMobilePrintApp());
}

class X1cMobilePrintApp extends StatelessWidget {
  const X1cMobilePrintApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'X1C Mobile Print',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00AE42),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF101318),
      ),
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
  final _library = FileLibraryService();
  final _githubSlicer = GithubSlicerService();
  final _slicerApi = SlicerApiService();
  final _mqtt = BambuMqttService();
  final _ftps = FtpsService();
  final _sliceScreenKey = GlobalKey<SliceScreenState>();

  PrinterConfig _config = const PrinterConfig();
  List<SlicedFile> _files = [];
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final config = await _library.loadConfig();
    final files = await _library.loadFiles();
    if (!mounted) return;
    setState(() {
      _config = config;
      _files = files;
    });
    if (config.isPrinterConfigured) {
      await _mqtt.connect(config);
    }
  }

  Future<void> _saveConfig(PrinterConfig updated) async {
    await _library.saveConfig(updated);
    if (!mounted) return;
    setState(() => _config = updated);
  }

  Future<void> _deleteFile(SlicedFile file) async {
    await _library.deleteFile(file);
    final refreshed = await _library.loadFiles();
    if (!mounted) return;
    setState(() => _files = refreshed);
  }

  @override
  void dispose() {
    _mqtt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('X1C Mobile Print'),
        backgroundColor: const Color(0xFF16191E),
        elevation: 0,
      ),
      body: Column(
        children: [
          ListenableBuilder(
            listenable: _mqtt,
            builder: (_, _) => PrinterStatusBar(
              state: _mqtt.state,
              onReconnect: () => _mqtt.connect(_config),
              onPause: () {
                try {
                  _mqtt.pausePrint();
                } catch (_) {}
              },
              onResume: () {
                try {
                  _mqtt.resumePrint();
                } catch (_) {}
              },
              onStop: () {
                try {
                  _mqtt.stopPrint();
                } catch (_) {}
              },
              onTrayTap: (tray) {
                setState(() => _tabIndex = 0);
                _sliceScreenKey.currentState?.selectAmsTray(tray);
              },
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: [
                ListenableBuilder(
                  listenable: _mqtt,
                  builder: (_, _) => SliceScreen(
                    key: _sliceScreenKey,
                    config: _config,
                    printerState: _mqtt.state,
                    githubSlicer: _githubSlicer,
                    slicerApi: _slicerApi,
                    library: _library,
                    onSlicedSaved: (saved) {
                      setState(() {
                        _files = [saved, ..._files];
                        _tabIndex = 1;
                      });
                    },
                  ),
                ),
                FilesScreen(
                  files: _files,
                  config: _config,
                  mqtt: _mqtt,
                  ftps: _ftps,
                  onDelete: _deleteFile,
                ),
                SettingsScreen(
                  config: _config,
                  githubSlicer: _githubSlicer,
                  slicerApi: _slicerApi,
                  onSave: _saveConfig,
                  onReconnectPrinter: (cfg) => _mqtt.connect(cfg),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.layers), label: 'Slice'),
          NavigationDestination(icon: Icon(Icons.folder), label: 'Files'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
