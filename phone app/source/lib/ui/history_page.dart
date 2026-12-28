import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../core/utterance.dart';
import 'app.dart';
import 'sentence_panel.dart' show onlineText;
import 'theme.dart';

/// Everything the phone has said, newest first.
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final history = model.history;
    final waiting = history.where((u) => u.online == Online.waiting).length;
    return Column(
      children: [
        AppBar(
          title: const Text('History'),
          actions: [
            if (history.isNotEmpty)
              PopupMenuButton<VoidCallback>(
                tooltip: 'More',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(value: () => _save(context), child: const Text('Save as a table (CSV)')),
                  PopupMenuItem(value: () => _clear(context, waiting), child: const Text('Clear history')),
                ],
              ),
          ],
        ),
        if (waiting > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                const Icon(Icons.cloud_upload_outlined, size: 18, color: SignovaColors.warnText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$waiting waiting to be saved online',
                    style: Theme.of(context).textTheme.labelMedium!.copyWith(color: SignovaColors.warnText),
                  ),
                ),
              ],
            ),
          ),
        Expanded(child: history.isEmpty ? const _Empty() : _list(context, history)),
      ],
    );
  }

  Widget _list(BuildContext context, List<Utterance> history) => ListView.builder(
    padding: const EdgeInsets.only(bottom: 16),
    itemCount: history.length,
    itemBuilder: (context, i) {
      final said = history[i];
      final newDay = i == 0 || !DateUtils.isSameDay(history[i - 1].time, said.time);
      final row = _HistoryRow(key: ObjectKey(said), model: model, said: said);
      if (!newDay) return row;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(
              _day(context, said.time),
              style: Theme.of(context).textTheme.labelMedium!.copyWith(color: SignovaColors.quiet),
            ),
          ),
          row,
        ],
      );
    },
  );

  static String _day(BuildContext context, DateTime time) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(time, now)) return 'Today';
    if (DateUtils.isSameDay(time, DateTime(now.year, now.month, now.day - 1))) return 'Yesterday';
    return MaterialLocalizations.of(context).formatFullDate(time);
  }

  Future<void> _save(BuildContext context) async {
    final saved = await model.saveHistoryFile();
    if (saved && context.mounted) showNote(context, 'The table is saved.');
  }

  void _clear(BuildContext context, int waiting) {
    final undo = model.clearHistory();
    showUndo(
      context,
      waiting == 0 ? 'History cleared' : 'History cleared, with $waiting not saved online',
      undo,
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Text(
        'What the phone says is kept here.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: SignovaColors.quiet),
      ),
    ),
  );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({super.key, required this.model, required this.said});
  final AppModel model;
  final Utterance said;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final mark = switch (said.online) {
      _ when said.practice => ', practice',
      Online.waiting => ', waiting to be saved online',
      Online.refused => ', refused by Adafruit IO',
      _ => '',
    };
    return ListTile(
      title: Text(said.english, style: text.titleMedium),
      subtitle: Text(
        '${_time(context, said.time)}  ${said.signText}$mark',
        style: text.bodySmall!.copyWith(fontFeatures: steadyNumbers),
      ),
      trailing: IconButton(
        tooltip: 'Say it again',
        icon: const Icon(Icons.volume_up_outlined),
        onPressed: () => model.sayAgain(said),
      ),
      onTap: () => _details(context),
    );
  }

  static String _time(BuildContext context, DateTime time) => MaterialLocalizations.of(context)
      .formatTimeOfDay(
        TimeOfDay.fromDateTime(time),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );

  /// The numbers behind the sentence.
  void _details(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      final text = Theme.of(sheet).textTheme;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.paddingOf(sheet).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(said.english, style: text.titleLarge),
            const SizedBox(height: 4),
            Text(said.practice ? 'Practice, not from the glove' : onlineText(said), style: text.bodySmall),
            const SizedBox(height: 16),
            if (!said.practice) SignNumbers(signs: said.signs),
            if (said.speechMs != null) ...[
              const SizedBox(height: 12),
              Text('Speech started after ${said.speechMs} ms.', style: text.bodyMedium),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => model.sayAgain(said),
              icon: const Icon(Icons.volume_up_outlined),
              label: const Text('Say it again'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: said.english));
                      Navigator.of(sheet).pop();
                      showNote(context, 'Copied');
                    },
                    child: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: SignovaColors.bad),
                    onPressed: () {
                      Navigator.of(sheet).pop();
                      showUndo(context, 'Deleted', model.deleteFromHistory(said));
                    },
                    child: const Text('Delete'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

/// What the glove sent for each sign, and how fast it was on the screen.
class SignNumbers extends StatelessWidget {
  const SignNumbers({super.key, required this.signs});
  final List<SignRecord> signs;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final number = text.titleSmall!.copyWith(fontFeatures: steadyNumbers);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in signs) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.sign, style: text.titleSmall),
                      Text(
                        [
                          if (s.decisionMs != null) 'Decided in ${s.decisionMs} ms',
                          if (s.shownMs != null) 'on the screen after ${s.shownMs} ms',
                        ].join(', '),
                        style: text.bodySmall!.copyWith(fontFeatures: steadyNumbers),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(s.confidence == null ? '--' : '${s.confidence}%', style: number),
              ],
            ),
          ),
        ],
        const Divider(),
        const SizedBox(height: 8),
        Text('The percentage is how sure the glove was.', style: text.bodySmall),
      ],
    );
  }
}
