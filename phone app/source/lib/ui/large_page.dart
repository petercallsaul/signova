import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import 'fit_text.dart';
import 'theme.dart';

/// The phone may turn sideways only while the large page is open.
Future<void> openLargePage(BuildContext context, AppModel model) async {
  unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LargePage(model: model)));
  unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]));
}

/// Only the sentence, as large as possible, for the person across the table.
class LargePage extends StatefulWidget {
  const LargePage({super.key, required this.model});
  final AppModel model;

  @override
  State<LargePage> createState() => _LargePageState();
}

class _LargePageState extends State<LargePage> {
  bool _turned = false;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.headlineMedium!;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(systemNavigationBarColor: SignovaColors.navy),
      child: Scaffold(
        backgroundColor: SignovaColors.navy,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 12, 8),
            child: Column(
              children: [
                Expanded(
                  child: RotatedBox(
                    quarterTurns: _turned ? 2 : 0,
                    child: ListenableBuilder(
                      listenable: widget.model,
                      builder: (context, _) {
                        // Cyan while the signs arrive, white when it is the finished sentence.
                        final signs = widget.model.builder.signs;
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: Semantics(
                            liveRegion: true,
                            child: FitText(
                              signs.isEmpty
                                  ? widget.model.current?.english ?? 'Make a sign'
                                  : signs.map((s) => s.sign).join(' '),
                              smallest: 32,
                              largest: 160,
                              style: style.copyWith(
                                color: signs.isEmpty ? Colors.white : SignovaColors.cyan,
                                height: 1.1,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Turn the text to the other person',
                      color: Colors.white,
                      icon: const Icon(Icons.screen_rotation_alt_outlined),
                      onPressed: () => setState(() => _turned = !_turned),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      color: Colors.white,
                      icon: const Icon(Icons.close_fullscreen),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
