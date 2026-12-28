import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../core/utterance.dart';
import '../services/glove_link.dart';
import 'connect_sheet.dart';
import 'fit_text.dart';
import 'large_page.dart';
import 'theme.dart';

const _softOnNavy = Color(0xFFC9D6EC);

/// The big blue panel. It shows one of three things: the signs that are arriving
/// now (cyan), the last sentence the phone said (white), or what to do next.
class SentencePanel extends StatelessWidget {
  const SentencePanel({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final said = model.current;
    final Widget content;
    if (model.builder.signs.isNotEmpty) {
      content = _Signing(key: const ValueKey('signing'), model: model);
    } else if (said != null) {
      content = _Said(key: ObjectKey(said), model: model, said: said);
    } else {
      content = _WhatToDo(key: const ValueKey('what to do'), model: model);
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 200),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: SignovaColors.navy, borderRadius: BorderRadius.circular(24)),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: motion(context, 200),
              switchInCurve: Curves.easeOutCubic,
              layoutBuilder: (now, _) => now ?? const SizedBox(), // the old text leaves at once
              child: content,
            ),
          ),
        ],
      ),
    );
  }
}

/// How long a movement takes. No movement if the user switched animations off in Android.
Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

/// The signs of the sentence that is being made, and the time until it is spoken.
class _Signing extends StatelessWidget {
  const _Signing({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final signs = model.builder.signs;
    final before = model.current?.english;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (before != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
              child: Text(
                before,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium!.copyWith(color: _softOnNavy),
              ),
            ),
          Expanded(
            child: Align(
              alignment: Alignment.topLeft,
              child: SingleChildScrollView(
                reverse: true, // a long row stays at its newest sign
                child: Wrap(
                  children: [
                    for (final (i, sign) in signs.indexed)
                      _LiveSign(
                        key: ObjectKey(sign),
                        sign: sign,
                        size: signs.length <= 3 ? 42 : (signs.length <= 6 ? 34 : 26),
                        onRemove: () => model.removeSign(i),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            child: Text(
              'Tap a wrong sign to take it out.',
              style: text.bodySmall!.copyWith(color: _softOnNavy),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: _PauseBar(model: model),
          ),
        ],
      ),
    );
  }
}

/// One sign, with how sure the glove was. Tap it to take it out.
class _LiveSign extends StatelessWidget {
  const _LiveSign({super.key, required this.sign, required this.size, required this.onRemove});
  final SignRecord sign;
  final double size;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final confidence = sign.confidence;
    return Semantics(
      button: true,
      liveRegion: true,
      label: '${sign.sign}${confidence == null ? '' : ', $confidence percent'}',
      onTapHint: 'take out this sign',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onRemove,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: motion(context, 160),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      sign.sign,
                      textScaler: TextScaler.noScaling, // already large
                      style: text.headlineMedium!.copyWith(
                        color: SignovaColors.cyan,
                        fontSize: size,
                        height: 1.1,
                      ),
                    ),
                  ),
                  if (confidence != null)
                    Text(
                      '$confidence%',
                      style: text.labelMedium!.copyWith(color: _softOnNavy, fontFeatures: steadyNumbers),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Runs empty while the app waits for the next sign. When it is empty, the phone speaks.
class _PauseBar extends StatelessWidget {
  const _PauseBar({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(model.builder.waitNumber),
    tween: Tween(begin: 1, end: 0),
    duration: model.builder.pause,
    builder: (context, left, _) => LinearProgressIndicator(
      value: left,
      minHeight: 6,
      borderRadius: BorderRadius.circular(3),
      color: SignovaColors.cyan,
      backgroundColor: const Color(0xFF24427F),
      semanticsLabel: 'Time until the sentence is spoken',
    ),
  );
}

/// The last sentence, as large as it fits.
class _Said extends StatelessWidget {
  const _Said({super.key, required this.model, required this.said});
  final AppModel model;
  final Utterance said;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final speaking = model.speaker.speaking == said.english;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: FitText(
                  said.english,
                  smallest: 26,
                  largest: 76,
                  style: text.headlineMedium!.copyWith(color: Colors.white, height: 1.12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            said.signs.map((s) => s.sign).join('  '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.labelMedium!.copyWith(color: _softOnNavy, letterSpacing: 0.6),
          ),
          Row(
            children: [
              Icon(
                speaking ? Icons.volume_up : onlineIcon(said),
                size: 18,
                color: speaking ? SignovaColors.cyan : _softOnNavy,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  speaking ? 'Speaking' : onlineText(said),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium!.copyWith(color: speaking ? SignovaColors.cyan : _softOnNavy),
                ),
              ),
              IconButton(
                tooltip: 'Say it again',
                color: Colors.white,
                icon: const Icon(Icons.replay),
                onPressed: () => model.sayAgain(said),
              ),
              IconButton(
                tooltip: 'Show in large letters',
                color: Colors.white,
                icon: const Icon(Icons.open_in_full),
                onPressed: () => openLargePage(context, model),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Where a sentence is saved, in words.
String onlineText(Utterance u) => switch (u.online) {
  Online.saved => 'Saved online',
  Online.waiting => 'Waiting to be saved online',
  Online.refused => 'Refused by Adafruit IO',
  Online.no => u.practice ? 'Practice' : 'Saved on this phone',
};

IconData onlineIcon(Utterance u) => switch (u.online) {
  Online.saved => Icons.cloud_done_outlined,
  Online.waiting => Icons.cloud_upload_outlined,
  Online.refused => Icons.cloud_off_outlined,
  Online.no => u.practice ? Icons.touch_app_outlined : Icons.phone_android_outlined,
};

class _WhatToDo extends StatelessWidget {
  const _WhatToDo({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final notConnected = model.glove.state == LinkState.disconnected && !model.practice;
    final String title, help;
    if (model.practice) {
      title = 'Tap a sign';
      help = 'The phone speaks after a short pause, as with the glove.';
    } else if (notConnected) {
      title = 'Connect your glove';
      help = 'Switch the glove on and wear it, then connect.';
    } else if (model.glove.isConnected) {
      title = 'Make a sign';
      help = 'Hold your hand still for half a second. The word appears here.';
    } else {
      title = 'Looking for the glove';
      help = 'Switch it on and keep it near the phone.';
    }
    return Stack(
      children: [
        LayoutBuilder(
          // Only as a decoration, so not where the text needs the space.
          builder: (context, space) => space.maxHeight < 420
              ? const SizedBox()
              : const Stack(
                  children: [
                    Positioned(
                      right: -28,
                      bottom: -22,
                      child: Icon(Icons.sign_language, size: 250, color: Color(0xFF0B2F78)),
                    ),
                  ],
                ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.headlineMedium!.copyWith(color: Colors.white, fontSize: 32)),
                        const SizedBox(height: 8),
                        Text(help, style: text.bodyLarge!.copyWith(color: _softOnNavy)),
                      ],
                    ),
                  ),
                ),
                if (notConnected) ...[
                  const SizedBox(height: 12),
                  OverflowBar(
                    spacing: 8,
                    overflowSpacing: 4,
                    children: [
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: SignovaColors.cyan,
                          foregroundColor: SignovaColors.navy,
                          minimumSize: const Size(150, 52),
                        ),
                        onPressed: () => showConnectSheet(context, model),
                        child: const Text('Connect'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          minimumSize: const Size(48, 52),
                        ),
                        onPressed: model.startPractice,
                        child: const Text('Try without it'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
