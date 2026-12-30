import 'package:material_ui/material_ui.dart';

import '../models/printer_config.dart';
import '../services/github_slicer_service.dart';
import '../services/slicer_api_service.dart';

class SettingsScreen extends StatefulWidget {
  final PrinterConfig config;
  final GithubSlicerService githubSlicer;
  final SlicerApiService slicerApi;
  final Future<void> Function(PrinterConfig updated) onSave;
  final Future<void> Function(PrinterConfig config) onReconnectPrinter;

  const SettingsScreen({
    super.key,
    required this.config,
    required this.githubSlicer,
    required this.slicerApi,
    required this.onSave,
    required this.onReconnectPrinter,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _ipController;
  late final TextEditingController _serialController;
  late final TextEditingController _accessCodeController;
  late String _slicerMode;
  late final TextEditingController _githubRepoController;
  late final TextEditingController _githubTokenController;
  late final TextEditingController _slicerUrlController;
  late final TextEditingController _slicerTokenController;

  bool _testingSlicer = false;
  String? _testMessage;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    _ipController = TextEditingController(text: widget.config.ip);
    _serialController = TextEditingController(text: widget.config.serial);
    _accessCodeController = TextEditingController(text: widget.config.accessCode);
    _slicerMode = widget.config.usesGithubSlicer
        ? PrinterConfig.slicerModeGithub
        : PrinterConfig.slicerModeHttp;
    _githubRepoController = TextEditingController(text: widget.config.githubRepo);
    _githubTokenController = TextEditingController(text: widget.config.githubToken);
    _slicerUrlController = TextEditingController(text: widget.config.slicerUrl);
    _slicerTokenController = TextEditingController(text: widget.config.slicerToken);
  }

  @override
  void dispose() {
    _ipController.dispose();
    _serialController.dispose();
    _accessCodeController.dispose();
    _githubRepoController.dispose();
    _githubTokenController.dispose();
    _slicerUrlController.dispose();
    _slicerTokenController.dispose();
    super.dispose();
  }

  PrinterConfig _currentFormConfig() => PrinterConfig(
        ip: _ipController.text.trim(),
        serial: _serialController.text.trim(),
        accessCode: _accessCodeController.text.trim(),
        slicerMode: _slicerMode,
        githubRepo: _githubRepoController.text.trim(),
        githubToken: _githubTokenController.text.trim(),
        slicerUrl: _slicerUrlController.text.trim().replaceAll(RegExp(r'/+$'), ''),
        slicerToken: _slicerTokenController.text.trim(),
      );

  Future<void> _save() async {
    final updated = _currentFormConfig();
    await widget.onSave(updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Settings saved')),
    );
  }

  Future<void> _testSlicer() async {
    final cfg = _currentFormConfig();
    if (!cfg.isSlicerConfigured) {
      setState(() {
        _testOk = false;
        _testMessage = cfg.usesGithubSlicer
            ? 'Enter your GitHub repo and token first.'
            : 'Enter your slicer server URL first.';
      });
      return;
    }
    setState(() {
      _testingSlicer = true;
      _testMessage = cfg.usesGithubSlicer
          ? 'Checking GitHub slice workflow…'
          : 'Contacting slicer API…';
    });
    try {
      final String resolved;
      if (cfg.usesGithubSlicer) {
        resolved = await widget.githubSlicer.checkAccess(
          repo: cfg.githubRepo,
          token: cfg.githubToken,
        );
      } else {
        final info = await widget.slicerApi.checkHealth(
          cfg.slicerUrl,
          token: cfg.slicerToken,
        );
        resolved =
            'OK · ${info['slicer']} ${info['version']} · Default plate: ${info['default_bed_type']}';
      }
      if (!mounted) return;
      setState(() {
        _testingSlicer = false;
        _testOk = true;
        _testMessage = resolved;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testingSlicer = false;
        _testOk = false;
        _testMessage = 'Failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isGithub = _slicerMode == PrinterConfig.slicerModeGithub;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Bambu Lab X1C (LAN Only + Developer Mode)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _ipController,
          decoration: const InputDecoration(
            labelText: 'Printer IP address',
            hintText: '192.168.1.50',
            border: OutlineInputBorder(),
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _serialController,
          decoration: const InputDecoration(
            labelText: 'Printer Serial Number',
            hintText: '00M09A...',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _accessCodeController,
          decoration: const InputDecoration(
            labelText: 'LAN Access Code',
            hintText: '8-character code',
            border: OutlineInputBorder(),
          ),
          obscureText: true,
        ),
        const SizedBox(height: 20),
        const Text(
          'Cloud Headless Slicer',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: PrinterConfig.slicerModeGithub,
              label: Text('GitHub (Free)'),
              icon: Icon(Icons.cloud_outlined),
            ),
            ButtonSegment(
              value: PrinterConfig.slicerModeHttp,
              label: Text('HTTP API'),
              icon: Icon(Icons.dns_outlined),
            ),
          ],
          selected: {_slicerMode},
          onSelectionChanged: (s) => setState(() {
            _slicerMode = s.first;
            _testMessage = null;
          }),
        ),
        const SizedBox(height: 10),
        if (isGithub) ...[
          TextField(
            controller: _githubRepoController,
            decoration: const InputDecoration(
              labelText: 'GitHub Repository (owner/repo)',
              hintText: PrinterConfig.defaultGithubRepo,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _githubTokenController,
            decoration: const InputDecoration(
              labelText: 'GitHub Personal Access Token',
              helperText: 'Classic token (repo + workflow) or fine-grained (Contents & Actions: Read/Write)',
              border: OutlineInputBorder(),
            ),
            obscureText: true,
          ),
        ] else ...[
          TextField(
            controller: _slicerUrlController,
            decoration: const InputDecoration(
              labelText: 'Slicer API URL',
              hintText: 'https://your-slicer-host.example.com',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _slicerTokenController,
            decoration: const InputDecoration(
              labelText: 'API Key / Token (optional)',
              border: OutlineInputBorder(),
            ),
            obscureText: true,
          ),
        ],
        const SizedBox(height: 14),
        if (_testMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _testOk ? const Color(0xFF0F2A1D) : const Color(0xFF2D1619),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _testOk ? const Color(0xFF00AE42) : Colors.redAccent,
              ),
            ),
            child: Text(_testMessage!, style: const TextStyle(fontSize: 12.5)),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _testingSlicer ? null : _testSlicer,
                icon: const Icon(Icons.cloud_done_outlined),
                label: const Text('Test Slicer'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final cfg = _currentFormConfig();
                  await widget.onSave(cfg);
                  await widget.onReconnectPrinter(cfg);
                },
                icon: const Icon(Icons.wifi),
                label: const Text('Reconnect X1C'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _save,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF00AE42),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: const Text('Save Settings'),
        ),
      ],
    );
  }
}
