import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../core/settings.dart';
import '../core/utterance.dart';
import '../services/cloud_log.dart';
import '../services/speaker.dart';
import 'numbers_page.dart';
import 'theme.dart';

const appVersion = '1.0.0';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: model,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const _Title('Speech'),
            _SliderRow(
              title: 'Pause before speaking',
              value: model.settings.pauseSeconds,
              label: '${model.settings.pauseSeconds.toStringAsFixed(1)} s',
              min: 1,
              max: 4,
              divisions: 6,
              onDone: (v) => model.change((s) => s.pauseSeconds = v),
            ),
            _SliderRow(
              title: 'Voice speed',
              value: model.settings.voiceSpeed,
              label: '${(model.settings.voiceSpeed * 100).round()}%',
              min: 0.5,
              max: 1.5,
              divisions: 10,
              onDone: (v) {
                model.change((s) => s.voiceSpeed = v);
                model.speaker.say('I want to see a doctor.');
              },
            ),
            ListTile(
              title: const Text('Phone voice'),
              subtitle: Text(switch (model.speaker.state) {
                VoiceState.starting => 'Starting',
                VoiceState.ready => 'English, works without internet',
                VoiceState.needsInternet => 'English, but it needs the internet',
                VoiceState.missing => 'No English voice on this phone',
              }),
              trailing: const Icon(Icons.open_in_new, size: 20),
              onTap: model.phone.openVoiceSettings,
            ),
            const _Title('Adafruit IO'),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Text('Save online'),
              subtitle: const Text(
                'Sends every word or sentence to your feed. Without internet it waits, and is sent later.',
              ),
              value: model.settings.saveOnline,
              onChanged: (on) => model.change((s) => s.saveOnline = on),
            ),
            if (model.settings.saveOnline) _AccountForm(model: model),
            const _Title('Phone'),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Text('Vibrate for each word'),
              value: model.settings.vibrate,
              onChanged: (on) => model.change((s) => s.vibrate = on),
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: const Text('Keep the screen on'),
              value: model.settings.keepScreenOn,
              onChanged: (on) => model.change((s) => s.keepScreenOn = on),
            ),
            const _Title('Tests'),
            ListTile(
              title: const Text('Test numbers'),
              subtitle: const Text('Response times and the online log'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(context, NumbersPage(model: model)),
            ),
            ListTile(
              title: const Text('Glove messages'),
              subtitle: const Text('The lines exactly as the glove sends them'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(context, GloveMessagesPage(model: model)),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text('Signova $appVersion', style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
      ),
    ),
  );

  void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall!.copyWith(color: SignovaColors.teal)),
  );
}

/// Saves only when the finger leaves the slider.
class _SliderRow extends StatefulWidget {
  const _SliderRow({
    required this.title,
    required this.value,
    required this.label,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onDone,
  });

  final String title;
  final double value;
  final String label;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onDone;

  @override
  State<_SliderRow> createState() => _SliderRowState();
}

class _SliderRowState extends State<_SliderRow> {
  double? _moving;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(widget.title, style: text.bodyLarge)),
              Text(
                _moving == null ? widget.label : _labelFor(_moving!),
                style: text.titleSmall!.copyWith(fontFeatures: steadyNumbers),
              ),
            ],
          ),
          Slider(
            value: _moving ?? widget.value,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            label: widget.title,
            semanticFormatterCallback: _labelFor,
            onChanged: (v) => setState(() => _moving = v),
            onChangeEnd: (v) {
              setState(() => _moving = null);
              widget.onDone(v);
            },
          ),
        ],
      ),
    );
  }

  String _labelFor(double v) =>
      widget.label.endsWith('%') ? '${(v * 100).round()}%' : '${v.toStringAsFixed(1)} s';
}

class _AccountForm extends StatefulWidget {
  const _AccountForm({required this.model});
  final AppModel model;

  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  AppModel get model => widget.model;
  Settings get _settings => model.settings;
  late final _username = TextEditingController(text: _settings.aioUsername);
  late final _feed = TextEditingController(text: _settings.aioFeed);
  late final _key = TextEditingController(text: _settings.aioKey);
  bool _showKey = false;
  bool _checking = false;

  /// The answer of the last check. Null before the first one.
  String? _answer;
  bool _good = false;
  bool _canCreate = false;

  @override
  void dispose() {
    _username.dispose();
    _feed.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _check({bool create = false}) async {
    FocusScope.of(context).unfocus();
    final account = CloudAccount(
      username: _username.text.trim(),
      feed: _feed.text.trim().toLowerCase(),
      key: _key.text.trim(),
    );
    if (!account.isComplete) {
      setState(() {
        _good = _canCreate = false;
        _answer = 'Fill in the username, the feed and the key.';
      });
      return;
    }
    model.change((s) {
      s.aioUsername = account.username;
      s.aioFeed = account.feed;
      s.aioKey = account.key;
    });
    setState(() => _checking = true);
    var problem = create ? await model.cloud.createFeed(account) : null;
    problem ??= await model.cloud.check(account);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _good = problem == null;
      _canCreate = problem == CloudState.noFeed;
      _answer = switch (problem) {
        null => 'Connected. New words are saved in "${account.feed}".',
        CloudState.wrongKey => 'Adafruit IO refused the username or the key.',
        CloudState.noFeed => 'There is no feed called "${account.feed}" yet.',
        CloudState.offline => 'No internet. Saved, and checked when you try again.',
        CloudState.tooFast => 'Adafruit IO asks to wait a minute. Then try again.',
        _ => 'Adafruit IO has a problem right now. Try again later.',
      };
    });
    if (_good) model.cloud.wake();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final waiting = model.history.where((u) => u.online == Online.waiting).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _username,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Adafruit IO username'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: !_showKey,
            decoration: InputDecoration(
              labelText: 'Adafruit IO key',
              helperText: 'On io.adafruit.com, tap the key symbol. It is stored encrypted on this phone.',
              suffixIcon: IconButton(
                tooltip: _showKey ? 'Hide the key' : 'Show the key',
                icon: Icon(_showKey ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _feed,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Feed'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _checking ? null : _check,
            child: Text(_checking ? 'Checking' : 'Save and check'),
          ),
          if (_answer != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _answer!,
                  style: text.titleSmall!.copyWith(color: _good ? SignovaColors.good : SignovaColors.bad),
                ),
              ),
            ),
          if (_canCreate)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: _checking ? null : () => _check(create: true),
                child: const Text('Make this feed'),
              ),
            ),
          if (waiting > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('$waiting waiting to be sent', style: text.bodySmall),
            ),
        ],
      ),
    );
  }
}
