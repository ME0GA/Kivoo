import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'sound_manager.dart';
import 'tile_match/triple_tile_engine.dart';

/// Triple Tile (a.k.a. Tile Match) rebuilt to follow the reference game:
/// a layered pile you clear into a 7 slot tray, a storage box, power-ups,
/// a live race against three opponents and a per-round order.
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
}

class _TileMatchGameScreenState extends State<TileMatchGameScreen> {
  static const Color _sand = Color(0xFFF3DFAE);
  static const Color _sandDeep = Color(0xFFE9CD93);
  static const Color _woodDark = Color(0xFF6E3B17);
  static const Color _ink = Color(0xFF3E2A15);

  final Random _rng = Random();

  late TripleTileEngine _engine;
  late int _level;
  int _secondsLeft = 0;
  Timer? _clock;
  Timer? _botTimer;
  Timer? _hintTimer;

  List<_Bot> _bots = <_Bot>[];
  bool _hammerMode = false;
  int? _armedStorage;
  BoardTile? _hintTile;

  bool _roundOver = false;
  bool _won = false;
  String _endReason = '';
  int _rank = 4;

  bool get _isArabic => !widget.currentLanguage.toLowerCase().startsWith('en');

  static const Map<String, String> _ar = <String, String>{
    'orders': 'قائمة الطلبات',
    'storage': 'المستودع العام',
    'level': 'المستوى',
    'you': 'أنت',
    'rank': 'المركز',
    'score': 'النقاط',
    'coins': 'العملات',
    'won': 'كسبت الجولة! 🏆',
    'lost': 'خسرت الجولة',
    'timeUp': 'خلص الوقت',
    'trayFull': 'الشريط اتملى ومفيش ٣ متطابقين',
    'raceLost': 'حد سبقك وخلّص اللوحة',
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
  };

  static const Map<String, String> _en = <String, String>{
    'orders': 'Orders',
    'storage': 'Storage',
    'level': 'Level',
    'you': 'You',
    'rank': 'Rank',
    'score': 'Score',
    'coins': 'Coins',
    'won': 'You won! 🏆',
    'lost': 'You lost',
    'timeUp': 'Time is up',
    'trayFull': 'The tray filled with no triple',
    'raceLost': 'Someone else cleared the board first',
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
    _botTimer?.cancel();
    _hintTimer?.cancel();
    super.dispose();
  }

  void _startRound() {
    _clock?.cancel();
    _botTimer?.cancel();
    _hintTimer?.cancel();

    final level = TripleTileLevel.forNumber(_level);
    _engine = TripleTileEngine(level: level);
    _secondsLeft = level.seconds;
    _roundOver = false;
    _won = false;
    _endReason = '';
    _rank = 4;
    _hammerMode = false;
    _armedStorage = null;
    _hintTile = null;
    _bots = _buildBots(level);

    _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_roundOver) {
        timer.cancel();
        return;
      }
      setState(() {
        _secondsLeft -= 1;
      });
      if (_secondsLeft <= 0) {
        _finish(won: false, reason: _t('timeUp'));
      }
    });

    _botTimer = Timer.periodic(const Duration(milliseconds: 900), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_roundOver) {
        timer.cancel();
        return;
      }
      var someoneFinished = false;
      setState(() {
        for (final bot in _bots) {
          if (bot.finished) continue;
          final step = bot.speed * (0.55 + _rng.nextDouble() * 1.05);
          bot.progress = (bot.progress + step).clamp(0.0, 1.0);
          if (bot.progress >= 1) {
            bot.finished = true;
            someoneFinished = true;
          }
        }
      });
      if (someoneFinished) {
        _finish(won: false, reason: _t('raceLost'));
      }
    });

    setState(() {});
  }

  List<_Bot> _buildBots(TripleTileLevel level) {
    final names = _isArabic
        ? const <String>['ماري', 'شمعة', 'نظرة']
        : const <String>['Marie', 'Sham', 'Nazra'];
    final avatars = const <String>['🧑‍🎤', '🧕', '🧑‍💼'];
    final pace = level.seconds * 1.15;
    return List<_Bot>.generate(3, (index) {
      return _Bot(
        name: names[index],
        avatar: avatars[index],
        speed: (0.75 + _rng.nextDouble() * 0.5) / pace,
      );
    });
  }

  void _finish({required bool won, required String reason}) {
    if (_roundOver) return;
    _clock?.cancel();
    _botTimer?.cancel();
    final playerProgress = _engine.progress;
    final ahead = _bots.where((b) => b.progress > playerProgress + 0.001).length;
    setState(() {
      _roundOver = true;
      _won = won;
      _endReason = reason;
      _rank = won ? 1 : (ahead + 1).clamp(1, 4);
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
      case MoveKind.trayFull:
        if (_engine.status == MoveKind.lost) {
          _finish(won: false, reason: _t('trayFull'));
        }
      case MoveKind.won:
        _finish(won: true, reason: _t('won'));
      default:
        break;
    }

    if (_engine.status == MoveKind.won && !_roundOver) {
      _finish(won: true, reason: _t('won'));
    }
    if (_engine.status == MoveKind.lost && !_roundOver) {
      _finish(won: false, reason: _t('trayFull'));
    }
  }

  void _onTileTap(BoardTile tile) {
    if (_roundOver) return;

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
    if (_roundOver) return;
    _afterMove(_engine.sendToStorage(tile.id));
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
        backgroundColor: _ink,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 150),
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
    _afterMove(_engine.useUndo());
  }

  void _pressShuffle() {
    if (_roundOver) return;
    _afterMove(_engine.useShuffle());
  }

  void _pressHint() {
    if (_roundOver) return;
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
    if (_roundOver) return;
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
                        ? const <Color>[Color(0xFF4A3421), Color(0xFF2C1E12)]
                        : const <Color>[Color(0xFFF7E7C2), _sandDeep],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  _buildHeader(),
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
        padding: const EdgeInsets.fromLTRB(8, 8, 10, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBackButton(),
            const SizedBox(width: 6),
            _buildOrderCard(),
            const SizedBox(width: 8),
            Expanded(child: _buildRaceRow()),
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
          color: const Color(0xFF4CAF50),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF2E7D32), width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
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
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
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
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFC531),
                    shape: BoxShape.circle,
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
    );
  }

  Widget _buildRaceRow() {
    final playerProgress = _engine.progress;
    final minutes = (_secondsLeft ~/ 60).toString().padLeft(1, '0');
    final seconds = (_secondsLeft % 60).toString().padLeft(2, '0');

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPlayerChip(
              name: _t('you'),
              avatar: '😎',
              progress: playerProgress,
              highlight: true,
            ),
            ..._bots.map(
              (bot) => _buildPlayerChip(
                name: bot.name,
                avatar: bot.avatar,
                progress: bot.progress,
                highlight: false,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: _ink.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.timer_rounded,
                    size: 12,
                    color: Colors.white,
                  ),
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
        ),
      ],
    );
  }

  Widget _buildPlayerChip({
    required String name,
    required String avatar,
    required double progress,
    required bool highlight,
  }) {
    final percent = (progress * 100).round();
    return SizedBox(
      width: 58,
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
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: highlight
                  ? const Color(0xFFFFE082)
                  : Colors.white.withValues(alpha: 0.85),
              border: Border.all(
                color: highlight ? const Color(0xFFF5A623) : _ink,
                width: 2.5,
              ),
            ),
            alignment: Alignment.center,
            child: Text(avatar, style: const TextStyle(fontSize: 19)),
          ),
          const SizedBox(height: 2),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: widget.isDarkMode ? Colors.white70 : _ink,
            ),
          ),
        ],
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

  Widget _buildTile(BoardTile tile, double cell) {
    final playable = !tile.covered;
    final hinted = _hintTile?.id == tile.id;
    final padding = cell * 0.04;

    return Padding(
      padding: EdgeInsets.all(padding),
      child: GestureDetector(
        onTap: () => _onTileTap(tile),
        onLongPress: () => _onTileLongPress(tile),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: playable
                  ? const <Color>[Color(0xFFFFFDF6), Color(0xFFF0DFBE)]
                  : const <Color>[Color(0xFFA89274), Color(0xFF7E6B51)],
            ),
            borderRadius: BorderRadius.circular(cell * 0.2),
            border: Border.all(
              color: hinted
                  ? const Color(0xFFFFC531)
                  : (playable ? const Color(0xFFD3B183) : const Color(0xFF6A5A44)),
              width: hinted ? 3 : max(1.0, cell * 0.06),
            ),
            boxShadow: playable
                ? <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: cell * 0.14,
                      offset: Offset(0, cell * 0.07),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Opacity(
            opacity: playable ? 1 : 0.45,
            child: Text(
              tile.symbol,
              style: TextStyle(fontSize: cell * 0.5),
            ),
          ),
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
            ),
          ),
          const SizedBox(height: 2),
          Container(
            height: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFF3C6FD1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF24448A), width: 2.5),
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
                        color: locked
                            ? const Color(0xFF8B5A2B)
                            : (armed
                                  ? const Color(0xFFFFF3C4)
                                  : const Color(0xFF2E5BB8)),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: armed
                              ? const Color(0xFFFFC531)
                              : const Color(0xFF1B356B),
                          width: armed ? 2.5 : 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Stack(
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
                          Positioned(
                            bottom: 0,
                            child: Text(
                              '${TripleTileEngine.storageSlots - index}',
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
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFB9763C), Color(0xFF7E4519)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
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
                      color: const Color(0xFF5E3313).withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(6),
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
                                  colors: <Color>[
                                    Color(0xFFFFFDF6),
                                    Color(0xFFEFDCB6),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFD3B183),
                                  width: 1.5,
                                ),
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
                      : const <Color>[Color(0xFFFFF0A8), Color(0xFFF5CE3E)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active ? const Color(0xFFE07A00) : const Color(0xFFB88A00),
                  width: 2.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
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

  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 280,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: widget.isDarkMode ? const Color(0xFF2B2118) : Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFF5CE3E), width: 3),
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
                if (!_won && _endReason.isNotEmpty) ...[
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
                    _buildStat('${_t('rank')}', '$_rank / 4'),
                    _buildStat(_t('score'), '${_engine.score}'),
                    _buildStat(_t('coins'), '${_engine.coins}'),
                  ],
                ),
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
