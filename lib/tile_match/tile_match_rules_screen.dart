import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// "طريقة اللعب" for Tile Match: the rules told as pictures, one card per step.
/// The drawings are built from the same shapes the game uses (tiles, the
/// wooden tray, the order card) so they read like the board itself.
class TileMatchRulesScreen extends StatelessWidget {
  final String currentLanguage;
  final bool isDarkMode;

  const TileMatchRulesScreen({
    super.key,
    this.currentLanguage = 'العربية',
    this.isDarkMode = true,
  });

  bool get _isArabic => currentLanguage == 'العربية';

  static const Color _sand = Color(0xFFF6E3B4);
  static const Color _sandDeep = Color(0xFFEBD098);
  static const Color _wood = TileMatchPalette.bronzeTileEnd;
  static const Color _woodLight = TileMatchPalette.bronzeTileStart;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _sand,
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  children: [
                    Text(
                      _isArabic
                          ? 'اللعبة بسيطة: نزّل البلاطات في الشريط، وكل ٣ بلاطات زي بعض بتختفي.'
                          : 'Simple: drop tiles into the tray and every 3 alike tiles clear.',
                      style: const TextStyle(
                        color: TileMatchPalette.woodText,
                        fontSize: 13,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _step(
                      index: 1,
                      title: _isArabic ? 'دوس على أي بلاطة' : 'Tap any tile',
                      body: _isArabic
                          ? 'البلاطة اللي لونها فاتح هي المتاحة. البلاطة الغامقة اللي تحتها لسه مقفولة، بتنزل لما اللي فوقها يمشي.'
                          : 'The bright tiles are free. A dark tile under another one opens when the tile on top moves.',
                      picture: const _TapPicture(),
                    ),
                    _step(
                      index: 2,
                      title: _isArabic
                          ? 'البلاطة بتنزل في الشريط تحت'
                          : 'The tile drops into the tray',
                      body: _isArabic
                          ? 'الشريط تحت البورد فيه ٧ خانات. كل بلاطة بتدخل أول خانة فاضية.'
                          : 'The tray under the board has 7 slots. Each tile takes the next free slot.',
                      picture: const _TrayPicture(),
                    ),
                    _step(
                      index: 3,
                      title: _isArabic
                          ? '٣ بلاطات زي بعض = بتختفي'
                          : '3 alike tiles clear',
                      body: _isArabic
                          ? 'لما يبقى عندك ٣ بلاطات بنفس الرمز في الشريط، بيختفوا كلهم وتاخد مكافأة الطلب.'
                          : 'When the tray holds 3 tiles with the same symbol they vanish together and pay the order.',
                      picture: const _MatchPicture(),
                    ),
                    _step(
                      index: 4,
                      title: _isArabic ? 'خد بالك: الشريط يمتلي' : 'Careful: a full tray',
                      body: _isArabic
                          ? 'لو الشريط اتملى ٧ بلاطات من غير ولا تطابق، الجولة تخلص. استخدم المساعدات أو اطلب من صاحبك.'
                          : 'If all 7 slots fill with no match the round ends. Use a power-up or ask a teammate.',
                      picture: const _FullTrayPicture(),
                    ),
                    _step(
                      index: 5,
                      title: _isArabic ? 'الطلبات والمساعدات' : 'Orders and power-ups',
                      body: _isArabic
                          ? 'قائمة الطلبات فوق بتقولك عايزين كام من كل رمز. وتحت البورد ٣ مساعدات: إرسال بلاطة للتخزين، إلغاء آخر حركة، وتثبيت بلاطة.'
                          : 'The order card up top shows what the team needs. Under the board: send a tile to storage, undo, and pin a tile.',
                      picture: const _OrderPicture(),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _wood.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: _wood.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.groups_rounded,
                              color: _wood, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _isArabic
                                  ? 'اللعب مع فريق: اللي يخلص الطلبات الأول هو اللي يكسب، وأي حد يقدر يساعد صاحبه.'
                                  : 'Team play: whoever clears the orders first wins, and anyone can help a teammate.',
                              style: const TextStyle(
                                color: TileMatchPalette.woodText,
                                fontSize: 12,
                                height: 1.45,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 14, 2),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded, color: TileMatchPalette.woodText),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              _isArabic ? 'طريقة اللعب' : 'How to play',
              style: const TextStyle(
                color: TileMatchPalette.woodText,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const Icon(Icons.menu_book_rounded, color: TileMatchPalette.bronzeTileEnd),
        ],
      ),
    );
  }

  Widget _step({
    required int index,
    required String title,
    required String body,
    required Widget picture,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _wood.withValues(alpha: 0.22)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: _sandDeep.withValues(alpha: 0.5),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 104, height: 84, child: picture),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: _woodLight,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$index',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: TileMatchPalette.woodText,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  body,
                  style: const TextStyle(
                    color: Color(0xFF7A5730),
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- pictures

/// A small board with free tiles and one locked tile, plus a tap ring.
class _TapPicture extends StatelessWidget {
  const _TapPicture();

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          left: 6,
          top: 4,
          child: _tile('🥕', dim: true),
        ),
        Positioned(
          left: 44,
          top: 4,
          child: _tile('🍰', dim: true),
        ),
        Positioned(
          left: 24,
          top: 38,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              _tile('🥕'),
              Positioned(
                right: -8,
                bottom: -8,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.85),
                    border: Border.all(
                      color: TileMatchPalette.rulesGold,
                      width: 2,
                    ),
                  ),
                  child: const Icon(
                    Icons.touch_app_rounded,
                    size: 14,
                    color: TileMatchPalette.rulesGold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A tile dropping into the wooden tray.
class _TrayPicture extends StatelessWidget {
  const _TrayPicture();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _tile('☁️'),
        const Icon(Icons.arrow_downward_rounded,
            size: 16, color: TileMatchPalette.bronzeTileEnd),
        const SizedBox(height: 2),
        _trayStrip(<String>['', '☁️', '']),
      ],
    );
  }
}

/// Three alike tiles clearing with a tick.
class _MatchPicture extends StatelessWidget {
  const _MatchPicture();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[_tile('🥕'), _tile('🥕'), _tile('🥕')],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const <Widget>[
            Icon(Icons.auto_awesome_rounded,
                size: 14, color: TileMatchPalette.rulesGold),
            SizedBox(width: 4),
            Icon(Icons.check_circle_rounded,
                size: 20, color: KivooTheme.successMaterial),
          ],
        ),
      ],
    );
  }
}

/// A tray with every slot taken and a red cross.
class _FullTrayPicture extends StatelessWidget {
  const _FullTrayPicture();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _trayStrip(<String>['🥕', '🍰', '☁️', '🥕']),
        const SizedBox(height: 6),
        const Icon(Icons.cancel_rounded, size: 22, color: KivooTheme.error),
      ],
    );
  }
}

/// The order card with the progress bar.
class _OrderPicture extends StatelessWidget {
  const _OrderPicture();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 84,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[TileMatchPalette.bronzeTileStart, TileMatchPalette.bronzeTileEnd],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: TileMatchPalette.woodBorder, width: 2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '6× 🥕',
              style: TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: 0.45,
                minHeight: 6,
                backgroundColor: TileMatchPalette.woodBorder,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  KivooTheme.successBright,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _tile(String symbol, {bool dim = false}) {
  return Container(
    width: 28,
    height: 28,
    margin: const EdgeInsets.symmetric(horizontal: 1.5),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: dim ? const Color(0xFF8E8E7A) : const Color(0xFFFFF7E2),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(
        color: dim ? const Color(0xFF6E6E5C) : const Color(0xFF8BBF4A),
        width: 1.6,
      ),
    ),
    child: Text(
      symbol,
      style: TextStyle(fontSize: 14, color: dim ? Colors.black38 : null),
    ),
  );
}

Widget _trayStrip(List<String> slots) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    decoration: BoxDecoration(
      color: TileMatchPalette.bronzeTileEnd,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: TileMatchPalette.woodBorder, width: 1.6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final slot in slots)
          Container(
            width: 17,
            height: 17,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: slot.isEmpty
                  ? TileMatchPalette.woodBorder
                  : const Color(0xFFFFF7E2),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(slot, style: const TextStyle(fontSize: 10)),
          ),
      ],
    ),
  );
}
