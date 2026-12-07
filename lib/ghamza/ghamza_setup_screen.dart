import 'package:flutter/material.dart';

import '../services/player_roster.dart';
import 'ghamza_engine.dart';
import 'ghamza_game_screen.dart';
import 'ghamza_theme.dart';

/// غمزة setup: type the players in, pick how many killers, read the rules,
/// start.
///
/// Pass-the-phone mode: one phone goes round the circle, so this screen is the
/// only place names are typed and it is the only screen with a keyboard.
class GhamzaSetupScreen extends StatefulWidget {
  const GhamzaSetupScreen({
    super.key,
    this.isArabic = true,
    this.isDarkMode = true,
  });

  final bool isArabic;
  final bool isDarkMode;

  @override
  State<GhamzaSetupScreen> createState() => _GhamzaSetupScreenState();
}

class _GhamzaSetupScreenState extends State<GhamzaSetupScreen> {
  final List<String> _players = <String>[];
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  String? _hint;
  int _killerCount = 1;

  /// The round clock: null means no clock at all.
  Duration? _roundLimit = const Duration(minutes: 10);

  int get _killerCap => GhamzaGame.maxKillersFor(
    _players.length < GhamzaGame.minPlayers
        ? GhamzaGame.minPlayers
        : _players.length,
  );

  @override
  void initState() {
    super.initState();
    _restoreRoster();
  }

  /// KIVOO_ROSTER: put back the names this account played with last time, so
  /// closing Kivoo and opening it again does not mean typing the whole table
  /// out again. Anything typed before the restore lands stays and wins; the
  /// saved names fill in around it.
  Future<void> _restoreRoster() async {
    final List<String> saved = await PlayerRoster.load(PlayerRoster.ghamza);
    if (!mounted || saved.isEmpty) return;
    setState(() {
      for (final String name in saved) {
        if (_players.length >= GhamzaGame.maxPlayers) break;
        if (_players.any(
          (String n) => n.toLowerCase() == name.toLowerCase(),
        )) {
          continue;
        }
        _players.add(name);
      }
      if (_killerCount > _killerCap) _killerCount = _killerCap;
    });
  }

  /// KIVOO_ROSTER: the list on screen is the truth. Saving is fire-and-forget
  /// so a slow write can never hold up adding or removing a player.
  void _persistRoster() {
    PlayerRoster.save(PlayerRoster.ghamza, List<String>.of(_players));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _addPlayer() {
    final String name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _hint = 'اكتب اسم اللاعب الأول');
      return;
    }
    if (_players.length >= GhamzaGame.maxPlayers) {
      setState(() => _hint = 'الحد الأقصى ${GhamzaGame.maxPlayers} لاعبين');
      return;
    }
    if (_players
        .map((String n) => n.toLowerCase())
        .contains(name.toLowerCase())) {
      setState(() => _hint = 'الاسم ده موجود بالفعل');
      return;
    }
    setState(() {
      _players.add(name);
      _hint = null;
      _controller.clear();
      if (_killerCount > _killerCap) _killerCount = _killerCap;
    });
    _persistRoster();
    _focus.requestFocus();
  }

  void _removePlayer(int index) {
    setState(() {
      _players.removeAt(index);
      if (_killerCount > _killerCap) _killerCount = _killerCap;
    });
    _persistRoster();
  }

  void _start() {
    if (_players.length < GhamzaGame.minPlayers) {
      setState(
        () => _hint = 'محتاجين ${GhamzaGame.minPlayers} لاعبين على الأقل',
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => GhamzaGameScreen(
          playerNames: List<String>.of(_players),
          killerCount: _killerCount,
          roundLimit: _roundLimit,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool canStart = _players.length >= GhamzaGame.minPlayers;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: GhamzaColors.bgTop,
        body: GhamzaBackdrop(
          child: SafeArea(
            child: Column(
              children: <Widget>[
                _topBar(context),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    children: <Widget>[
                      _hero(),
                      const SizedBox(height: 18),
                      _playersCard(canStart),
                      const SizedBox(height: 14),
                      _settingsCard(),
                      const SizedBox(height: 14),
                      _rulesCard(),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                  child: Column(
                    children: <Widget>[
                      GhamzaPrimaryButton(
                        label: 'ابدأ اللعبة',
                        icon: Icons.play_arrow_rounded,
                        onPressed: canStart ? _start : null,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${_players.length} / ${GhamzaGame.maxPlayers} لاعبين'
                        ' • ${GhamzaGame.minPlayers} على الأقل',
                        style: GhamzaType.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'رجوع',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_forward_rounded),
            color: GhamzaColors.textPrimary,
          ),
          const Spacer(),
          Text('لعبة الجوال الواحد', style: GhamzaType.label),
          const SizedBox(width: 6),
          const Icon(
            Icons.phone_iphone_rounded,
            size: 16,
            color: GhamzaColors.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _hero() {
    return Column(
      children: <Widget>[
        const GhamzaCharacter(
          color: GhamzaColors.accent,
          size: 78,
        ),
        const SizedBox(height: 14),
        Text('غمزة', style: GhamzaType.display),
        const SizedBox(height: 6),
        Text(
          'بريء ولا قاتل؟ كلكم على جوال واحد، والقاتل واحد أو أكتر.',
          textAlign: TextAlign.center,
          style: GhamzaType.body,
        ),
      ],
    );
  }

  Widget _playersCard(bool canStart) {
    return GhamzaPaper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text('اللاعبين', style: GhamzaType.subtitle),
              const Spacer(),
              GhamzaBadge(
                label: '${_players.length}',
                color: canStart ? GhamzaColors.accent : GhamzaColors.textMuted,
                filled: canStart,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_players.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'اكتب أسماء اللي هيقعدوا في الدايرة. أول اسم يبدأ.',
                style: GhamzaType.body,
              ),
            )
          else
            ...List<Widget>.generate(_players.length, (int i) {
              return _playerRow(i);
            }),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _controller,
                  focusNode: _focus,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addPlayer(),
                  style: const TextStyle(
                    fontFamily: GhamzaType.family,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: GhamzaColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'اسم اللاعب',
                    hintStyle: GhamzaType.body,
                    filled: true,
                    fillColor: GhamzaColors.surfaceSunk,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: GhamzaGhostButton(
                  label: 'ضيف',
                  icon: Icons.add_rounded,
                  onPressed: _addPlayer,
                ),
              ),
            ],
          ),
          if (_hint != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _hint!,
              style: GhamzaType.caption.copyWith(color: GhamzaColors.danger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _playerRow(int index) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          GhamzaCharacter(color: GhamzaColors.seatColor(index), size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _players[index],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GhamzaType.body.copyWith(
                color: GhamzaColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            tooltip: 'شيل',
            onPressed: () => _removePlayer(index),
            icon: const Icon(Icons.close_rounded, size: 18),
            color: GhamzaColors.textMuted,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _settingsCard() {
    return GhamzaPaper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.tune_rounded,
                size: 18,
                color: GhamzaColors.accent,
              ),
              const SizedBox(width: 8),
              Text('إعدادات الدور', style: GhamzaType.subtitle),
            ],
          ),
          const SizedBox(height: 12),
          Text('عدد القتلة', style: GhamzaType.label),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              for (int i = 1; i <= _killerCap; i++)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: _choiceChip(
                    key: ValueKey<String>('ghamza-killer-$i'),
                    label: '$i',
                    selected: _killerCount == i,
                    onTap: () => setState(() => _killerCount = i),
                  ),
                ),
              if (_killerCap == 1)
                Text(
                  'من ٦ لاعبين تقدر تزود قاتل تاني',
                  style: GhamzaType.caption,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('وقت الدور', style: GhamzaType.label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final int minutes in <int>[5, 10, 15, 20])
                _choiceChip(
                  key: ValueKey<String>('ghamza-time-$minutes'),
                  label: '$minutes',
                  selected: _roundLimit == Duration(minutes: minutes),
                  onTap: () => setState(
                    () => _roundLimit = Duration(minutes: minutes),
                  ),
                ),
              _choiceChip(
                key: const ValueKey<String>('ghamza-time-off'),
                label: 'بدون وقت',
                selected: _roundLimit == null,
                onTap: () => setState(() => _roundLimit = null),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'لما الوقت يخلص القاتل يكسب. آخر دقيقة العد بتحمرّ.',
            style: GhamzaType.caption,
          ),
        ],
      ),
    );
  }

  Widget _choiceChip({
    Key? key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: selected ? GhamzaColors.accent : GhamzaColors.surfaceSunk,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? GhamzaColors.accent : GhamzaColors.surfaceEdge,
            ),
          ),
          child: Text(
            label,
            style: GhamzaType.label.copyWith(
              color: selected ? Colors.white : GhamzaColors.textSecondary,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _rulesCard() {
    const List<String> rules = <String>[
      'اقعدوا في دايرة، ومرّروا الجوال. كل واحد يبص على الشاشة لوحده ويعرف دوره.',
      'بريء ولا قاتل؟ القاتل واحد أو أكتر، ومحدش يعرفهم غير نفسهم.',
      'بعد كده مفيش كلام. عينيكم في عين بعض، والقاتل بيقتل بغمزة.',
      'اللي اتغمز يستنى شوية، يكتّف إيديه، ويقعد يتفرج. ممنوع يتكلم.',
      'حاسس إنك عرفته؟ اتنين بس بيصوّتوا: أشروا سوا في نفس اللحظة.',
      'أشرتوا على قاتل؟ الأبرياء كسبوا واللعبة خلصت. أشرتوا على بريء أو اختلفتوا؟ انتم الاتنين برا واللعبة تكمل.',
    ];
    return GhamzaPaper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.menu_book_rounded,
                size: 18,
                color: GhamzaColors.accent,
              ),
              const SizedBox(width: 8),
              Text('إزاي بتتلعب؟', style: GhamzaType.subtitle),
            ],
          ),
          const SizedBox(height: 10),
          ...List<Widget>.generate(rules.length, (int i) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.only(top: 2, left: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: GhamzaColors.accentStart.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontFamily: GhamzaType.family,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: GhamzaColors.accentStart,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      rules[i],
                      style: GhamzaType.body.copyWith(fontSize: 13.5),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
