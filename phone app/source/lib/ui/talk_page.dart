import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../core/alerts.dart';
import '../core/sentence_book.dart';
import '../services/glove_link.dart';
import 'connect_sheet.dart';
import 'sentence_panel.dart';
import 'settings_page.dart';
import 'theme.dart';

/// The main screen.
class TalkPage extends StatelessWidget {
  const TalkPage({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final alerts = model.alerts;
    final inUse = model.practice || model.glove.state != LinkState.disconnected;
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          // Fills the screen. Scrolls only when the text is very large or the phone very small.
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(model: model),
                    if (alerts.isNotEmpty) _AlertStrip(model: model, alert: alerts.first),
                    if (model.practice) _PracticeStrip(model: model),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: SentencePanel(model: model),
                      ),
                    ),
                    if (model.practice) _PracticeButtons(model: model),
                    if (inUse) _Controls(model: model) else const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void _openSettings(BuildContext context, AppModel model) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SettingsPage(model: model)));

class _Header extends StatelessWidget {
  const _Header({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Signova',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineMedium!.copyWith(color: SignovaColors.navy),
              ),
            ),
            if (model.battery?.isMeasured ?? false) _BatteryLabel(model: model),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => _openSettings(context, model),
            ),
          ],
        ),
        _ConnectionButton(model: model),
      ],
    ),
  );
}

/// Red below 3.6 V. The rules are in core/battery.dart.
class _BatteryLabel extends StatelessWidget {
  const _BatteryLabel({required this.model});
  final AppModel model;

  static const _icons = [
    Icons.battery_alert,
    Icons.battery_2_bar,
    Icons.battery_4_bar,
    Icons.battery_5_bar,
    Icons.battery_full,
  ];

  @override
  Widget build(BuildContext context) {
    final battery = model.battery!;
    final color = battery.isLow ? SignovaColors.bad : SignovaColors.quiet;
    return Semantics(
      label: 'Glove battery ${battery.label}${battery.isLow ? ', low' : ''}',
      excludeSemantics: true,
      child: Row(
        children: [
          Icon(_icons[battery.bars], size: 20, color: color),
          const SizedBox(width: 2),
          Text(
            battery.label,
            style: Theme.of(context).textTheme.labelMedium!
                .copyWith(color: color, fontFeatures: steadyNumbers),
          ),
        ],
      ),
    );
  }
}

/// Shows the state of the connection. Opens the sheet to connect or disconnect.
class _ConnectionButton extends StatelessWidget {
  const _ConnectionButton({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final glove = model.glove;
    final name = glove.glove?.name ?? '';
    final (text, color) = switch (glove.state) {
      LinkState.connected => ('Connected to $name', SignovaColors.good),
      LinkState.connecting => ('Connecting to $name', SignovaColors.quiet),
      LinkState.retrying => ('Looking for $name', SignovaColors.warnText),
      LinkState.disconnected => ('Glove not connected', SignovaColors.quiet),
    };
    final busy = glove.state == LinkState.connecting || glove.state == LinkState.retrying;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showConnectSheet(context, model),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 14,
              child: busy
                  ? CircularProgressIndicator(strokeWidth: 2, color: color)
                  : Icon(glove.isConnected ? Icons.circle : Icons.circle_outlined, size: 12, color: color),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall!.copyWith(color: color),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.expand_more, size: 20, color: SignovaColors.quiet),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// The most urgent warning. The rules are in core/alerts.dart.
class _AlertStrip extends StatelessWidget {
  const _AlertStrip({required this.model, required this.alert});
  final AppModel model;
  final Alert alert;

  @override
  Widget build(BuildContext context) {
    final urgent = alert.kind == AlertKind.batteryLow || alert.kind == AlertKind.soundOff;
    final front = urgent ? SignovaColors.bad : SignovaColors.warnText;
    final text = Theme.of(context).textTheme;
    final (label, action) = switch (alert.kind) {
      AlertKind.bluetoothOff => ('Switch on', model.fixBluetooth),
      AlertKind.bluetoothNotAllowed => ('Allow', model.fixBluetooth),
      AlertKind.noVoice || AlertKind.voiceNeedsInternet => ('Open', model.phone.openVoiceSettings),
      AlertKind.wrongKey || AlertKind.noFeed => ('Settings', () => _openSettings(context, model)),
      _ => (null, null),
    };
    return Semantics(
      liveRegion: true,
      child: _Strip(
        icon: Icons.warning_amber_rounded,
        front: front,
        back: urgent ? SignovaColors.badBack : SignovaColors.warnBack,
        button: label == null ? null : (label, action!),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(alert.title, style: text.titleSmall!.copyWith(color: front)),
            Text(alert.help, style: text.bodySmall!.copyWith(color: front)),
          ],
        ),
      ),
    );
  }
}

/// Always on the screen in practice, so nobody mistakes the buttons for the glove.
class _PracticeStrip extends StatelessWidget {
  const _PracticeStrip({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => _Strip(
    icon: Icons.touch_app_outlined,
    front: SignovaColors.warnText,
    back: SignovaColors.warnBack,
    button: ('End', model.stopPractice),
    child: Text(
      'Practice: signs come from the buttons, not from the glove.',
      style: Theme.of(context).textTheme.titleSmall!.copyWith(color: SignovaColors.warnText),
    ),
  );
}

class _Strip extends StatelessWidget {
  const _Strip({
    required this.icon,
    required this.front,
    required this.back,
    required this.child,
    this.button,
  });
  final IconData icon;
  final Color front;
  final Color back;
  final Widget child;
  final (String, VoidCallback)? button;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
    decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        Icon(icon, color: front),
        const SizedBox(width: 12),
        Expanded(child: child),
        if (button case (final label, final action))
          TextButton(
            style: TextButton.styleFrom(foregroundColor: front),
            onPressed: action,
            child: Text(label),
          )
        else
          const SizedBox(width: 8),
      ],
    ),
  );
}

/// The buttons at the bottom, close to the thumb.
class _Controls extends StatelessWidget {
  const _Controls({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final empty = model.builder.signs.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!model.settings.wordByWord) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: empty ? null : model.clearSigns,
                    child: const Text('Clear'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: empty ? null : model.speakNow,
                    child: const Text('Speak now'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Whole sentences')),
              ButtonSegment(value: true, label: Text('Word by word')),
            ],
            selected: {model.settings.wordByWord},
            onSelectionChanged: (choice) => model.setWordByWord(choice.single),
          ),
        ],
      ),
    );
  }
}

class _PracticeButtons extends StatelessWidget {
  const _PracticeButtons({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 164,
    child: GridView.count(
      scrollDirection: Axis.horizontal,
      crossAxisCount: 3,
      childAspectRatio: 0.38,
      mainAxisSpacing: 8,
      crossAxisSpacing: 4,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      children: [
        for (final sign in SentenceBook.knownSigns)
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: SignovaColors.surface,
              side: const BorderSide(color: SignovaColors.line),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(48, 48),
            ),
            onPressed: () => model.practiceSign(sign),
            child: FittedBox(child: Text(sign)),
          ),
      ],
    ),
  );
}
