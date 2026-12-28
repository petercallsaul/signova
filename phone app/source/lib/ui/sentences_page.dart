import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../core/glove_message.dart';
import '../core/sentence_book.dart';
import 'app.dart';
import 'theme.dart';

/// The list of sign orders and their English sentences. The user can change all of it.
class SentencesPage extends StatelessWidget {
  const SentencesPage({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final sentences = model.book.sentences.entries.toList();
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        AppBar(
          title: const Text('Sentences'),
          actions: [
            PopupMenuButton<VoidCallback>(
              tooltip: 'More',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => showUndo(
                    context,
                    'The 20 original sentences are back',
                    model.restoreDefaultSentences(),
                  ),
                  child: const Text('Bring back the original 20'),
                ),
              ],
            ),
          ],
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 16),
            itemCount: sentences.length,
            separatorBuilder: (_, _) => const Divider(indent: 20, endIndent: 20),
            itemBuilder: (context, i) => ListTile(
              title: Text(sentences[i].value, style: text.titleMedium),
              subtitle: Text(
                sentences[i].key,
                style: text.labelMedium!.copyWith(color: SignovaColors.teal, letterSpacing: 0.4),
              ),
              trailing: const Icon(Icons.edit_outlined, size: 20),
              onTap: () => _edit(context, sentences[i]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _edit(context, null),
              icon: const Icon(Icons.add),
              label: const Text('Add a sentence'),
            ),
          ),
        ),
      ],
    );
  }

  void _edit(BuildContext context, MapEntry<String, String>? sentence) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => EditSentencePage(model: model, sentence: sentence),
    ),
  );
}

class EditSentencePage extends StatefulWidget {
  const EditSentencePage({super.key, required this.model, this.sentence});
  final AppModel model;

  /// Null for a new sentence.
  final MapEntry<String, String>? sentence;

  @override
  State<EditSentencePage> createState() => _EditSentencePageState();
}

class _EditSentencePageState extends State<EditSentencePage> {
  late final _signs = widget.sentence?.key.split(' ') ?? <String>[];
  late final _english = TextEditingController(text: widget.sentence?.value);
  final _newSign = TextEditingController();
  String? _signsError;
  String? _englishError;
  String? _newSignError;

  @override
  void dispose() {
    _english.dispose();
    _newSign.dispose();
    super.dispose();
  }

  void _add(String sign) => setState(() {
    _signs.add(sign);
    _signsError = null;
  });

  void _addNewSign() {
    if (_newSign.text.trim().isEmpty) return;
    final sign = GloveMessage.cleanSign(_newSign.text);
    if (sign == null) {
      setState(() => _newSignError = 'Use only English letters, numbers and "-".');
      return;
    }
    _newSignError = null;
    _newSign.clear();
    _add(sign);
  }

  void _save() {
    final key = _signs.join(' ');
    final other = widget.model.book.sentences[key];
    setState(() {
      _signsError = _signs.isEmpty
          ? 'Choose at least one sign.'
          : (other != null && key != widget.sentence?.key ? 'These signs already say "$other"' : null);
      _englishError = _english.text.trim().isEmpty ? 'Write what the phone should say.' : null;
    });
    if (_signsError != null || _englishError != null) return;
    widget.model.saveSentence(_signs, _english.text, oldSigns: widget.sentence?.key);
    Navigator.of(context).pop();
  }

  void _delete() {
    final undo = widget.model.deleteSentence(widget.sentence!.key);
    showUndo(context, 'Sentence deleted', undo);
    Navigator.of(context).pop();
  }

  /// The chosen signs. Tap one to take it out.
  Widget _signRow(TextTheme text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Signs, in the order they are made', style: text.titleSmall),
      const SizedBox(height: 8),
      if (_signs.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text('Tap the signs below.', style: text.bodySmall),
        )
      else
        Wrap(
          spacing: 8,
          children: [
            for (final (i, sign) in _signs.indexed)
              InputChip(
                label: Text(sign),
                labelStyle: text.titleSmall!.copyWith(color: SignovaColors.navy),
                backgroundColor: const Color(0xFFDCE6F7),
                side: BorderSide.none,
                deleteIcon: const Icon(Icons.close, size: 18),
                deleteButtonTooltipMessage: 'Take out $sign',
                onPressed: () => setState(() => _signs.removeAt(i)),
                onDeleted: () => setState(() => _signs.removeAt(i)),
              ),
          ],
        ),
      if (_signsError != null) Text(_signsError!, style: text.bodySmall!.copyWith(color: SignovaColors.bad)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.sentence == null ? 'New sentence' : 'Edit sentence'),
        actions: [
          if (widget.sentence != null)
            IconButton(
              tooltip: 'Delete this sentence',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  _signRow(text),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _english,
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 200,
                    minLines: 1,
                    maxLines: 3,
                    onChanged: (_) {
                      if (_englishError != null) setState(() => _englishError = null);
                    },
                    decoration: InputDecoration(
                      labelText: 'What the phone says',
                      errorText: _englishError,
                      counterText: '',
                      suffixIcon: IconButton(
                        tooltip: 'Listen',
                        icon: const Icon(Icons.volume_up_outlined),
                        onPressed: () => widget.model.speaker.say(_english.text),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Add a sign', style: text.titleSmall),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final sign in SentenceBook.knownSigns)
                        ActionChip(
                          label: Text(sign),
                          labelStyle: text.labelMedium,
                          backgroundColor: SignovaColors.surface,
                          side: const BorderSide(color: SignovaColors.line),
                          onPressed: () => _add(sign),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _newSign,
                    textCapitalization: TextCapitalization.characters,
                    onSubmitted: (_) => _addNewSign(),
                    decoration: InputDecoration(
                      labelText: 'Another sign',
                      helperText: 'Write it exactly as the glove sends it, for example PAIN.',
                      errorText: _newSignError,
                      suffixIcon: IconButton(
                        tooltip: 'Add this sign',
                        icon: const Icon(Icons.add),
                        onPressed: _addNewSign,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: _save, child: const Text('Save')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
