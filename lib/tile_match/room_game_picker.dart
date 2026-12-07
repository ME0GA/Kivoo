import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// The leader's game picker: choose the game and how many players it takes
/// (2 to 8) before the room opens it. Returns `{gameType, maxPlayers}` through
/// `Navigator.pop`, and is kept apart from the voice room so it can be shown
/// and checked on its own.
/// The games a voice room can actually open, shared by the room picker and
/// the voice-room setup screen (m2: they used to list different subsets).
/// Six of them have a real screen: the lobby launches UNO, Tile Match, Chess
/// and Quiz Game, and ملف القضية (Case File) opens its own screen straight
/// from the picker. Ludo, Racing, Domino, Jackaroo, Tarneeb and Backgammon
/// fall through to GamePlaceholderScreen, which routes each to its own screen.
/// Domino takes 2-4 players only, so the picker caps the count at 4 when
/// it is selected. Jackaroo and Tarneeb take exactly 4 players.
/// Backgammon and 8 Ball Pool take exactly 2 players.
const List<Map<String, String>> kRoomGameChoices = <Map<String, String>>[
  <String, String>{'id': 'Quiz Game', 'ar': 'لعبة الأسئلة', 'en': 'Quiz'},
  <String, String>{'id': 'UNO', 'ar': 'UNO', 'en': 'UNO'},
  <String, String>{'id': 'Tile Match', 'ar': 'مباراة البلاطات', 'en': 'Tile Match'},
  <String, String>{'id': 'Chess', 'ar': 'شطرنج', 'en': 'Chess'},
  <String, String>{'id': 'Case File', 'ar': 'ملف القضية', 'en': 'Case File'},
  <String, String>{'id': 'Domino', 'ar': 'دومينو', 'en': 'Domino'},
  <String, String>{'id': 'Jackaroo', 'ar': 'جاكارو', 'en': 'Jackaroo'},
  <String, String>{'id': 'Tarneeb', 'ar': 'ترنيب', 'en': 'Tarneeb'},
  <String, String>{'id': 'Backgammon', 'ar': 'طاولة', 'en': 'Backgammon'},
  <String, String>{'id': '8 Ball Pool', 'ar': 'بلياردو', 'en': '8 Ball Pool'},
  <String, String>{'id': 'Ghamza', 'ar': 'غمزة', 'en': 'Ghamza'},
];

class RoomGamePickerBody extends StatefulWidget {
  final bool isArabic;
  final bool isDarkMode;
  final String initialGame;
  final int initialPlayers;
  final int memberCount;

  const RoomGamePickerBody({
    super.key,
    this.isArabic = true,
    this.isDarkMode = true,
    this.initialGame = 'Tile Match',
    this.initialPlayers = 4,
    this.memberCount = 1,
  });

  @override
  State<RoomGamePickerBody> createState() => _RoomGamePickerBodyState();
}

class _RoomGamePickerBodyState extends State<RoomGamePickerBody> {
  late String _game;
  late int _players;

  Color get _textColor =>
      widget.isDarkMode ? Colors.white : KivooTheme.inkLight;
  Color get _mutedColor =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

  @override
  void initState() {
    super.initState();
    _game = widget.initialGame;
    _players = widget.initialPlayers.clamp(
      _minPlayersFor(_game),
      _maxPlayersFor(_game),
    );
  }

  int _maxPlayersFor(String game) =>
      game == 'Domino' || game == 'Jackaroo' || game == 'Tarneeb'
      ? 4
      : game == 'Backgammon' || game == '8 Ball Pool'
      ? 2
      : game == 'Ghamza'
      ? 16
      : 8;

  /// Jackaroo and Tarneeb are exactly 4 players; Backgammon and
  /// 8 Ball Pool are exactly 2; Ghamza needs at least 4; every other game
  /// starts at 2.
  int _minPlayersFor(String game) =>
      game == 'Jackaroo' || game == 'Tarneeb'
      ? 4
      : game == 'Backgammon' || game == '8 Ball Pool'
      ? 2
      : game == 'Ghamza'
      ? 4
      : 2;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 8, 2),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.sports_esports_rounded,
                      color: KivooTheme.cyanPale,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.isArabic
                            ? 'اختار لعبة للغرفة'
                            : 'Choose a room game',
                        style: TextStyle(
                          color: _textColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              for (final game in kRoomGameChoices)
                ListTile(
                  selected: _game == game['id'],
                  leading: Icon(
                    _game == game['id']
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: _game == game['id']
                        ? KivooTheme.cyanPale
                        : _mutedColor,
                  ),
                  title: Text(
                    widget.isArabic ? game['ar']! : game['en']!,
                    style: TextStyle(color: _textColor),
                  ),
                  onTap: () => setState(() {
                    _game = game['id']!;
                    if (_players > _maxPlayersFor(_game)) {
                      _players = _maxPlayersFor(_game);
                    }
                    if (_players < _minPlayersFor(_game)) {
                      _players = _minPlayersFor(_game);
                    }
                  }),
                ),
              Divider(color: Colors.white.withValues(alpha: 0.08)),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.groups_rounded, size: 17, color: _mutedColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.isArabic
                            ? 'عدد اللاعبين في اللعبة'
                            : 'Players in this game',
                        style: TextStyle(
                          color: _textColor,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Text(
                      '$_players',
                      style: const TextStyle(
                        color: KivooTheme.cyanPale,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                // A Wrap, not a Row: Ghamza offers 4..16 seats, and thirteen
                // fixed 36px buttons overflow a narrow phone in a Row.
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (var n = _minPlayersFor(_game);
                        n <= _maxPlayersFor(_game);
                        n++)
                      GestureDetector(
                        onTap: () => setState(() => _players = n),
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _players == n
                                ? KivooTheme.cyanBright
                                : (widget.isDarkMode
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.06)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _players == n
                                  ? KivooTheme.cyanBright
                                  : Colors.white.withValues(alpha: 0.18),
                            ),
                          ),
                          child: Text(
                            '$n',
                            style: TextStyle(
                              color: _players == n
                                  ? KivooTheme.tealInk
                                  : _textColor,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                child: Text(
                  widget.isArabic
                      ? 'في الغرفة ${widget.memberCount} لاعب. اللعبة بتفتح للاعبين اللي في الغرفة لحد $_players، والباقي مكانهم محفوظ للدعوات.'
                      : 'The room has ${widget.memberCount} players. The game takes up to $_players of them; the rest of the seats are for invites.',
                  style: TextStyle(color: _mutedColor, fontSize: 11.5),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(context, <String, dynamic>{
                    'gameType': _game,
                    'maxPlayers': _players,
                  }),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    widget.isArabic ? 'ابدأ اللعبة' : 'Start the game',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.cyanBright,
                    foregroundColor: KivooTheme.tealInk,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
