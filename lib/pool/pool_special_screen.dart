import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_local_game_screen.dart';
import 'pool_match.dart';
import 'pool_online_ui.dart';
import 'pool_special_modes.dart';
import 'pool_wallet.dart';

/// Special submenu (audit item 4): Creator Mode, Pass n' Play, Quick
/// Fire — each with its entry fee.
///
/// These three modes are LOCAL modes (no server needed): Creator Mode
/// builds a custom challenge, Pass n' Play shares one phone between two
/// players, Quick Fire is a timed solo shootout. Entry fees are paid
/// from the local pool wallet before the match starts; the server is
/// not involved, so no server-side economy note applies here beyond
/// the usual one.
class PoolSpecialScreen extends StatefulWidget {
  const PoolSpecialScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  @override
  State<PoolSpecialScreen> createState() => _PoolSpecialScreenState();
}

class _PoolSpecialScreenState extends State<PoolSpecialScreen> {
  int _quickFireSeconds = 60;
  int _quickFireFee = 500;
  int _balance = 0;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    _loadBalance();
  }

  Future<void> _loadBalance() async {
    final balance = await PoolWalletService().coins();
    if (mounted) setState(() => _balance = balance);
  }

  /// Push the local game screen for a special mode, then refresh the
  /// wallet balance (fees / winnings moved while playing).
  Future<void> _openMatch(PoolMatchConfig config) async {
    SoundManager.playClick();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PoolLocalGameScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          config: config,
        ),
      ),
    );
    if (mounted) _loadBalance();
  }

  Future<void> _openCreator() async {
    final config = await showPoolCreatorSetupSheet(
      context: context,
      language: widget.currentLanguage,
    );
    if (config == null || !mounted) return;
    await _openMatch(config);
  }

  Future<void> _openPassNPlay() async {
    final config = await showPoolPassNPlaySetupSheet(
      context: context,
      myName: widget.myName,
      language: widget.currentLanguage,
    );
    if (config == null || !mounted) return;
    await _openMatch(config);
  }

  /// Quick Fire: the entry fee leaves the wallet BEFORE the run
  /// starts. A short balance refuses to start with an honest banner.
  Future<void> _startQuickFire() async {
    final ok = await PoolWalletService().spendCoins(_quickFireFee);
    if (!mounted) return;
    if (!ok) {
      AppBanner.show(
        context,
        _tr(
          'رصيدك مش كافي — محتاج $_quickFireFee عملة للجولة دي (معاك $_balance).',
          'رصيدك غير كافٍ — تحتاج $_quickFireFee عملة لهذه الجولة (معك $_balance).',
          'Not enough coins — this run costs $_quickFireFee coins (you have $_balance).',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    await _openMatch(
      PoolMatchConfig(
        mode: PoolMatchMode.quickFire,
        quickFireSeconds: _quickFireSeconds,
        entryFee: _quickFireFee,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _tr('مميز', 'مميز', 'Special'),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(
              children: [
                PoolCoinsPill(amount: _balance),
                const SizedBox(width: 8),
                Text(
                  _tr('محفظتك', 'محفظتك', 'Your wallet'),
                  style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const PoolSectionTitle('🎮 Special modes'),
          // Creator Mode.
          PoolGlassCard(
            onTap: _openCreator,
            child: _modeRow(
              emoji: '🛠️',
              title: _tr('وضع الإبداع', 'وضع الإبداع', 'Creator Mode'),
              body: _tr(
                'رتّب الكور على الطاولة زي ما تحب واعمل تحدي لصحابك — اللي يخلّص الترتيبة يكسب الجايزة.',
                'رتّب الكرات على الطاولة كما تريد وأنشئ تحديًا لأصدقائك — من ينهي الترتيب يفوز بالجائزة.',
                'Arrange the balls however you like and set a challenge for your friends — clear the layout to win the pot.',
              ),
              fee: 0,
            ),
          ),
          // Pass n' Play.
          PoolGlassCard(
            onTap: _openPassNPlay,
            child: _modeRow(
              emoji: '📱',
              title: _tr("العب وعدّي", "العب ومرّر", "Pass n' Play"),
              body: _tr(
                'لاعبين على نفس الموبايل — عدّي الموبايل لصاحبك لما ييجي دوره.',
                'لاعبان على نفس الهاتف — مرّر الهاتف لصديقك عندما يحين دوره.',
                'Two players, one phone — pass the phone to your friend when it is their turn.',
              ),
              fee: 0,
            ),
          ),
          // Quick Fire.
          PoolGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _modeRow(
                  emoji: '⚡',
                  title: _tr('الضربة السريعة', 'الضربة السريعة', 'Quick Fire'),
                  body: _tr(
                    'دخّل أكبر عدد كور في الوقت المحدد — كل كورة = 100 عملة.',
                    'أدخل أكبر عدد من الكرات في الوقت المحدد — كل كرة = 100 عملة.',
                    'Pot as many balls as you can before time runs out — every ball = 100 coins.',
                  ),
                  fee: _quickFireFee,
                ),
                const SizedBox(height: 12),
                Text(
                  _tr('الوقت', 'الوقت', 'Time'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
                Row(
                  children: [
                    for (final seconds in [30, 60, 90])
                      Padding(
                        padding: const EdgeInsets.only(right: 8, top: 6),
                        child: ChoiceChip(
                          label: Text('$seconds s'),
                          selected: _quickFireSeconds == seconds,
                          selectedColor: KivooTheme.violet,
                          backgroundColor: Colors.white.withValues(alpha: 0.08),
                          labelStyle: const TextStyle(color: Colors.white),
                          onSelected: (_) => setState(() {
                            _quickFireSeconds = seconds;
                            _quickFireFee = seconds == 30
                                ? 250
                                : seconds == 60
                                    ? 500
                                    : 1000;
                          }),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: _startQuickFire,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF22C55E),
                      foregroundColor: Colors.white,
                    ),
                    child: Text(
                      _tr('ابدأ — $_quickFireFee عملة', 'ابدأ — $_quickFireFee عملة', 'Start — $_quickFireFee coins'),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _tr(
                    'رسوم الدخول بتتدفع قبل الجولة — الخروج بدري بيضيّعها.',
                    'تُدفع رسوم الدخول قبل الجولة — الخروج المبكر يضيعها.',
                    'The entry fee is paid up front — quitting early forfeits it.',
                  ),
                  style: const TextStyle(color: Colors.white38, fontSize: 11.5),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Text(
              _tr(
                'أوضاع مميزة بتتلعب على الموبايل ده بس — من غير سيرفر. تحديات الإبداع محلية: شارك الكود مع صحابك.',
                'أوضاع مميزة تُلعب على هذا الهاتف فقط — بدون سيرفر. تحديات الإبداع محلية: شارك الكود مع أصدقائك.',
                'Special modes run locally on this phone — no server. Creator challenges are local: share the code with your friends.',
              ),
              style: const TextStyle(color: Colors.white38, fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeRow({
    required String emoji,
    required String title,
    required String body,
    required int fee,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(emoji, style: const TextStyle(fontSize: 30)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (fee > 0) PoolCoinsPill(amount: fee),
                  if (fee == 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF22C55E).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _tr('مجاني', 'مجاني', 'Free'),
                        style: const TextStyle(
                          color: Color(0xFF4ADE80),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
