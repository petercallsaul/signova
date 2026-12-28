import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../core/test_numbers.dart';
import 'app.dart';
import 'theme.dart';

/// The numbers for the response time test and the online log test.
class NumbersPage extends StatelessWidget {
  const NumbersPage({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Test numbers')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final text = Theme.of(context).textTheme;
          final n = model.numbers;
          final start = model.settings.testStart;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Text(
                start == null
                    ? 'Everything in the history, without practice.'
                    : 'Since ${_clock(context, start)}.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 16),
              _Row('Words from the glove', '${n.words}'),
              _Row('Word on the screen', _mean(n.shown), note: _longest(n.shown)),
              _Row('Speech starts', _mean(n.speech), note: _longest(n.speech)),
              _Row(
                'Saved online',
                n.toSave == 0 ? '--' : '${(100 * n.saved / n.toSave).round()}%',
                note: n.toSave == 0
                    ? null
                    : '${n.saved} of ${n.toSave}${n.waiting == 0 ? '' : ', ${n.waiting} still waiting'}',
              ),
              const SizedBox(height: 16),
              Text(
                'These times are only the phone\'s part. They start when the word reaches the phone. '
                'The half second of holding still and the Bluetooth link come before that, so film '
                'the glove and the phone together to measure the full response time.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () {
                  final before = model.settings.testStart;
                  model.change((s) => s.testStart = DateTime.now());
                  showUndo(
                    context,
                    'Counting starts from zero',
                    () => model.change((s) => s.testStart = before),
                  );
                },
                child: const Text('Start a new test'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  final saved = await model.saveHistoryFile();
                  if (saved && context.mounted) showNote(context, 'The table is saved.');
                },
                child: const Text('Save every reading (CSV)'),
              ),
            ],
          );
        },
      ),
    ),
  );

  static String _mean(Times t) => t.isEmpty ? '--' : '${t.mean.round()} ms';
  static String? _longest(Times t) =>
      t.isEmpty ? null : 'Mean of ${t.ms.length}. The longest is ${t.longest} ms.';

  static String _clock(BuildContext context, DateTime time) {
    final l = MaterialLocalizations.of(context);
    return '${l.formatMediumDate(time)}, ${l.formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
  }
}

class _Row extends StatelessWidget {
  const _Row(this.name, this.value, {this.note});
  final String name;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: SignovaColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: text.bodyLarge),
                if (note != null) Text(note!, style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(value, style: text.titleLarge!.copyWith(fontFeatures: steadyNumbers)),
        ],
      ),
    );
  }
}

/// The raw lines, to find out if a problem is in the glove or in the app.
class GloveMessagesPage extends StatelessWidget {
  const GloveMessagesPage({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Glove messages'),
      actions: [
        IconButton(
          tooltip: 'Copy all',
          icon: const Icon(Icons.copy_outlined),
          onPressed: () {
            final all = model.gloveLines.map((l) => '${_time(l.$1)}  ${l.$2}').join('\n');
            Clipboard.setData(ClipboardData(text: all));
            showNote(context, 'Copied');
          },
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final text = Theme.of(context).textTheme;
          final lines = model.gloveLines.toList();
          if (lines.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Text(
                  'Nothing yet. A connected glove sends its battery every 10 seconds.',
                  textAlign: TextAlign.center,
                  style: text.bodyLarge!.copyWith(color: SignovaColors.quiet),
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            itemCount: lines.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${_time(lines[i].$1)}   ',
                      style: const TextStyle(color: SignovaColors.quiet),
                    ),
                    TextSpan(text: lines[i].$2),
                  ],
                ),
                style: text.bodyMedium!.copyWith(fontFamily: 'monospace', fontSize: 14),
              ),
            ),
          );
        },
      ),
    ),
  );

  static String _time(DateTime t) => t.toIso8601String().substring(11, 23);
}
