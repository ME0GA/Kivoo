import 'package:flutter/material.dart';
import '../config/app_theme.dart';
import '../pool/pool_local_game_screen.dart';
import '../pool/pool_match.dart';
import '../pool/pool_wallet.dart';
import 'tournament_engine.dart';

class TournamentScreen extends StatefulWidget {
  const TournamentScreen({
    super.key,
    required this.userName,
    required this.isDarkMode,
    required this.isArabic,
  });

  final String userName;
  final bool isDarkMode;
  final bool isArabic;

  @override
  State<TournamentScreen> createState() => _TournamentScreenState();
}

class _TournamentScreenState extends State<TournamentScreen> {
  TournamentGame _selectedGame = TournamentGame.pool;
  late KnockoutTournament _tournament;
  bool _rewardClaimed = false;

  @override
  void initState() {
    super.initState();
    _startNewTournament(_selectedGame);
  }

  void _startNewTournament(TournamentGame game) {
    _selectedGame = game;
    _rewardClaimed = false;
    final title = switch (game) {
      TournamentGame.pool => widget.isArabic ? 'كأس كيفو للبلياردو' : 'Kivoo Pool Cup',
      TournamentGame.uno => widget.isArabic ? 'بطولة الأونو السريعة' : 'UNO Blitz Cup',
      TournamentGame.quiz => widget.isArabic ? 'تحدي الذكاء الأسبوعي' : 'Quiz Masters Cup',
    };
    _tournament = KnockoutTournament.create(
      title: title,
      game: game,
      userName: widget.userName,
      rewardCoins: game == TournamentGame.pool ? 3000 : 2000,
    );
    _tournament.simulateBotMatches();
  }

  Future<void> _playNextMatch(TournamentMatch match) async {
    final opponent = match.opponentOfUser();
    if (opponent == null) return;

    bool userWon = false;
    if (_tournament.game == TournamentGame.pool) {
      final result = await Navigator.of(context).push<Object?>(
        MaterialPageRoute<Object?>(
          builder: (_) => PoolLocalGameScreen(
            myUid: 'tournament',
            myName: widget.userName,
            currentLanguage: widget.isArabic ? 'العربية (مصر)' : 'English',
            isDarkMode: widget.isDarkMode,
            config: PoolMatchConfig(
              mode: PoolMatchMode.vsAi,
              difficulty: match.roundIndex >= 1
                  ? PoolDifficulty.normal
                  : PoolDifficulty.easy,
              player1Name: widget.userName,
              player2Name: opponent.name,
            ),
          ),
        ),
      );
      if (result is PoolMatchResult) {
        userWon = result.youWon;
      } else if (result is bool) {
        userWon = result;
      } else {
        if (!mounted) return;
        final confirmWin =
            await _showQuickMatchSheet(opponent.name, match.roundIndex);
        if (confirmWin == null) return;
        userWon = confirmWin;
      }
    } else {
      final res = await _showQuickMatchSheet(opponent.name, match.roundIndex);
      if (res == null) return;
      userWon = res;
    }

    if (!mounted) return;
    final userP =
        match.playerA!.isUser ? match.playerA! : match.playerB!;
    setState(() {
      _tournament.recordWinner(match.id, userWon ? userP : opponent);
      _tournament.simulateBotMatches();
    });

    if (_tournament.champion?.isUser == true && !_rewardClaimed) {
      _rewardClaimed = true;
      await PoolWalletService().addCoins(_tournament.rewardCoins);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: KivooTheme.successDeep,
          content: Text(
            widget.isArabic
                ? '🏆 مبروك! كسبت البطولة وحصلت على ${_tournament.rewardCoins} عملة!'
                : '🏆 Champion! You won ${_tournament.rewardCoins} coins!',
          ),
        ),
      );
    }
  }

  Future<bool?> _showQuickMatchSheet(String opponentName, int roundIndex) {
    final roundName = roundIndex == 0
        ? (widget.isArabic ? 'ربع النهائي' : 'Quarter-final')
        : roundIndex == 1
            ? (widget.isArabic ? 'نصف النهائي' : 'Semi-final')
            : (widget.isArabic ? 'النهائي الكبير' : 'Grand Final');
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.isDarkMode ? KivooTheme.neonSurface : Colors.white,
        title: Text(
          '$roundName • ${widget.isArabic ? "ضد" : "vs"} $opponentName',
          style: TextStyle(
            color: widget.isDarkMode ? Colors.white : KivooTheme.inkLight,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          widget.isArabic
              ? 'خُض المواجهة السريعة دلوقتي للتأهل للدور اللي بعده!'
              : 'Play this knockout match now to advance to the next round!',
          style: TextStyle(
            color: widget.isDarkMode ? Colors.white70 : KivooTheme.muted,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: Text(widget.isArabic ? 'إلغاء' : 'Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: KivooTheme.violet,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(widget.isArabic ? 'العب وتأهل ⚡' : 'Play Match ⚡'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final nextMatch = _tournament.nextUserMatch;
    final champion = _tournament.champion;

    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: KivooTheme.background(dark),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              widget.isArabic ? 'البطولات والمسابقات' : 'Tournaments',
              style: TextStyle(
                color: dark ? Colors.white : KivooTheme.inkLight,
                fontWeight: FontWeight.w900,
              ),
            ),
            actions: [
              IconButton(
                tooltip: widget.isArabic ? 'بطولة جديدة' : 'New Bracket',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => setState(() => _startNewTournament(_selectedGame)),
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _gameChip(
                          TournamentGame.pool,
                          widget.isArabic ? '🎱 كأس البلياردو' : '🎱 Pool Cup',
                          dark,
                        ),
                        const SizedBox(width: 8),
                        _gameChip(
                          TournamentGame.uno,
                          widget.isArabic ? '🃏 بطولة الأونو' : '🃏 UNO Cup',
                          dark,
                        ),
                        const SizedBox(width: 8),
                        _gameChip(
                          TournamentGame.quiz,
                          widget.isArabic ? '🧠 تحدي الذكاء' : '🧠 Quiz Cup',
                          dark,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: dark
                            ? const [Color(0xFF1E143D), Color(0xFF0E1B33)]
                            : const [Color(0xFFF3EEFF), Color(0xFFEAF7FF)],
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: KivooTheme.gold.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _tournament.title,
                                style: TextStyle(
                                  color: dark ? Colors.white : KivooTheme.inkLight,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                champion != null
                                    ? (widget.isArabic
                                        ? '🏆 البطل: ${champion.name}'
                                        : '🏆 Champion: ${champion.name}')
                                    : _tournament.isUserEliminated
                                        ? (widget.isArabic
                                            ? 'خرجت من البطولة — ابدأ بطولة جديدة!'
                                            : 'Eliminated — start a new bracket!')
                                        : (widget.isArabic
                                            ? '8 لاعبين • تصفيات خروج المغلوب • الجائزة ${_tournament.rewardCoins} عملة'
                                            : '8 Players • Knockout • Prize: ${_tournament.rewardCoins} coins'),
                                style: TextStyle(
                                  color: dark ? Colors.white70 : KivooTheme.muted,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.emoji_events_rounded,
                          color: KivooTheme.goldBright,
                          size: 42,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (nextMatch != null)
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: KivooTheme.violet,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(
                          widget.isArabic
                              ? 'العب ماتشك الجاي ضد ${nextMatch.opponentOfUser()?.name ?? ''}'
                              : 'Play Next Match vs ${nextMatch.opponentOfUser()?.name ?? ''}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        onPressed: () => _playNextMatch(nextMatch),
                      ),
                    )
                  else
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.replay_rounded),
                        label: Text(
                          widget.isArabic ? 'ابدأ بطولة جديدة' : 'Start New Tournament',
                        ),
                        onPressed: () =>
                            setState(() => _startNewTournament(_selectedGame)),
                      ),
                    ),
                  const SizedBox(height: 20),
                  _buildRoundSection(
                    widget.isArabic ? 'ربع النهائي (8 لاعبين)' : 'Quarter-Finals',
                    _tournament.rounds[0],
                    dark,
                  ),
                  const SizedBox(height: 16),
                  _buildRoundSection(
                    widget.isArabic ? 'نصف النهائي (4 لاعبين)' : 'Semi-Finals',
                    _tournament.rounds[1],
                    dark,
                  ),
                  const SizedBox(height: 16),
                  _buildRoundSection(
                    widget.isArabic ? 'النهائي الكبير 🏆' : 'Grand Final 🏆',
                    _tournament.rounds[2],
                    dark,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gameChip(TournamentGame game, String label, bool dark) {
    final selected = _selectedGame == game;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: selected
              ? Colors.white
              : (dark ? Colors.white70 : KivooTheme.inkLight),
        ),
      ),
      selected: selected,
      selectedColor: KivooTheme.violet,
      backgroundColor: dark ? KivooTheme.neonSurface : Colors.white,
      onSelected: (_) => setState(() => _startNewTournament(game)),
    );
  }

  Widget _buildRoundSection(
    String title,
    List<TournamentMatch> matches,
    bool dark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: dark ? KivooTheme.cyanPale : KivooTheme.violetDark,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        for (final m in matches)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: dark ? KivooTheme.neonSurface : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: m.involvesUser
                    ? KivooTheme.gold.withValues(alpha: 0.7)
                    : Colors.white.withValues(alpha: dark ? 0.12 : 0.08),
                width: m.involvesUser ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Expanded(child: _slotLabel(m.playerA, m.winner, dark)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'VS',
                    style: TextStyle(
                      color: KivooTheme.gold,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ),
                Expanded(child: _slotLabel(m.playerB, m.winner, dark)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _slotLabel(
    TournamentParticipant? p,
    TournamentParticipant? winner,
    bool dark,
  ) {
    if (p == null) {
      return Text(
        widget.isArabic ? 'في انتظار المتأهل…' : 'TBD',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: dark ? Colors.white38 : Colors.black38,
          fontSize: 12,
        ),
      );
    }
    final isWin = winner?.id == p.id;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isWin
            ? KivooTheme.success.withValues(alpha: 0.18)
            : p.isUser
                ? KivooTheme.violet.withValues(alpha: 0.18)
                : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '${isWin ? '🏆 ' : ''}${p.name}',
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: dark ? Colors.white : KivooTheme.inkLight,
          fontWeight: p.isUser || isWin ? FontWeight.w900 : FontWeight.w600,
          fontSize: 12.5,
        ),
      ),
    );
  }
}
