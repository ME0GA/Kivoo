import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';

/// Pre-match VS screen (audit item 1): the opponent reveal card the
/// videos show before a 1v1 starts — named table, entry-fee betting,
/// pot display, and the two players facing off.
///
/// HONEST AI LABEL: when [opponent].isAi is true the card says plainly
/// "AI Opponent" with a robot badge. The server NEVER sends an AI
/// opponent as a human — an AI opponent only appears here after the
/// player explicitly chose "Play vs AI instead" on the queue-timeout
/// offer. If the label is wrong, the match must not start.
///
/// The pot is the two entry fees combined. Coins are NOT moved by the
/// server yet (see [PoolOnlineService] trust model): [onStart] hands
/// the match to the coordinator, which applies the local wallet grant
/// on the result. Until Blaze, the server is the record of the match,
/// the client is the granter.
class PoolVsIntroScreen extends StatefulWidget {
  const PoolVsIntroScreen({
    super.key,
    required this.opponent,
    required this.myName,
    required this.myUid,
    required this.currentLanguage,
    required this.isDarkMode,
    this.matchId = '',
    this.entryFee = 0,
    this.venueId = 'alexandria',
    this.venueName = 'London',
    this.myTrophies = 0,
    this.mySeat = 0,
    this.onStart,
    this.onCancel,
  });

  final PoolOnlinePlayer opponent;
  final String myName;
  final String myUid;
  final String currentLanguage;
  final bool isDarkMode;

  /// Empty when the opponent is AI (no server match yet).
  final String matchId;
  final int entryFee;
  final String venueId;
  final String venueName;
  final int myTrophies;

  /// My seat in the match (from the `pool:matched` payload's
  /// `yourSeat`). Seat 0 breaks. The caller passes it through to the
  /// queue match screen in [onStart].
  final int mySeat;
  final VoidCallback? onStart;
  final VoidCallback? onCancel;

  @override
  State<PoolVsIntroScreen> createState() => _PoolVsIntroScreenState();
}

class _PoolVsIntroScreenState extends State<PoolVsIntroScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  Widget build(BuildContext context) {
    final opponent = widget.opponent;
    final pot = widget.entryFee * 2;
    final isAi = opponent.isAi;
    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _tr('مواجهة 1 ضد 1', 'مواجهة 1 ضد 1', '1 on 1 Match'),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () {
            widget.onCancel?.call();
            Navigator.of(context).pop();
          },
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 8),
            // Venue / table name.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: KivooTheme.violet.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: KivooTheme.violet.withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                '🎱 ${widget.venueName} • ${_tr('طاولة', 'طاولة', 'Table')} '
                '${widget.venueId}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 22),
            // The two players facing off.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _playerCard(
                  name: widget.myName.isEmpty ? 'You' : widget.myName,
                  trophies: widget.myTrophies,
                  isYou: true,
                ),
                ScaleTransition(
                  scale: Tween<double>(
                    begin: 1,
                    end: 1.12,
                  ).animate(_pulse),
                  child: Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [KivooTheme.violet, KivooTheme.cyan],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: KivooTheme.violet.withValues(alpha: 0.5),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                    child: const Text(
                      'VS',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                _playerCard(
                  name: opponent.name,
                  trophies: opponent.trophies,
                  isYou: false,
                  isAi: isAi,
                  clubName: opponent.clubName,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (isAi)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 32),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: KivooTheme.cyan.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: KivooTheme.cyan.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.smart_toy_rounded,
                      color: KivooTheme.cyan,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _tr(
                          'خصم ذكاء اصطناعي — مفيش لاعب بشري متاح دلوقتي',
                          'خصم ذكاء اصطناعي — لا يوجد لاعب بشري متاح الآن',
                          'AI Opponent — no human player was available',
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 22),
            // Pot display.
            PoolGlassCard(
              child: Column(
                children: [
                  Text(
                    _tr('الجايزة', 'الجايزة', 'Pot'),
                    style: const TextStyle(color: Colors.white60, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('🪙', style: TextStyle(fontSize: 26)),
                      const SizedBox(width: 8),
                      Text(
                        '$pot',
                        style: const TextStyle(
                          color: KivooTheme.goldCoin,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _tr(
                      'رسوم الدخول: ${widget.entryFee} عملة لكل لاعب — الفايز ياخد الجايزة كلها',
                      'رسوم الدخول: ${widget.entryFee} عملة لكل لاعب — الفائز يأخذ الجائزة كلها',
                      'Entry fee: ${widget.entryFee} coins each — winner takes the pot',
                    ),
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _tr(
                'العملات بتتضاف محليًا لحد ما الاقتصاد يبقى على السيرفر (Blaze).',
                'العملات تُضاف محليًا حتى يصبح الاقتصاد على الخادم (Blaze).',
                'Coins are granted locally until the economy moves server-side (Blaze).',
              ),
              style: const TextStyle(color: Colors.white38, fontSize: 11),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: () {
                    // Pop FIRST, then run onStart: onStart opens the
                    // match screen, and popping after it would close
                    // the screen it just pushed.
                    Navigator.of(context).pop(true);
                    final onStart = widget.onStart;
                    if (onStart != null) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => onStart(),
                      );
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF22C55E),
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    _tr('ابدأ الماتش', 'ابدأ المباراة', 'Start Match'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _playerCard({
    required String name,
    required int trophies,
    required bool isYou,
    bool isAi = false,
    String clubName = '',
  }) {
    return SizedBox(
      width: 130,
      child: Column(
        children: [
          CircleAvatar(
            radius: 38,
            backgroundColor: isYou
                ? KivooTheme.violet.withValues(alpha: 0.3)
                : KivooTheme.cyan.withValues(alpha: 0.25),
            child: Text(
              isAi ? '🤖' : (name.isEmpty ? '?' : name[0].toUpperCase()),
              style: const TextStyle(fontSize: 30),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isYou ? _tr('أنت', 'أنت', 'You') : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          Text(
            '🏆 $trophies',
            style: const TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          if (clubName.isNotEmpty)
            Text(
              clubName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: KivooTheme.cyan, fontSize: 12),
            ),
          if (isAi)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'AI',
                style: TextStyle(
                  color: KivooTheme.cyan,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
