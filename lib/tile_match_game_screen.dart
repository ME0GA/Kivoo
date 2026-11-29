import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'sound_manager.dart';
import 'tile_match/triple_tile_engine.dart';

/// Triple Tile (a.k.a. Tile Match) rebuilt to follow the reference game:
/// a layered pile you clear into a 7 slot tray, a public storage box shared
/// with your team, power-ups, and a team race: 3 vs 3, and if anyone on your
/// team clears their board the whole team wins. When your tray fills you do
/// not lose right away - you wait for a teammate's rescue (a luck card or
/// emptying the collection area), as long as the team still has rescues.
///
/// The rules live in [TripleTileEngine]; this file is only the look and feel.
class TileMatchGameScreen extends StatefulWidget {
  final String roomCode;
  final String currentLanguage;
  final bool isDarkMode;

  const TileMatchGameScreen({
    super.key,
    this.roomCode = '',
    required this.currentLanguage,
    required this.isDarkMode,
  });

  @override
  State<TileMatchGameScreen> createState() => _TileMatchGameScreenState();
}

class _Bot {
  _Bot({required this.name, required this.avatar, required this.speed});

  final String name;
  final String avatar;
  final double speed;
  double progress = 0;
  bool finished = false;

  /// Teammates only: paused, waiting for the player's help.
  bool needsHelp = false;

  /// Teammates only: out of the round after being stuck too long.
  bool out = false;
  int helpTicksLeft = 0;
}

class _TileMatchGameScreenState extends State<TileMatchGameScreen> {
  static const Color _sand = Color(0xFFF3DFAE);
  static const Color _sandDeep = Color(0xFFE9CD93);
  static const Color _woodDark = Color(0xFF6E3B17);
  static const Color _woodMid = Color(0xFF9C5E28);
  static const Color _ink = Color(0xFF3E2A15);
  static const Color _teamGreen = Color(0xFF4E9B47);
  static const Color _enemyRed = Color(0xFFC0533F);

  final Random _rng = Random();

  late TripleTileEngine _engine;
  late int _level;
  int _secondsLeft = 0;
  Timer? _clock;
  Timer? _raceTimer;
  Timer? _hintTimer;
  Timer? _helpTimer;

  List<_Bot> _opponents = <_Bot>[];
  List<_Bot> _mates = <_Bot>[];
  bool _hammerMode = false;
  int? _armedStorage;
  BoardTile? _hintTile;

  bool _roundOver = false;
  bool _won = false;
  String _endReason = '';
  int _rank = 6;

  // Team-rescue state.
  bool _stuck = false;
  bool _stuckNoMates = false;
  int _stuckSecondsLeft = 0;

  int _lastCoins = 0;
  int _ticks = 0;
  final List<BoardTile?> _storageSnapshot = List<BoardTile?>.filled(
    TripleTileEngine.storageSlots,
    null,
  );
  final List<int> _storageAge = List<int>.filled(
    TripleTileEngine.storageSlots,
    0,
  );

  bool get _isArabic => !widget.currentLanguage.toLowerCase().startsWith('en');

  static const Map<String, String> _ar = <String, String>{
    'orders': 'قائمة الطلبات',
    'storage': 'المستودع العام',
    'level': 'المستوى',
    'you': 'أنت',
    'yourTeam': 'فريقك',
    'opponents': 'الخصوم',
    'rescues': 'مساعدات',
    'rank': 'المركز',
    'score': 'النقاط',
    'coins': 'العملات',
    'teamCoins': 'عملات الفريق',
    'won': 'فريقك كسب! 🏆',
    'lost': 'فريقك خسر',
    'timeUp': 'خلص الوقت',
    'trayFull': 'الشريط اتملى ومفيش مساعدات فاضلة',
    'noHelpReason': 'الشريط اتملى ومحدش في الفريق لحق يساعدك',
    'enemyWonReason': 'حد من فريق الخصم خلّص لوحته الأول',
    'mateWonReason': 'زميلك خلّص لوحته الأول، الفريق كله كسب!',
    'playAgain': 'من جديد',
    'nextLevel': 'المستوى اللي بعده',
    'exit': 'خروج',
    'blocked': 'البلاطة دي مغطّاة، شيل اللي فوقها الأول',
    'storageFull': 'المستودع مليان',
    'noCharges': 'مفيش استخدامات فاضلة',
    'storageHint': 'اضغط على خانة في المستودع بعدين اختار بلاطة، أو اضغط مطوّل على البلاطة',
    'hammerMode': 'وضع المطرقة: اختار بلاطة تشيلها',
    'undo': 'تراجع',
    'hammer': 'مطرقة',
    'shuffle': 'خلط',
    'hint': 'تلميح',
    'stuckTitle': 'الشريط اتملى!',
    'stuckWait': 'مستنيين حد من فريقك يساعدك…',
    'stuckNoMates': 'مفيش حد في فريقك يقدر يساعدك!',
    'giveUp': 'استسلم',
    'luckCard': 'بعتتلك ورقة الحظ 🍀 وفرّغت خانة',
    'emptied': 'فرّغتلك منطقة التجميع ✨',
    'gift': 'بعتتلك بلاطة في المستودع 🎁',
    'tookTile': 'خدت بلاطة من المستودع',
    'helpMe': 'ساعدني!',
    'helpedMate': 'ساعدت زميلك، كملوا 💪',
    'mateOut': 'خرج من الجولة',
    'orderReward': 'مكافأة الطلبات لك ولفريقك',
  };

  static const Map<String, String> _en = <String, String>{
    'orders': 'Orders',
    'storage': 'Public storage',
    'level': 'Level',
    'you': 'You',
    'yourTeam': 'Your team',
    'opponents': 'Opponents',
    'rescues': 'Rescues',
    'rank': 'Rank',
    'score': 'Score',
    'coins': 'Coins',
    'teamCoins': 'Team coins',
    'won': 'Your team won! 🏆',
    'lost': 'Your team lost',
    'timeUp': 'Time is up',
    'trayFull': 'The tray filled and the team is out of rescues',
    'noHelpReason': 'The tray filled and no teammate could help in time',
    'enemyWonReason': 'Someone on the other team cleared their board first',
    'mateWonReason': 'Your teammate cleared their board first - the whole team wins!',
    'playAgain': 'Play again',
    'nextLevel': 'Next level',
    'exit': 'Exit',
    'blocked': 'That tile is covered. Clear the tiles on top first.',
    'storageFull': 'Storage is full',
    'noCharges': 'No charges left',
    'storageHint': 'Tap a storage slot then a tile, or long-press a tile',
    'hammerMode': 'Hammer: pick a tile to remove',
    'undo': 'Undo',
    'hammer': 'Hammer',
    'shuffle': 'Shuffle',
    'hint': 'Hint',
    'stuckTitle': 'Tray is full!',
    'stuckWait': 'Waiting for a teammate to help you…',
    'stuckNoMates': 'No teammate can help you!',
    'giveUp': 'Give up',
    'luckCard': 'sent you a luck card 🍀 and freed a slot',
    'emptied': 'emptied your collection area ✨',
    'gift': 'dropped a tile in the storage for you 🎁',
    'tookTile': 'took a tile from the storage',
    'helpMe': 'Help me!',
    'helpedMate': 'You helped your teammate, keep going 💪',
    'mateOut': 'is out of the round',
    'orderReward': 'order reward for you and your team',
  };

  String _t(String key) => (_isArabic ? _ar : _en)[key] ?? key;

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();
    _level = 1;
    _startRound();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _raceTimer?.cancel();
    _hintTimer?.cancel();
    _helpTimer?.cancel();
    super.dispose();
  }

  void _startRound() {
    _clock?.cancel();
    _raceTimer?.cancel();
    _hintTimer?.cancel();
    _helpTimer?.cancel();

    final level = TripleTileLevel.forNumber(_level);
    _engine = TripleTileEngine(level: level);
    _secondsLeft = level.seconds;
    _roundOver = false;
    _won = false;
    _endReason = '';
    _rank = 6;
    _hammerMode = false;
    _armedStorage = null;
    _hintTile = null;
    _stuck = false;
    _stuckNoMates = false;
    _stuckSecondsLeft = 0;
    _lastCoins = 0;
    _ticks = 0;
    for (var i = 0; i < TripleTileEngine.storageSlots; i++) {
      _storageSnapshot[i] = null;
      _storageAge[i] = 0;
    }
    _opponents = _buildOpponents(level);
    _mates = _buildMates(level);

    _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _roundOver) {
        timer.cancel();
        return;
      }
      var lostNoHelp = false;
      setState(() {
        _secondsLeft -= 1;
        if (_stuckNoMates && _engine.isStuck) {
          _stuckSecondsLeft -= 1;
          if (_stuckSecondsLeft <= 0) {
            _engine.giveUp();
            lostNoHelp = true;
          }
        }
      });
      if (lostNoHelp) {
        _finish(won: false, reason: _t('noHelpReason'));
        return;
      }
      if (_secondsLeft <= 0) {
        _finish(won: false, reason: _t('timeUp'));
      }
    });

    _raceTimer = Timer.periodic(const Duration(milliseconds: 850), (timer) {
      if (!mounted || _roundOver) {
        timer.cancel();
        return;
      }
      _raceTick();
    });

    setState(() {});
  }

  List<_Bot> _buildOpponents(TripleTileLevel level) {
    final names = _isArabic
        ? const <String>['ماري', 'شمعة', 'نظرة']
        : const <String>['Marie', 'Sham', 'Nazra'];
    final avatars = const <String>['🦊', '🦁', '🐺'];
    final pace = level.seconds * 1.15;
    return List<_Bot>.generate(3, (index) {
      return _Bot(
        name: names[index],
        avatar: avatars[index],
        speed: (0.75 + _rng.nextDouble() * 0.5) / pace,
      );
    });
  }

  List<_Bot> _buildMates(TripleTileLevel level) {
    final names = _isArabic
        ? const <String>['بيسان', 'جودي']
        : const <String>['Basan', 'Judy'];
    final avatars = const <String>['🐪', '🦙'];
    final pace = level.seconds * 1.5;
    return List<_Bot>.generate(2, (index) {
      return _Bot(
        name: names[index],
        avatar: avatars[index],
        speed: (0.7 + _rng.nextDouble() * 0.55) / pace,
      );
    });
  }

  void _raceTick() {
    _ticks += 1;
    var enemyWon = false;
    var mateWon = false;
    final messages = <String>[];
    setState(() {
      for (final bot in _opponents) {
        if (bot.finished) continue;
        final step = bot.speed * (0.55 + _rng.nextDouble() * 1.05);
        bot.progress = (bot.progress + step).clamp(0.0, 1.0);
        if (bot.progress >= 1) {
          bot.finished = true;
          enemyWon = true;
        }
      }
      for (final mate in _mates) {
        if (mate.finished || mate.out) continue;
        if (mate.needsHelp) {
          mate.helpTicksLeft -= 1;
          if (mate.helpTicksLeft <= 0) {
            mate.needsHelp = false;
            mate.out = true;
            messages.add('${mate.name} ${_t('mateOut')}');
          }
          continue;
        }
        final step = mate.speed * (0.55 + _rng.nextDouble() * 1.05);
        mate.progress = (mate.progress + step).clamp(0.0, 1.0);
        if (mate.progress >= 1) {
          mate.finished = true;
          mateWon = true;
        }
      }
      messages.addAll(_teamEvents());
    });
    for (final message in messages) {
      _toast(message);
    }
    if (mateWon) {
      _finish(won: true, reason: _t('mateWonReason'));
    } else if (enemyWon) {
      _finish(won: false, reason: _t('enemyWonReason'));
    }
  }

  /// Simulated teammates using the shared storage and asking for help.
  /// Runs inside the race tick's setState; returns toast messages.
  List<String> _teamEvents() {
    final messages = <String>[];
    if (_roundOver || _engine.isOver || _engine.isStuck) return messages;

    for (var i = 0; i < TripleTileEngine.storageSlots; i++) {
      final tile = _engine.storage[i];
      if (identical(tile, _storageSnapshot[i])) {
        _storageAge[i] += 1;
      } else {
        _storageSnapshot[i] = tile;
        _storageAge[i] = 0;
      }
    }

    final active = _mates
        .where((m) => !m.out && !m.needsHelp && !m.finished)
        .toList();
    if (active.isEmpty) return messages;

    // A teammate drops a helpful tile into the public storage.
    if (_rng.nextDouble() < 0.05) {
      final symbol = _engine.mostNeededSymbol() ?? _randomBoardSymbol();
      if (symbol != null) {
        final mate = active[_rng.nextInt(active.length)];
        if (_engine.teammateDeposit(symbol, mate.name) != null) {
          messages.add('${mate.name} ${_t('gift')}');
        }
      }
    }

    // A teammate borrows a tile that sat in the storage too long.
    for (var i = 0; i < _engine.storage.length; i++) {
      if (_engine.storage[i] != null &&
          _storageAge[i] > 22 &&
          _rng.nextDouble() < 0.3) {
        final mate = active[_rng.nextInt(active.length)];
        _engine.teammateTake(i);
        messages.add('${mate.name} ${_t('tookTile')}');
        break;
      }
    }

    // A teammate gets stuck and asks the player for help.
    if (_ticks > 25 &&
        !_mates.any((m) => m.needsHelp) &&
        _rng.nextDouble() < 0.012) {
      final candidates = _mates.where((m) => !m.out && !m.finished).toList();
      if (candidates.isNotEmpty) {
        final mate = candidates[_rng.nextInt(candidates.length)];
        mate.needsHelp = true;
        mate.helpTicksLeft = 18;
      }
    }
    return messages;
  }

  String? _randomBoardSymbol() {
    final onBoard = _engine.tiles.where((t) => t.onBoard).toList();
    if (onBoard.isEmpty) return null;
    return onBoard[_rng.nextInt(onBoard.length)].symbol;
  }

  void _finish({required bool won, required String reason}) {
    if (_roundOver) return;
    _clock?.cancel();
    _raceTimer?.cancel();
    _helpTimer?.cancel();
    final playerProgress = won ? 1.0 : _engine.progress;
    final everyone = <_Bot>[..._opponents, ..._mates];
    final ahead = everyone
        .where((b) => b.progress > playerProgress + 0.001)
        .length;
    setState(() {
      _roundOver = true;
      _stuck = false;
      _won = won;
      _endReason = reason;
      _rank = (ahead + 1).clamp(1, 6);
    });
  }

  void _onStuck() {
    _helpTimer?.cancel();
    final helpers = _mates
        .where((m) => !m.out && !m.needsHelp && !m.finished)
        .toList();
    setState(() {
      _stuck = true;
      _stuckNoMates = helpers.isEmpty;
      _stuckSecondsLeft = 6;
    });
    if (helpers.isEmpty) return;

    final helper = helpers[_rng.nextInt(helpers.length)];
    final delay = Duration(milliseconds: 2600 + _rng.nextInt(2600));
    _helpTimer = Timer(delay, () {
      if (!mounted || !_engine.isStuck || _roundOver) return;
      final empty = _engine.tray.length >= 6 && _rng.nextBool();
      final outcome = empty
          ? _engine.rescueByEmptyingTray()
          : _engine.rescueWithLuckCard();
      if (outcome.kind == MoveKind.rescued) {
        setState(() {
          _stuck = false;
          _stuckNoMates = false;
        });
        _toast(empty
            ? '${helper.name} ${_t('emptied')}'
            : '${helper.name} ${_t('luckCard')}');
      }
    });
  }

  // ------------------------------------------------------------- interaction

  void _afterMove(MoveOutcome outcome) {
    if (!mounted) return;
    setState(() {
      if (outcome.kind == MoveKind.matched || outcome.kind == MoveKind.moved) {
        _hammerMode = false;
        _armedStorage = null;
        _hintTile = null;
      }
    });

    switch (outcome.kind) {
      case MoveKind.blocked:
        _toast(_t('blocked'));
      case MoveKind.storageFull:
        _toast(_t('storageFull'));
      case MoveKind.noCharges:
        _toast(_t('noCharges'));
      case MoveKind.stuck:
        _onStuck();
      case MoveKind.trayFull:
        if (_engine.status == MoveKind.lost) {
          _finish(won: false, reason: _t('trayFull'));
        }
      case MoveKind.won:
        _finish(won: true, reason: _t('won'));
      default:
        break;
    }

    // A finished order pays the whole team: call it out when coins jump.
    if (_engine.coins > _lastCoins) {
      final gained = _engine.coins - _lastCoins;
      _toast('+$gained 🪙 ${_t('orderReward')}');
    }
    _lastCoins = _engine.coins;

    if (_engine.status == MoveKind.won && !_roundOver) {
      _finish(won: true, reason: _t('won'));
    }
    if (_engine.status == MoveKind.lost && !_roundOver) {
      _finish(won: false, reason: _t('trayFull'));
    }
  }

  void _onTileTap(BoardTile tile) {
    if (_roundOver || _stuck) return;

    if (_hammerMode) {
      _afterMove(_engine.useHammer(tile.id));
      return;
    }

    final armed = _armedStorage;
    if (armed != null) {
      _afterMove(_engine.sendToStorage(tile.id));
      return;
    }

    _afterMove(_engine.tapTile(tile.id));
  }

  void _onTileLongPress(BoardTile tile) {
    if (_roundOver || _stuck) return;
    _afterMove(_engine.sendToStorage(tile.id));
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
        backgroundColor: _ink,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 205),
      ),
    );
  }

  void _toggleHammer() {
    if (_roundOver) return;
    if (_engine.hammerCharges <= 0) {
      _toast(_t('noCharges'));
      return;
    }
    setState(() {
      _hammerMode = !_hammerMode;
      _armedStorage = null;
      if (_hammerMode) _toast(_t('hammerMode'));
    });
  }

  void _pressUndo() {
    if (_roundOver) return;
    final outcome = _engine.useUndo();
    if (_stuck && outcome.kind == MoveKind.undone) {
      _helpTimer?.cancel();
      setState(() {
        _stuck = false;
        _stuckNoMates = false;
      });
      return;
    }
    _afterMove(outcome);
  }

  void _pressShuffle() {
    if (_roundOver || _stuck) return;
    _afterMove(_engine.useShuffle());
  }

  void _pressHint() {
    if (_roundOver || _stuck) return;
    final tile = _engine.hintTile();
    if (tile == null) return;
    setState(() {
      _hintTile = tile;
    });
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      setState(() => _hintTile = null);
    });
  }

  void _onStorageTap(int slot) {
    if (_roundOver || _stuck) return;
    if (slot >= _engine.unlockedStorage) {
      _toast(_t('storageFull'));
      return;
    }
    final tile = _engine.storage[slot];
    if (tile != null) {
      _afterMove(_engine.takeFromStorage(slot));
      return;
    }
    setState(() {
      _armedStorage = _armedStorage == slot ? null : slot;
      _hammerMode = false;
      if (_armedStorage != null) _toast(_t('storageHint'));
    });
  }

  void _onMateTap(_Bot mate) {
    if (_roundOver || !mate.needsHelp) return;
    setState(() {
      mate.needsHelp = false;
      mate.progress = (mate.progress + 0.08).clamp(0.0, 1.0);
    });
    _toast(_t('helpedMate'));
  }

  void _pressGiveUp() {
    if (!_stuck) return;
    _helpTimer?.cancel();
    _engine.giveUp();
    _finish(won: false, reason: _t('noHelpReason'));
  }

  // -------------------------------------------------------------- rendering

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _sand,
        body: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: widget.isDarkMode
                        ? const <Color>[Color(0xFF3B2B1D), Color(0xFF241811)]
                        : const <Color>[Color(0xFFF9EBC6), _sandDeep],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: CustomPaint(
                painter: _DesertPainter(dark: widget.isDarkMode),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  _buildHeader(),
                  _buildMateStrip(),
                  Expanded(child: _buildBoard()),
                  _buildStorage(),
                  const SizedBox(height: 6),
                  _buildTray(),
                  const SizedBox(height: 8),
                  _buildPowerUps(),
                  const SizedBox(height: 8),
                ],
              ),
            ),
            if (_stuck && !_roundOver) _buildStuckOverlay(),
            if (_roundOver) _buildResultOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    // The reference keeps the order card on the left and the racers on the
    // right in both languages, so this row stays LTR.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 10, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBackButton(),
            const SizedBox(width: 6),
            _buildOrderCard(),
            const SizedBox(width: 8),
            Expanded(child: _buildOpponentRow()),
          ],
        ),
      ),
    );
  }

  Widget _buildBackButton() {
    return GestureDetector(
      onTap: () => Navigator.of(context).maybePop(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFF66BB6A), Color(0xFF388E3C)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF2E7D32), width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          _isArabic ? Icons.arrow_forward_ios_rounded : Icons.arrow_back_ios_new_rounded,
          size: 15,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildOrderCard() {
    final order = _engine.order;
    return Container(
      width: 96,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFFB9763C), Color(0xFF8A4E20)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF5E3313), width: 2.5),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Screw heads in the corners, like the wooden sign in the reference.
          for (final alignment in const <Alignment>[
            Alignment.topLeft,
            Alignment.topRight,
            Alignment.bottomLeft,
            Alignment.bottomRight,
          ])
            Positioned.fill(
              child: Align(
                alignment: alignment,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF5E3313),
                    border: Border.all(color: const Color(0xFFD9A668), width: 1),
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _t('orders'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFF3DC),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    order == null ? '—' : '${order.target}×',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      shadows: <Shadow>[
                        Shadow(color: Color(0xFF5E3313), blurRadius: 2),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    order?.symbol ?? '🍬',
                    style: const TextStyle(fontSize: 18),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: order?.progress ?? 0,
                      minHeight: 9,
                      backgroundColor: const Color(0xFF5E3313),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFFFD84D),
                      ),
                    ),
                  ),
                  Positioned(
                    left: -4,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: <Color>[Color(0xFFFFE082), Color(0xFFF5A623)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF8A5A00),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '${_engine.coins}',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF5E3313),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOpponentRow() {
    final minutes = (_secondsLeft ~/ 60).toString().padLeft(1, '0');
    final seconds = (_secondsLeft % 60).toString().padLeft(2, '0');

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _opponents
              .map(
                (bot) => _buildPlayerChip(
                  name: bot.name,
                  avatar: bot.avatar,
                  progress: bot.progress,
                  frame: _enemyRed,
                  highlight: false,
                  dimmed: bot.finished,
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: _ink.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF8A6A42), width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.timer_rounded, size: 12, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                '$minutes:$seconds',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_t('level')} $_level',
                style: const TextStyle(
                  color: Color(0xFFFFD84D),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMateStrip() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mate in _mates.take(1)) _buildMateChip(mate),
            const SizedBox(width: 6),
            _buildPlayerChip(
              name: _t('you'),
              avatar: '😎',
              progress: _engine.progress,
              frame: const Color(0xFFF5A623),
              highlight: true,
              dimmed: false,
            ),
            const SizedBox(width: 6),
            for (final mate in _mates.skip(1)) _buildMateChip(mate),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _ink.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF8A6A42), width: 1),
              ),
              child: Text(
                '🍀 ${_engine.rescuesLeft}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMateChip(_Bot mate) {
    return GestureDetector(
      onTap: () => _onMateTap(mate),
      child: _buildPlayerChip(
        name: mate.out ? '${mate.name} ❌' : mate.name,
        avatar: mate.avatar,
        progress: mate.progress,
        frame: mate.needsHelp ? const Color(0xFFE94B4B) : _teamGreen,
        highlight: false,
        dimmed: mate.out,
        badge: mate.needsHelp ? _t('helpMe') : null,
      ),
    );
  }

  Widget _buildPlayerChip({
    required String name,
    required String avatar,
    required double progress,
    required Color frame,
    required bool highlight,
    bool dimmed = false,
    String? badge,
  }) {
    final percent = (progress * 100).round();
    return Opacity(
      opacity: dimmed ? 0.45 : 1,
      child: SizedBox(
        width: 56,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: highlight ? const Color(0xFF7ED957) : const Color(0xFFCDEB6B),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: _ink, width: 1.2),
              ),
              child: Text(
                '$percent%',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: _ink,
                ),
              ),
            ),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: highlight
                      ? const <Color>[Color(0xFFFFE9A8), Color(0xFFF5C95C)]
                      : const <Color>[Color(0xFFFFF7E6), Color(0xFFEAD9B8)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border.all(color: frame, width: 2.5),
                boxShadow: badge != null
                    ? <BoxShadow>[
                        BoxShadow(
                          color: const Color(0xFFE94B4B).withValues(alpha: 0.6),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(avatar, style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(height: 2),
            Text(
              badge ?? name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: badge != null
                    ? const Color(0xFFE94B4B)
                    : (widget.isDarkMode ? Colors.white70 : _ink),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBoard() {
    final cols = _engine.level.columns.toDouble();
    final rows = _engine.level.rows.toDouble();

    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = min(
          (constraints.maxWidth - 8) / cols,
          (constraints.maxHeight - 4) / rows,
        );
        final boardWidth = cols * cell;
        final boardHeight = rows * cell;
        final offsetX = (constraints.maxWidth - boardWidth) / 2;
        final offsetY = (constraints.maxHeight - boardHeight) / 2;

        final visible = _engine.tiles.where((t) => t.onBoard).toList()
          ..sort((a, b) => a.layer.compareTo(b.layer));

        return Stack(
          children: visible.map((tile) {
            return Positioned(
              left: offsetX + tile.x * cell,
              top: offsetY + tile.y * cell,
              width: cell,
              height: cell,
              child: _buildTile(tile, cell),
            );
          }).toList(),
        );
      },
    );
  }

  /// A chunky physical tile: a darker side face peeks out at the bottom, so
  /// the pile reads as stacked stone, not flat stickers.
  Widget _buildTile(BoardTile tile, double cell) {
    final playable = !tile.covered;
    final hinted = _hintTile?.id == tile.id;
    final pad = cell * 0.045;
    final depth = cell * 0.10;
    final radius = cell * 0.18;

    final face = playable
        ? const <Color>[Color(0xFFFFFDF5), Color(0xFFF2E3C0)]
        : const <Color>[Color(0xFFE4D4B1), Color(0xFFCDB893)];
    final side = playable ? const Color(0xFFC7A678) : const Color(0xFF93805F);
    final edge = playable ? const Color(0xFFAB8757) : const Color(0xFF7F6E52);

    return Padding(
      padding: EdgeInsets.all(pad),
      child: GestureDetector(
        onTap: () => _onTileTap(tile),
        onLongPress: () => _onTileLongPress(tile),
        child: Stack(
          children: [
            Positioned.fill(
              child: Container(
                margin: EdgeInsets.only(top: depth),
                decoration: BoxDecoration(
                  color: side,
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: EdgeInsets.only(bottom: depth),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: face,
                  ),
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: hinted ? const Color(0xFFFFC531) : edge,
                    width: hinted ? 3 : max(1.0, cell * 0.05),
                  ),
                  boxShadow: playable
                      ? <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: cell * 0.12,
                            offset: Offset(0, cell * 0.05),
                          ),
                        ]
                      : null,
                ),
                alignment: Alignment.center,
                child: Opacity(
                  opacity: playable ? 1 : 0.45,
                  child: Text(
                    tile.symbol,
                    style: TextStyle(
                      fontSize: cell * 0.48,
                      shadows: playable
                          ? const <Shadow>[
                              Shadow(
                                color: Color(0x33000000),
                                blurRadius: 2,
                                offset: Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStorage() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Column(
        children: [
          Text(
            _t('storage'),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: widget.isDarkMode ? Colors.white70 : _ink,
              shadows: const <Shadow>[
                Shadow(color: Color(0x40FFFFFF), blurRadius: 2),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            height: 46,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFF4A7DD6), Color(0xFF2E5BB8)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: List<Widget>.generate(TripleTileEngine.storageSlots, (
                index,
              ) {
                final locked = index >= _engine.unlockedStorage;
                final tile = _engine.storage[index];
                final armed = _armedStorage == index;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GestureDetector(
                    onTap: () => _onStorageTap(index),
                    child: Container(
                      width: 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: locked
                              ? const <Color>[Color(0xFF8B5A2B), Color(0xFF6E451F)]
                              : (armed
                                    ? const <Color>[Color(0xFFFFF3C4), Color(0xFFF5DF9E)]
                                    : const <Color>[Color(0xFF24448A), Color(0xFF1B356B)]),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: armed
                              ? const Color(0xFFFFC531)
                              : const Color(0xFF15264D),
                          width: armed ? 2.5 : 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          locked
                              ? const Text('🔒', style: TextStyle(fontSize: 15))
                              : (tile != null
                                    ? Text(
                                        tile.symbol,
                                        style: const TextStyle(fontSize: 19),
                                      )
                                    : Text(
                                        '+',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white.withValues(
                                            alpha: 0.85,
                                          ),
                                        ),
                                      )),
                          if (tile != null && tile.isGift)
                            const Positioned(
                              top: -7,
                              right: -7,
                              child: Text('🎁', style: TextStyle(fontSize: 11)),
                            ),
                          Positioned(
                            bottom: 0,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTray() {
    final fill = _engine.tray.length / TripleTileEngine.trayLimit;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFC08047), _woodMid, Color(0xFF7E4519)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: List<Widget>.generate(TripleTileEngine.trayLimit, (
                index,
              ) {
                final tile = index < _engine.tray.length
                    ? _engine.tray[index]
                    : null;
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[Color(0xFF4A2A10), Color(0xFF5E3313)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFF3A1F0B),
                        width: 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      child: tile == null
                          ? const SizedBox.shrink()
                          : Container(
                              key: ValueKey<int>(tile.id),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: <Color>[
                                    Color(0xFFFFFDF5),
                                    Color(0xFFEFDCB6),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFAB8757),
                                  width: 1.5,
                                ),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.3),
                                    blurRadius: 3,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                tile.symbol,
                                style: const TextStyle(fontSize: 20),
                              ),
                            ),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fill.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: _ink.withValues(alpha: 0.25),
              valueColor: AlwaysStoppedAnimation<Color>(
                fill >= 0.85 ? const Color(0xFFE94B4B) : const Color(0xFF9C4DFF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPowerUps() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildPowerButton(
          icon: Icons.gavel_rounded,
          count: _engine.hammerCharges,
          active: _hammerMode,
          onTap: _toggleHammer,
          label: _t('hammer'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.undo_rounded,
          count: _engine.undoCharges,
          active: false,
          onTap: _pressUndo,
          label: _t('undo'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.shuffle_rounded,
          count: _engine.shuffleCharges,
          active: false,
          onTap: _pressShuffle,
          label: _t('shuffle'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.search_rounded,
          count: -1,
          active: _hintTile != null,
          onTap: _pressHint,
          label: _t('hint'),
        ),
      ],
    );
  }

  Widget _buildPowerButton({
    required IconData icon,
    required int count,
    required bool active,
    required VoidCallback onTap,
    required String label,
  }) {
    return Semantics(
      label: label,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 54,
              height: 50,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: active
                      ? const <Color>[Color(0xFFFFE082), Color(0xFFFFC531)]
                      : const <Color>[Color(0xFFFFF3B8), Color(0xFFF2C93C)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active ? const Color(0xFFE07A00) : const Color(0xFF9C7600),
                  width: 2.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, size: 24, color: _ink),
            ),
            if (count >= 0)
              Positioned(
                top: -6,
                left: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Colors.white, width: 1),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStuckOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFFFF7E6), Color(0xFFF3E3C0)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFE94B4B), width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🐪💨', style: TextStyle(fontSize: 34)),
                const SizedBox(height: 8),
                Text(
                  _t('stuckTitle'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _stuckNoMates
                      ? '${_t('stuckNoMates')} $_stuckSecondsLeft'
                      : _t('stuckWait'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B5233),
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    backgroundColor: _ink.withValues(alpha: 0.2),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFE94B4B),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '🍀 ${_engine.rescuesLeft} • ${_t('rescues')}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: _pressGiveUp,
                  child: Text(
                    _t('giveUp'),
                    style: const TextStyle(
                      color: Color(0xFFB03A2E),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: widget.isDarkMode
                    ? const <Color>[Color(0xFF3A2C1E), Color(0xFF2B2118)]
                    : const <Color>[Color(0xFFFFFDF5), Color(0xFFF3E5C5)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: _won ? const Color(0xFFF5CE3E) : const Color(0xFFB03A2E),
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _won ? _t('won') : _t('lost'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: widget.isDarkMode ? Colors.white : _ink,
                  ),
                ),
                if (_endReason.isNotEmpty && _endReason != _t('won')) ...[
                  const SizedBox(height: 6),
                  Text(
                    _endReason,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStat(_t('rank'), '$_rank / 6'),
                    _buildStat(_t('score'), '${_engine.score}'),
                    _buildStat(_t('coins'), '${_engine.coins}'),
                  ],
                ),
                if (_engine.teamCoins > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    '🪙 ${_engine.teamCoins} ${_t('teamCoins')}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF8A6A42),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (_won)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF7ED957),
                        foregroundColor: _ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        setState(() {
                          _level += 1;
                          _startRound();
                        });
                      },
                      child: Text(
                        _t('nextLevel'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.isDarkMode
                              ? Colors.white
                              : _ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () {
                          setState(_startRound);
                        },
                        child: Text(
                          _t('playAgain'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.isDarkMode
                              ? Colors.white
                              : _ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: Text(
                          _t('exit'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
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

  Widget _buildStat(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: widget.isDarkMode ? Colors.white : _ink,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: Colors.grey),
        ),
      ],
    );
  }
}

/// The desert backdrop from the reference: a low sun, layered dunes and a
/// couple of cactus silhouettes, kept soft so the pile stays readable.
class _DesertPainter extends CustomPainter {
  const _DesertPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Sun with a soft glow, upper right.
    final sunCenter = Offset(w * 0.78, h * 0.09);
    final glow = Paint()
      ..shader = RadialGradient(
        colors: dark
            ? const <Color>[Color(0x40FFE9A8), Color(0x00FFE9A8)]
            : const <Color>[Color(0x73FFE9A8), Color(0x00FFE9A8)],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: w * 0.30));
    canvas.drawCircle(sunCenter, w * 0.30, glow);
    canvas.drawCircle(
      sunCenter,
      w * 0.055,
      Paint()..color = dark ? const Color(0x66FFE9A8) : const Color(0xFFFFE9A8),
    );

    // Two birds.
    final birdPaint = Paint()
      ..color = dark ? const Color(0x55B89A63) : const Color(0x99000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    void bird(double x, double y, double s) {
      final path = Path()
        ..moveTo(x - s, y)
        ..quadraticBezierTo(x - s / 2, y - s * 0.8, x, y)
        ..quadraticBezierTo(x + s / 2, y - s * 0.8, x + s, y);
      canvas.drawPath(path, birdPaint);
    }

    bird(w * 0.22, h * 0.07, 7);
    bird(w * 0.30, h * 0.10, 5);

    // Dunes, back to front.
    void dune(double baseY, double lift, Color color) {
      final path = Path()
        ..moveTo(0, baseY)
        ..quadraticBezierTo(w * 0.25, baseY - lift, w * 0.5, baseY)
        ..quadraticBezierTo(w * 0.75, baseY + lift * 0.6, w, baseY - lift * 0.4)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    if (dark) {
      dune(h * 0.34, h * 0.05, const Color(0xFF544027));
      dune(h * 0.52, h * 0.06, const Color(0xFF46331F));
      dune(h * 0.72, h * 0.07, const Color(0xFF382818));
    } else {
      dune(h * 0.34, h * 0.05, const Color(0xFFF0D6A0));
      dune(h * 0.52, h * 0.06, const Color(0xFFE7C88C));
      dune(h * 0.72, h * 0.07, const Color(0xFFDEB87E));
    }

    // Cactus silhouettes.
    final cactusPaint = Paint()
      ..color = dark ? const Color(0xFF2E2013) : const Color(0x59B89A63);
    void cactus(double x, double y, double s) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - s * 0.10, y - s, s * 0.20, s),
          Radius.circular(s * 0.10),
        ),
        cactusPaint,
      );
      // Arms.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - s * 0.38, y - s * 0.62, s * 0.16, s * 0.42),
          Radius.circular(s * 0.08),
        ),
        cactusPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x + s * 0.22, y - s * 0.72, s * 0.16, s * 0.52),
          Radius.circular(s * 0.08),
        ),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x - s * 0.38, y - s * 0.30, s * 0.38, s * 0.14),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x, y - s * 0.40, s * 0.38, s * 0.14),
        cactusPaint,
      );
    }

    cactus(w * 0.10, h * 0.38, h * 0.045);
    cactus(w * 0.92, h * 0.58, h * 0.055);

    // A few stones in the foreground sand.
    final stonePaint = Paint()
      ..color = dark ? const Color(0xFF2E2013) : const Color(0x40B89A63);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.16, h * 0.86),
        width: w * 0.06,
        height: w * 0.025,
      ),
      stonePaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.85, h * 0.80),
        width: w * 0.05,
        height: w * 0.02,
      ),
      stonePaint,
    );
  }

  @override
  bool shouldRepaint(_DesertPainter oldDelegate) => oldDelegate.dark != dark;
}
