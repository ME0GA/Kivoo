import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_theme.dart';
import '../widgets/app_banner.dart';
import 'pool_match.dart';
import 'pool_wallet.dart';

/// Special-modes sheets (audit item 4): the pre-match setup sheets for
/// Pass n' Play and Creator Mode, and the shareable challenge summary
/// shown when a Creator challenge ends.
///
/// All three modes are LOCAL (no server). Entry fees are paid from the
/// pool wallet BEFORE the match starts, via [PoolWalletService]; a
/// short balance refuses to start with an honest AppBanner — never a
/// SnackBar, never a free grant.

String _tr(String language, String eg, String sa, String en) =>
    language == 'English'
        ? en
        : language == 'العربية (السعودية)'
            ? sa
            : eg;

const _sheetColor = Color(0xFF14102A);

Widget _grabber() => Container(
  width: 44,
  height: 5,
  decoration: BoxDecoration(
    color: Colors.white.withValues(alpha: 0.3),
    borderRadius: BorderRadius.circular(3),
  ),
);

Widget _sheetTitle(String text) => Text(
  text,
  style: const TextStyle(
    color: Colors.white,
    fontSize: 19,
    fontWeight: FontWeight.w900,
  ),
);

Widget _sheetNote(String text) => Text(
  text,
  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12.5),
);

InputDecoration _fieldDecoration(String language, String hint) =>
    InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.08),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );

Widget _sectionLabel(String text) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 6),
  child: Text(
    text,
    style: const TextStyle(
      color: Colors.white70,
      fontSize: 12.5,
      fontWeight: FontWeight.w800,
    ),
  ),
);

// ------------------------------------------------------------------
// Pass n' Play setup.
// ------------------------------------------------------------------

/// Pre-match sheet for Pass n' Play: the two players' names and the
/// entry fee. Returns the match config, or null when dismissed.
///
/// The fee is charged HERE, before the match starts: both seats stake
/// [PoolMatchConfig.entryFee], so 2 x fee leaves the shared wallet.
/// When the balance is short the sheet stays open and shows an honest
/// AppBanner instead of starting.
Future<PoolMatchConfig?> showPoolPassNPlaySetupSheet({
  required BuildContext context,
  required String myName,
  required String language,
  String cueId = 'maple',
}) {
  return showModalBottomSheet<PoolMatchConfig>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final name1Controller = TextEditingController(text: myName);
      final name2Controller = TextEditingController(
        text: _tr(language, 'اللاعب 2', 'اللاعب 2', 'Player 2'),
      );
      var fee = 0;
      var paying = false;
      return StatefulBuilder(
        builder: (context, setSheetState) {
          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              28 + MediaQuery.of(context).viewInsets.bottom,
            ),
            decoration: const BoxDecoration(
              color: _sheetColor,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: _grabber()),
                  const SizedBox(height: 14),
                  _sheetTitle(
                    _tr(language, "العب وعدّي", "العب ومرّر", "Pass n' Play"),
                  ),
                  const SizedBox(height: 6),
                  _sheetNote(
                    _tr(
                      language,
                      'لاعبين على نفس الموبايل — عدّي الموبايل لصاحبك لما ييجي دوره.',
                      'لاعبان على نفس الهاتف — مرّر الهاتف لصديقك عندما يحين دوره.',
                      'Two players, one phone — pass the phone when it is the other player\'s turn.',
                    ),
                  ),
                  _sectionLabel(
                    _tr(language, 'اللاعب الأول', 'اللاعب الأول', 'Player 1'),
                  ),
                  TextField(
                    controller: name1Controller,
                    style: const TextStyle(color: Colors.white),
                    decoration: _fieldDecoration(
                      language,
                      _tr(language, 'اسم اللاعب الأول', 'اسم اللاعب الأول', 'Player 1 name'),
                    ),
                  ),
                  _sectionLabel(
                    _tr(language, 'اللاعب التاني', 'اللاعب الثاني', 'Player 2'),
                  ),
                  TextField(
                    controller: name2Controller,
                    style: const TextStyle(color: Colors.white),
                    decoration: _fieldDecoration(
                      language,
                      _tr(language, 'اسم اللاعب التاني', 'اسم اللاعب الثاني', 'Player 2 name'),
                    ),
                  ),
                  _sectionLabel(
                    _tr(language, 'رسوم الدخول (لكل لاعب)', 'رسوم الدخول (لكل لاعب)', 'Entry fee (per player)'),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final option in <int>[0, 500, 1000, 2500])
                        ChoiceChip(
                          label: Text(
                            option == 0
                                ? _tr(language, 'مجاني', 'مجاني', 'Free')
                                : '$option 🪙',
                          ),
                          selected: fee == option,
                          selectedColor: KivooTheme.violet,
                          backgroundColor: Colors.white.withValues(
                            alpha: 0.08,
                          ),
                          labelStyle: const TextStyle(color: Colors.white),
                          onSelected: (_) =>
                              setSheetState(() => fee = option),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<int>(
                    future: PoolWalletService().coins(),
                    builder: (context, snapshot) {
                      final balance = snapshot.data ?? 0;
                      return _sheetNote(
                        fee == 0
                            ? _tr(
                                language,
                                'محفظتك: $balance عملة — ماتش ودي من غير رسوم.',
                                'محفظتك: $balance عملة — مباراة ودية بدون رسوم.',
                                'Wallet: $balance coins — a free friendly game.',
                              )
                            : _tr(
                                language,
                                'محفظتك: $balance عملة — كل لاعب بيدفع $fee، والفايز بياخد الجايزة ${fee * 2} عملة.',
                                'محفظتك: $balance عملة — كل لاعب يدفع $fee، والفائز يأخذ الجائزة ${fee * 2} عملة.',
                                'Wallet: $balance coins — each player stakes $fee, the winner takes the ${fee * 2}-coin pot.',
                              ),
                      );
                    },
                  ),
                  const SizedBox(height: 4),
                  _sheetNote(
                    _tr(
                      language,
                      'الخروج من الماتش في النص بيضيّع الجايزة — مفيش استرجاع.',
                      'الخروج من المباراة في المنتصف يضيع الجائزة — لا استرجاع.',
                      'Quitting mid-match forfeits the pot — no refund.',
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      onPressed: paying
                          ? null
                          : () async {
                              final name1 = name1Controller.text
                                  .trim();
                              final name2 = name2Controller.text
                                  .trim();
                              if (name1.isEmpty || name2.isEmpty) {
                                AppBanner.show(
                                  sheetContext,
                                  _tr(
                                    language,
                                    'اكتب اسم اللاعبين الأول.',
                                    'اكتب اسم اللاعبين أولًا.',
                                    'Enter both players\' names first.',
                                  ),
                                  type: AppBannerType.warning,
                                );
                                return;
                              }
                              if (fee > 0) {
                                setSheetState(() => paying = true);
                                final ok = await PoolWalletService()
                                    .spendCoins(fee * 2);
                                if (!sheetContext.mounted) return;
                                if (!ok) {
                                  setSheetState(() => paying = false);
                                  AppBanner.show(
                                    sheetContext,
                                    _tr(
                                      language,
                                      'رصيدك مش كافي — محتاج ${fee * 2} عملة لدخول الماتش ده.',
                                      'رصيدك غير كافٍ — تحتاج ${fee * 2} عملة لدخول هذه المباراة.',
                                      'Not enough coins — you need ${fee * 2} coins to enter this match.',
                                    ),
                                    type: AppBannerType.error,
                                  );
                                  return;
                                }
                              }
                              if (!sheetContext.mounted) return;
                              Navigator.of(sheetContext).pop(
                                PoolMatchConfig(
                                  mode: PoolMatchMode.passNPlay,
                                  cueId: cueId,
                                  player1Name: name1,
                                  player2Name: name2,
                                  entryFee: fee,
                                ),
                              );
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF22C55E),
                        foregroundColor: Colors.white,
                      ),
                      child: Text(
                        paying
                            ? '…'
                            : _tr(language, 'ابدأ الماتش', 'ابدأ المباراة', 'Start match'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

// ------------------------------------------------------------------
// Creator Mode setup.
// ------------------------------------------------------------------

/// Pre-match sheet for Creator Mode: design a custom challenge —
/// balls on the table, target ball, shots allowed, call-pocket, time
/// limit — or paste a challenge code shared by a friend. Returns the
/// match config, or null when dismissed. Creator challenges are free
/// (entry fee 0) and local-only until stage 3.
Future<PoolMatchConfig?> showPoolCreatorSetupSheet({
  required BuildContext context,
  required String language,
  String cueId = 'maple',
}) {
  return showModalBottomSheet<PoolMatchConfig>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final codeController = TextEditingController();
      final selected = <int>{1, 2, 3, 8};
      var target = 8;
      var shots = 0;
      var callPocket = false;
      var timeLimit = 0;
      return StatefulBuilder(
        builder: (context, setSheetState) {
          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              28 + MediaQuery.of(context).viewInsets.bottom,
            ),
            decoration: const BoxDecoration(
              color: _sheetColor,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: _grabber()),
                  const SizedBox(height: 14),
                  _sheetTitle(
                    _tr(language, 'وضع الإبداع', 'وضع الإبداع', 'Creator Mode'),
                  ),
                  const SizedBox(height: 6),
                  _sheetNote(
                    _tr(
                      language,
                      'صمّم تحدي — اختار الكور والكورة المستهدفة وعدد الضربات، وبعدين شارك الكود مع صحابك.',
                      'صمّم تحديًا — اختر الكرات والكرة المستهدفة وعدد الضربات، ثم شارك الكود مع أصدقائك.',
                      'Design a challenge — pick the balls, the target ball and the shot limit, then share the code with your friends.',
                    ),
                  ),
                  _sectionLabel(
                    _tr(language, 'الكور على الطاولة', 'الكرات على الطاولة', 'Balls on the table'),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var n = 1; n <= 15; n++)
                        FilterChip(
                          label: Text('$n'),
                          selected: selected.contains(n),
                          selectedColor: KivooTheme.violet,
                          backgroundColor: Colors.white.withValues(
                            alpha: 0.08,
                          ),
                          labelStyle: const TextStyle(color: Colors.white),
                          onSelected: (on) => setSheetState(() {
                            if (on) {
                              selected.add(n);
                            } else {
                              selected.remove(n);
                              if (target == n) {
                                target = selected.isEmpty
                                    ? 8
                                    : selected.first;
                              }
                            }
                          }),
                        ),
                    ],
                  ),
                  _sectionLabel(
                    _tr(language, 'الكورة المستهدفة', 'الكرة المستهدفة', 'Target ball'),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final n in selected.toList()..sort())
                        ChoiceChip(
                          label: Text(
                            n == 8
                                ? _tr(language, '8 — السودا', '8 — السوداء', '8 — black')
                                : '$n',
                          ),
                          selected: target == n,
                          selectedColor: KivooTheme.goldCoin,
                          backgroundColor: Colors.white.withValues(
                            alpha: 0.08,
                          ),
                          labelStyle: const TextStyle(color: Colors.white),
                          onSelected: (_) =>
                              setSheetState(() => target = n),
                        ),
                    ],
                  ),
                  _sectionLabel(
                    _tr(language, 'عدد الضربات المسموحة', 'عدد الضربات المسموح', 'Shots allowed'),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final option in PoolCreatorChallenge.shotOptions)
                        ChoiceChip(
                          label: Text(
                            option == 0
                                ? _tr(language, 'مفتوح', 'مفتوح', 'Unlimited')
                                : '$option',
                          ),
                          selected: shots == option,
                          selectedColor: KivooTheme.violet,
                          backgroundColor: Colors.white.withValues(
                            alpha: 0.08,
                          ),
                          labelStyle: const TextStyle(color: Colors.white),
                          onSelected: (_) =>
                              setSheetState(() => shots = option),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _tr(language, 'لازم تنادي على الجيب', 'يجب النداء على الجيب', 'Call pocket required'),
                      style: const TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      _tr(
                        language,
                        'الكورة المستهدفة لازم تدخل في الجيب اللي اتنده عليه.',
                        'يجب أن تدخل الكرة المستهدفة في الجيب الذي تم النداء عليه.',
                        'The target ball must drop in the called pocket.',
                      ),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 12,
                      ),
                    ),
                    value: callPocket,
                    onChanged: (v) => setSheetState(() => callPocket = v),
                  ),
                  _sectionLabel(
                    _tr(language, 'الوقت', 'الوقت', 'Time limit'),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final option in PoolCreatorChallenge.timeOptions)
                        ChoiceChip(
                          label: Text(
                            option == 0
                                ? _tr(language, 'من غير وقت', 'بدون وقت', 'No limit')
                                : '$option s',
                          ),
                          selected: timeLimit == option,
                          selectedColor: KivooTheme.violet,
                          backgroundColor: Colors.white.withValues(
                            alpha: 0.08,
                          ),
                          labelStyle: const TextStyle(color: Colors.white),
                          onSelected: (_) =>
                              setSheetState(() => timeLimit = option),
                        ),
                    ],
                  ),
                  _sectionLabel(
                    _tr(language, 'أو حمّل تحدي من كود', 'أو حمّل تحديًا من كود', 'Or load a challenge from a code'),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: codeController,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(color: Colors.white),
                          decoration: _fieldDecoration(
                            language,
                            'KIVOO-XXXXX',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          final loaded =
                              PoolCreatorChallenge.tryParseCode(
                                codeController.text,
                              );
                          if (loaded == null) {
                            AppBanner.show(
                              sheetContext,
                              _tr(
                                language,
                                'الكود ده مش صح — اتأكد منه وحاول تاني.',
                                'هذا الكود غير صحيح — تأكد منه وحاول مجددًا.',
                                'That code is not valid — check it and try again.',
                              ),
                              type: AppBannerType.error,
                            );
                            return;
                          }
                          setSheetState(() {
                            selected
                              ..clear()
                              ..addAll(loaded.ballNumbers);
                            target = loaded.targetBall;
                            shots = loaded.shotsAllowed;
                            callPocket = loaded.callPocket;
                            timeLimit = loaded.timeLimitSeconds;
                          });
                          AppBanner.show(
                            sheetContext,
                            _tr(
                              language,
                              'التحدي اتحمّل — راجعه والعب!',
                              'تم تحميل التحدي — راجعه والعب!',
                              'Challenge loaded — review it and play!',
                            ),
                            type: AppBannerType.success,
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(_tr(language, 'حمّل', 'حمّل', 'Load')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _sheetNote(
                    _tr(
                      language,
                      'التحديات محلية بس لحد دلوقتي — الكود بيشتغل على أي موبايل فيه Kivoo، من غير سيرفر.',
                      'التحديات محلية فقط حتى الآن — الكود يعمل على أي هاتف فيه Kivoo، بدون سيرفر.',
                      'Challenges are local-only for now — the code works on any phone with Kivoo, no server needed.',
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      onPressed: selected.isEmpty
                          ? null
                          : () {
                              if (!selected.contains(target)) {
                                AppBanner.show(
                                  sheetContext,
                                  _tr(
                                    language,
                                    'اختار الكورة المستهدفة من الكور اللي على الطاولة.',
                                    'اختر الكرة المستهدفة من الكرات على الطاولة.',
                                    'Pick the target ball from the balls on the table.',
                                  ),
                                  type: AppBannerType.warning,
                                );
                                return;
                              }
                              // Target first, so it sits at the apex of
                              // the challenge layout.
                              final balls = <int>[
                                target,
                                ...selected.where((n) => n != target),
                              ];
                              Navigator.of(sheetContext).pop(
                                PoolMatchConfig(
                                  mode: PoolMatchMode.creator,
                                  cueId: cueId,
                                  entryFee: 0,
                                  creatorChallenge: PoolCreatorChallenge(
                                    ballNumbers: balls,
                                    targetBall: target,
                                    shotsAllowed: shots,
                                    callPocket: callPocket,
                                    timeLimitSeconds: timeLimit,
                                  ),
                                ),
                              );
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF22C55E),
                        foregroundColor: Colors.white,
                      ),
                      child: Text(
                        _tr(language, 'العب التحدي', 'العب التحدي', 'Play challenge'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

// ------------------------------------------------------------------
// Creator challenge summary (shown when the challenge ends).
// ------------------------------------------------------------------

/// Shareable summary of a finished Creator challenge: the result, the
/// stats, and the challenge code with a copy button. Local-only — the
/// code is plain text the player pastes into Creator Mode on any
/// phone; no server is involved.
Future<void> showPoolChallengeSummarySheet({
  required BuildContext context,
  required String language,
  required PoolCreatorChallenge challenge,
  required bool completed,
  required String reasonLabel,
  required int ballsPotted,
  required int shotsUsed,
  required Duration duration,
}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final timeText =
      '${two(duration.inMinutes)}:${two(duration.inSeconds % 60)}';
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: const BoxDecoration(
          color: _sheetColor,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: _grabber()),
            const SizedBox(height: 14),
            _sheetTitle(
              completed
                  ? _tr(language, 'التحدي خلص! 🎉', 'اكتمل التحدي! 🎉', 'Challenge complete! 🎉')
                  : _tr(language, 'التحدي مخلصش', 'لم يكتمل التحدي', 'Challenge not completed'),
            ),
            const SizedBox(height: 6),
            _sheetNote(reasonLabel),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _statCell(
                  _tr(language, 'كور', 'كرات', 'Balls'),
                  '$ballsPotted',
                ),
                _statCell(
                  _tr(language, 'ضربات', 'ضربات', 'Shots'),
                  '$shotsUsed',
                ),
                _statCell(
                  _tr(language, 'الوقت', 'الوقت', 'Time'),
                  timeText,
                ),
                _statCell(
                  _tr(language, 'الهدف', 'الهدف', 'Target'),
                  '${challenge.targetBall}',
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              _tr(language, 'كود التحدي — شاركه مع صحابك', 'كود التحدي — شاركه مع أصدقائك', 'Challenge code — share it with your friends'),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                ),
              ),
              child: SelectableText(
                challenge.code,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text:
                          'Kivoo Pool challenge: ${challenge.code} — pot ball ${challenge.targetBall}! 🎱',
                    ),
                  );
                  if (!sheetContext.mounted) return;
                  AppBanner.auto(
                    sheetContext,
                    _tr(
                      language,
                      'اتنسخ — ابعته لأي حد 📋',
                      'تم النسخ — أرسله لأي شخص 📋',
                      'Copied — share it anywhere 📋',
                    ),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: KivooTheme.goldCoin,
                  foregroundColor: const Color(0xFF201600),
                ),
                icon: const Icon(Icons.copy_rounded),
                label: Text(
                  _tr(language, 'انسخ الكود', 'انسخ الكود', 'Copy code'),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(sheetContext).pop(),
              child: Text(
                _tr(language, 'تمام', 'تمام', 'Done'),
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget _statCell(String label, String value) => Column(
  children: [
    Text(
      value,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.w900,
      ),
    ),
    const SizedBox(height: 2),
    Text(
      label,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.6),
        fontSize: 11.5,
      ),
    ),
  ],
);
