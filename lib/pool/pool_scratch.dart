import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_spin.dart';
import 'pool_streaks.dart';
import 'pool_wallet.dart';

/// Scratch & Win (audit item 3, video 2 [03:00–03:12]).
///
/// 12 tiles, scratch to reveal. Match 3 of the same symbol to win that
/// symbol's prize (coins, cash, or a free spin). Every board is built
/// with exactly one triple, so every card can win. 3 plays per day
/// (Kivoo's own limit); the in-progress card survives leaving the
/// screen — reopening resumes the same card instead of spending a
/// new play.
///
/// Local only (SharedPreferences + the local pool wallet).
class PoolScratchSymbol {
  const PoolScratchSymbol({
    required this.id,
    required this.emoji,
    required this.label,
    required this.coins,
    required this.cash,
    required this.freeSpins,
  });

  final String id;
  final String emoji;

  /// Short prize label, e.g. "250 🪙".
  final String label;
  final int coins;
  final int cash;
  final int freeSpins;
}

/// The 6 scratch symbols (Kivoo's own prizes).
const List<PoolScratchSymbol> kPoolScratchSymbols = <PoolScratchSymbol>[
  PoolScratchSymbol(
    id: 'coins_100',
    emoji: '🪙',
    label: '100 🪙',
    coins: 100,
    cash: 0,
    freeSpins: 0,
  ),
  PoolScratchSymbol(
    id: 'coins_250',
    emoji: '🪙',
    label: '250 🪙',
    coins: 250,
    cash: 0,
    freeSpins: 0,
  ),
  PoolScratchSymbol(
    id: 'coins_500',
    emoji: '🎱',
    label: '500 🪙',
    coins: 500,
    cash: 0,
    freeSpins: 0,
  ),
  PoolScratchSymbol(
    id: 'cash_5',
    emoji: '💎',
    label: '5 💎',
    coins: 0,
    cash: 5,
    freeSpins: 0,
  ),
  PoolScratchSymbol(
    id: 'cash_10',
    emoji: '💎',
    label: '10 💎',
    coins: 0,
    cash: 10,
    freeSpins: 0,
  ),
  PoolScratchSymbol(
    id: 'spin_1',
    emoji: '🎡',
    label: '+1 🎡',
    coins: 0,
    cash: 0,
    freeSpins: 1,
  ),
];

PoolScratchSymbol poolScratchSymbolById(String id) =>
    kPoolScratchSymbols.firstWhere(
      (s) => s.id == id,
      orElse: () => kPoolScratchSymbols.first,
    );

/// One 12-tile card. Pure logic — unit-tested without widgets.
class PoolScratchBoard {
  const PoolScratchBoard(this.tiles);

  /// 12 symbol ids, exactly one symbol appearing 3 times, no other
  /// symbol appearing more than twice.
  final List<String> tiles;

  static const int tileCount = 12;

  /// Generates a card: a random winning symbol placed 3 times, the
  /// other 9 tiles filled so no other symbol reaches 3.
  factory PoolScratchBoard.generate({int? seed}) {
    final random = seed == null ? math.Random() : math.Random(seed);
    final symbols = List<PoolScratchSymbol>.from(kPoolScratchSymbols)
      ..shuffle(random);
    final winner = symbols.first;
    final rest = symbols.sublist(1);
    // 9 fillers, at most 2 of each of the 5 other symbols.
    final fillers = <String>[
      for (final s in rest) ...[s.id, s.id],
    ]..shuffle(random);
    final tiles = List<String>.filled(tileCount, '');
    final positions = List<int>.generate(tileCount, (i) => i)
      ..shuffle(random);
    for (var k = 0; k < 3; k++) {
      tiles[positions[k]] = winner.id;
    }
    var f = 0;
    for (var k = 3; k < tileCount; k++) {
      tiles[positions[k]] = fillers[f++];
    }
    return PoolScratchBoard(tiles);
  }

  /// The winning symbol id among the [revealed] tile indices, or null
  /// when no symbol has been revealed 3 times yet.
  String? winningSymbol(Set<int> revealed) {
    final counts = <String, int>{};
    for (final i in revealed) {
      if (i < 0 || i >= tiles.length) continue;
      counts[tiles[i]] = (counts[tiles[i]] ?? 0) + 1;
    }
    for (final entry in counts.entries) {
      if (entry.value >= 3) return entry.key;
    }
    return null;
  }

  /// How many tiles of [symbolId] are on this card (always 3 for the
  /// winner, 0–2 for the rest).
  int countOf(String symbolId) =>
      tiles.where((t) => t == symbolId).length;
}

class PoolScratchService {
  /// Plays per day (Kivoo's own limit).
  static const int playsPerDay = 3;

  static const String _dateKey = 'pool_scratch_date';
  static const String _usedKey = 'pool_scratch_used';
  static const String _boardKey = 'pool_scratch_board';
  static const String _revealedKey = 'pool_scratch_revealed';

  static Future<int> playsLeftToday() async {
    final prefs = await SharedPreferences.getInstance();
    final today = PoolStreaks.dayKeyFor(DateTime.now());
    if (prefs.getString(_dateKey) != today) return playsPerDay;
    return (playsPerDay - (prefs.getInt(_usedKey) ?? 0))
        .clamp(0, playsPerDay);
  }

  /// Today's in-progress card, if the player left one unfinished.
  static Future<PoolScratchBoard?> currentBoard() async {
    final prefs = await SharedPreferences.getInstance();
    final today = PoolStreaks.dayKeyFor(DateTime.now());
    if (prefs.getString(_dateKey) != today) return null;
    final tiles = prefs.getStringList(_boardKey);
    if (tiles == null || tiles.length != PoolScratchBoard.tileCount) {
      return null;
    }
    return PoolScratchBoard(tiles);
  }

  /// Tiles already scratched on the current card.
  static Future<Set<int>> revealedIndices() async {
    final prefs = await SharedPreferences.getInstance();
    final today = PoolStreaks.dayKeyFor(DateTime.now());
    if (prefs.getString(_dateKey) != today) return <int>{};
    return (prefs.getStringList(_revealedKey) ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>()
        .toSet();
  }

  /// Starts a new card. Consumes one daily play. Returns null when no
  /// plays are left today.
  static Future<PoolScratchBoard?> newBoard({int? seed}) async {
    final prefs = await SharedPreferences.getInstance();
    final today = PoolStreaks.dayKeyFor(DateTime.now());
    if (prefs.getString(_dateKey) != today) {
      await prefs.setString(_dateKey, today);
      await prefs.setInt(_usedKey, 0);
    }
    final used = prefs.getInt(_usedKey) ?? 0;
    if (used >= playsPerDay) return null;
    await prefs.setInt(_usedKey, used + 1);
    final board = PoolScratchBoard.generate(seed: seed);
    await prefs.setStringList(_boardKey, board.tiles);
    await prefs.setStringList(_revealedKey, const <String>[]);
    return board;
  }

  /// Marks tile [index] scratched on the current card.
  static Future<void> reveal(int index) async {
    final prefs = await SharedPreferences.getInstance();
    final revealed = await revealedIndices();
    revealed.add(index);
    await prefs.setStringList(
      _revealedKey,
      revealed.map((e) => e.toString()).toList(),
    );
  }

  /// Grants the matched symbol's prize and clears the finished card.
  /// Returns false when the symbol has no prize.
  static Future<bool> claimPrize(String symbolId) async {
    final symbol = poolScratchSymbolById(symbolId);
    if (symbol.coins <= 0 && symbol.cash <= 0 && symbol.freeSpins <= 0) {
      return false;
    }
    if (symbol.coins > 0) {
      await PoolWalletService().addCoins(symbol.coins);
    }
    if (symbol.cash > 0) {
      await PoolWalletService().addCash(symbol.cash);
    }
    if (symbol.freeSpins > 0) {
      await PoolSpinService.addBankedSpins(symbol.freeSpins);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_boardKey);
    await prefs.remove(_revealedKey);
    return true;
  }
}

/// The Scratch & Win card: 12 tiles in a 4×3 grid. Tap a tile to
/// scratch it open; match 3 of a kind and the win dialog offers
/// Collect. Shows the plays left today and starts a new card while
/// plays remain.
class PoolScratchWin extends StatefulWidget {
  const PoolScratchWin({
    super.key,
    required this.dark,
    required this.language,
    this.onChanged,
  });

  final bool dark;
  final String language;

  /// Called after a prize is collected (so the host can refresh).
  final VoidCallback? onChanged;

  @override
  State<PoolScratchWin> createState() => _PoolScratchWinState();
}

class _PoolScratchWinState extends State<PoolScratchWin> {
  PoolScratchBoard? _board;
  Set<int> _revealed = <int>{};
  int _playsLeft = PoolScratchService.playsPerDay;
  bool _winShown = false;

  String _tr(String eg, String sa, String en) =>
      widget.language == 'English'
          ? en
          : widget.language == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final board = await PoolScratchService.currentBoard();
    final revealed = await PoolScratchService.revealedIndices();
    final left = await PoolScratchService.playsLeftToday();
    if (!mounted) return;
    setState(() {
      _board = board;
      _revealed = revealed;
      _playsLeft = left;
      _winShown = false;
    });
  }

  Future<void> _newCard() async {
    SoundManager.playClick();
    final board = await PoolScratchService.newBoard();
    if (!mounted) return;
    if (board == null) {
      AppBanner.show(
        context,
        _tr(
          'خلصت محاولات النهاردة — تعال بكرة ✋',
          'انتهت محاولات اليوم — عُد غدًا ✋',
          'No scratch plays left today — come back tomorrow ✋',
        ),
        type: AppBannerType.warning,
      );
      return;
    }
    setState(() {
      _board = board;
      _revealed = <int>{};
      _winShown = false;
    });
    await _refresh();
  }

  Future<void> _scratch(int index) async {
    if (_board == null || _revealed.contains(index) || _winShown) return;
    SoundManager.playClick();
    await PoolScratchService.reveal(index);
    final revealed = Set<int>.from(_revealed)..add(index);
    if (!mounted) return;
    setState(() => _revealed = revealed);
    final winner = _board!.winningSymbol(revealed);
    if (winner != null) {
      _winShown = true;
      await _showWin(winner);
    }
  }

  Future<void> _showWin(String symbolId) async {
    final symbol = poolScratchSymbolById(symbolId);
    final dark = widget.dark;
    final ink = KivooTheme.ink(dark);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: dark ? const Color(0xFF14102A) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            _tr('كسبت! 🎉', 'فزت! 🎉', 'You won! 🎉'),
            textAlign: TextAlign.center,
            style: TextStyle(color: ink, fontWeight: FontWeight.w900),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(symbol.emoji, style: const TextStyle(fontSize: 44)),
              const SizedBox(height: 8),
              Text(
                _tr(
                  '3 زي بعض! جايزتك:',
                  '3 متطابقة! جائزتك:',
                  '3 of a kind! Your prize:',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: ink, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                symbol.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () async {
                await PoolScratchService.claimPrize(symbolId);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                await _refresh();
                widget.onChanged?.call();
              },
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.goldCoin,
                foregroundColor: const Color(0xFF201600),
              ),
              child: Text(
                _tr('استلم', 'استلم', 'Collect'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final board = _board;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _tr(
            'محاولات النهاردة: $_playsLeft / ${PoolScratchService.playsPerDay}',
            'محاولات اليوم: $_playsLeft / ${PoolScratchService.playsPerDay}',
            'Plays left today: $_playsLeft / ${PoolScratchService.playsPerDay}',
          ),
          style: TextStyle(
            color: ink,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _tr(
            'اخربش 3 زي بعض عشان تكسب 🎁',
            'اكشط 3 متطابقة لتربح 🎁',
            'Scratch 3 of a kind to win 🎁',
          ),
          style: TextStyle(color: muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (board == null)
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              onPressed: _playsLeft > 0 ? _newCard : null,
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.violet,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.grid_view_rounded),
              label: Text(
                _tr('ابدأ كارت جديد', 'ابدأ بطاقة جديدة', 'Start a new card'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: PoolScratchBoard.tileCount,
            itemBuilder: (context, index) {
              final revealed = _revealed.contains(index);
              final symbol =
                  poolScratchSymbolById(board.tiles[index]);
              final isWinTile =
                  _board!.winningSymbol(_revealed) == board.tiles[index] &&
                      revealed;
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: revealed ? null : () => _scratch(index),
                  borderRadius: BorderRadius.circular(12),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    decoration: BoxDecoration(
                      gradient: revealed
                          ? LinearGradient(
                              colors: [
                                symbol.emoji == '💎'
                                    ? const Color(0xFF38BDF8)
                                    : KivooTheme.goldCoin,
                                KivooTheme.violet,
                              ],
                            )
                          : const LinearGradient(
                              colors: [
                                Color(0xFFC0C0C8),
                                Color(0xFF8E8E9A),
                              ],
                            ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isWinTile
                            ? KivooTheme.goldCoin
                            : Colors.white.withValues(alpha: 0.2),
                        width: isWinTile ? 2.5 : 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: revealed
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                symbol.emoji,
                                style: const TextStyle(fontSize: 22),
                              ),
                              Text(
                                symbol.label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          )
                        : const Text(
                            '?',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        if (board != null && _playsLeft > 0) ...[
          const SizedBox(height: 12),
          TextButton(
            onPressed: _newCard,
            child: Text(
              _tr('كارت جديد', 'بطاقة جديدة', 'New card'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ],
    );
  }
}
