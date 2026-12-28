import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../services/glove_link.dart';
import 'theme.dart';

/// Opens the sheet to choose, change or disconnect the glove.
void showConnectSheet(BuildContext context, AppModel model) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => ConnectSheet(model: model),
);

class ConnectSheet extends StatefulWidget {
  const ConnectSheet({super.key, required this.model});
  final AppModel model;

  @override
  State<ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<ConnectSheet> with WidgetsBindingObserver {
  AppModel get model => widget.model;
  late final BluetoothPort bluetooth = model.bluetooth;

  /// Null while we are still asking the phone.
  BluetoothState? _state;
  List<GloveDevice> _devices = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Look again when the user comes back from the phone's settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _look();
  }

  Future<void> _look() async {
    var devices = const <GloveDevice>[];
    var state = await bluetooth.state();
    if (state == BluetoothState.ready) {
      devices = await bluetooth.pairedDevices();
      // The probable gloves first, then the other serial devices, then the rest.
      int place(GloveDevice d) => d.looksLikeGlove ? 0 : (d.isSerial ? 1 : 2);
      devices = devices.toList()
        ..sort((a, b) {
          final byPlace = place(a).compareTo(place(b));
          return byPlace != 0 ? byPlace : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    }
    if (!mounted) return;
    setState(() {
      _state = state;
      _devices = devices;
    });
  }

  Future<void> _allow() async {
    await bluetooth.askPermission();
    await _look();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: model.glove.state == LinkState.disconnected ? _choose(context) : _current(context),
      ),
    ),
  );

  /// While connected, or while the app is trying to connect.
  List<Widget> _current(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final glove = model.glove;
    final name = glove.glove?.name ?? 'the glove';
    final (title, help) = switch (glove.state) {
      LinkState.connected => (
        'Connected to $name',
        'The app connects again by itself if the glove goes out of range.',
      ),
      LinkState.connecting => ('Connecting to $name', 'This can take a few seconds.'),
      _ => (
        'Looking for $name',
        'The glove did not answer. Check that it is on, that the HC-05 blinks, and that no other '
            'phone or app is connected to it. The app keeps trying.',
      ),
    };
    return [
      Text(title, style: text.titleLarge),
      const SizedBox(height: 6),
      Text(help, style: text.bodyMedium),
      const SizedBox(height: 20),
      OutlinedButton(
        onPressed: () async {
          await model.disconnect();
          await _look();
        },
        child: Text(glove.isConnected ? 'Disconnect' : 'Stop trying'),
      ),
    ];
  }

  List<Widget> _choose(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return switch (_state) {
      null => const [SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))],
      BluetoothState.missing => [
        Text('This phone has no Bluetooth', style: text.titleLarge),
        const SizedBox(height: 6),
        Text('The glove needs a phone with Bluetooth.', style: text.bodyMedium),
        ..._practice(),
      ],
      BluetoothState.noPermission => [
        Text('Allow Bluetooth', style: text.titleLarge),
        const SizedBox(height: 6),
        Text(
          'Android asks for "Nearby devices". Signova uses it only to talk to the glove.',
          style: text.bodyMedium,
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _allow, child: const Text('Allow')),
        ..._practice(),
      ],
      BluetoothState.off => [
        Text('Bluetooth is off', style: text.titleLarge),
        const SizedBox(height: 6),
        Text('Switch it on to connect the glove.', style: text.bodyMedium),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () async {
            await bluetooth.askTurnOn();
            await _look();
          },
          child: const Text('Switch on Bluetooth'),
        ),
        ..._practice(),
      ],
      BluetoothState.ready => [
        Text('Choose your glove', style: text.titleLarge),
        const SizedBox(height: 6),
        Text(
          _devices.isEmpty
              ? 'No paired devices yet. Switch the glove on, open the phone\'s Bluetooth settings and '
                    'pair HC-05. The PIN is 1234 or 0000. Then come back here.'
              : 'It is usually called HC-05. If it is missing, pair it in the phone\'s settings first '
                    '(PIN 1234 or 0000).',
          style: text.bodyMedium,
        ),
        const SizedBox(height: 12),
        for (final device in _devices)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              device.looksLikeGlove ? Icons.sign_language : Icons.bluetooth,
              color: device.looksLikeGlove ? SignovaColors.navy : SignovaColors.quiet,
            ),
            title: Text(device.name, style: text.titleMedium),
            subtitle: Text(device.address, style: text.bodySmall!.copyWith(fontFeatures: steadyNumbers)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).pop();
              model.connect(device);
            },
          ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: bluetooth.openSettings, child: const Text('Pair a new glove')),
        ..._practice(),
      ],
    };
  }

  List<Widget> _practice() => [
    if (!model.practice) ...[
      const SizedBox(height: 4),
      TextButton(
        onPressed: () {
          Navigator.of(context).pop();
          model.startPractice();
        },
        child: const Text('Try without the glove'),
      ),
    ],
  ];
}
