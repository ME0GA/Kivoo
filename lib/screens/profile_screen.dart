import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:circle_flags/circle_flags.dart';

import '../../config/app_links.dart';
import '../../config/app_theme.dart';
import '../../widgets/avatar_frames.dart';
import '../../utils/kivoo_responsive.dart';
import 'coin_shop_screen.dart';
import '../../services/firebase_database_service.dart';
import '../../services/player_actions.dart';
import '../../services/player_stats.dart';
import '../../widgets/app_banner.dart';
import '../../models/country_data.dart';
import '../../widgets/profile_photo.dart';
import '../../services/username_change.dart';
import '../../config/localization.dart';

/// A player profile. Shown for yourself (with the QR code a friend can scan to
/// open it, plus the coins and level you earned) and for another player (with
/// add friend, message and report/block instead of the QR).
class ProfileScreen extends StatefulWidget {
  final String uid;
  final bool isMe;
  final String myUid;
  final String myName;
  final String myPlayerId;
  final bool isArabic;
  final bool isDarkMode;

  const ProfileScreen({
    super.key,
    required this.uid,
    this.isMe = true,
    this.myUid = '',
    this.myName = '',
    this.myPlayerId = '',
    this.isArabic = true,
    this.isDarkMode = true,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String _busy = '';

  Color get _textColor =>
      widget.isDarkMode ? Colors.white : KivooTheme.inkLight;
  Color get _mutedColor => widget.isDarkMode ? Colors.white60 : Colors.black54;

  String get _resolvedUid {
    if (widget.uid.isNotEmpty) return widget.uid;
    return FirebaseAuth.instance.currentUser?.uid ?? '';
  }

  Color _frameColor(Map<String, dynamic> data) {
    final shop = data['shop'];
    if (shop is! Map) return KivooTheme.cyan;
    final frame = (shop['frame'] ?? '').toString();
    for (final item in kShopItems) {
      if (item.id == frame) return item.color;
    }
    return KivooTheme.cyan;
  }

  String _equippedFrameId(Map<String, dynamic> data) {
    final shop = data['shop'];
    if (shop is! Map) return '';
    final frame = (shop['frame'] ?? '').toString();
    return AvatarFrames.isKnown(frame) ? frame : '';
  }

  void _toast(String message) {
    if (!mounted) return;
    AppBanner.auto(context, message);
  }

  Future<void> _changeProfilePhoto() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(
                AppLocalizations.tr3('المعرض', 'المعرض', 'Gallery'),
              ),
              onTap: () => Navigator.pop(sheetContext, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_rounded),
              title: Text(AppLocalizations.tr3('ملفات', 'ملفات', 'Files')),
              onTap: () => Navigator.pop(sheetContext, 'files'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: Text(
                AppLocalizations.tr3('خد صورة', 'خذ صورة', 'Take a photo'),
              ),
              onTap: () => Navigator.pop(sheetContext, 'camera'),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final picked = await ProfilePhoto.pickCompressed(
        camera: source == 'camera',
        files: source == 'files',
      );
      if (picked == null) return;
      await FirebaseDatabaseService.savePhoto(uid, picked);
      ProfilePhoto.setCached(uid, picked);
      if (!mounted) return;
      setState(() {});
      AppBanner.show(
        context,
        AppLocalizations.tr3(
          'تم تحديث صورة الحساب',
          'تم تحديث صورة الحساب',
          'Profile picture updated',
        ),
        type: AppBannerType.success,
      );
    } catch (_) {
      if (!mounted) return;
      AppBanner.show(
        context,
        AppLocalizations.tr3(
          'تعذر تحديث الصورة',
          'ما تم تحديث الصورة',
          'Could not update the picture',
        ),
        type: AppBannerType.error,
      );
    }
  }

  Future<void> _addFriend(Map<String, dynamic> data) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? widget.myUid;
    if (myUid.isEmpty || _busy.isNotEmpty) return;
    setState(() => _busy = 'friend');
    try {
      final myPlayerId = widget.myPlayerId.isNotEmpty
          ? widget.myPlayerId
          : await FirebaseDatabaseService.getPlayerIdForUid(myUid);
      await FirebaseDatabaseService.sendFriendRequest(
        myUid,
        friendUid: _resolvedUid,
        senderPlayerId: myPlayerId,
        senderName: widget.myName,
      );
      _toast(
        AppLocalizations.tr3(
          'اتبعت طلب الصداقة',
          'انرسل طلب الصداقة',
          'Friend request sent',
        ),
      );
    } catch (error) {
      _toast('$error');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override

  Widget build(BuildContext context) {
    final uid = _resolvedUid;
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: KivooTheme.background(widget.isDarkMode),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              AppLocalizations.tr3('الملف الشخصي', 'الملف الشخصي', 'Profile'),
              style: TextStyle(color: _textColor, fontWeight: FontWeight.bold),
            ),
          ),
          body: uid.isEmpty
              ? Center(
                  child: Text(
                    AppLocalizations.tr3(
                      'مش مسجل دخول',
                      'مو مسجل دخول',
                      'Not signed in',
                    ),
                    style: TextStyle(color: _mutedColor),
                  ),
                )
              : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            AppLocalizations.tr3(
                              'مش قادرين نجيب بيانات اللاعب',
                              'ما قدرنا نجيب بيانات اللاعب',
                              'Could not load this profile',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _mutedColor),
                          ),
                        ),
                      );
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final data = snapshot.data?.data() ?? <String, dynamic>{};
                    final name =
                        (data['username'] ??
                                (widget.isMe ? widget.myName : 'Player'))
                            .toString();
                    final playerId = (data['player_id'] ?? '').toString();
                    final coins = data['coins'] is num
                        ? (data['coins'] as num).toInt()
                        : 0;
                    final gems = data['gems'] is num
                        ? (data['gems'] as num).toInt()
                        : 0;
                    final season = data['season'];
                    final xp = season is Map && season['xp'] is num
                        ? (season['xp'] as num).toInt()
                        : 0;
                    final stats = data['stats'];
                    final statMap = stats is Map
                        ? stats
                        : const <String, dynamic>{};
                    int statInt(String key) =>
                        statMap[key] is num ? (statMap[key] as num).toInt() : 0;
                    final games = statInt('games');
                    final wins = statInt('wins');
                    final points = statInt('points');
                    final level = 1 + xp ~/ 100;
                    final progress = (xp % 100) / 100.0;
                    final frame = _frameColor(data);
                    final frameId = _equippedFrameId(data);
                    final link = AppLinks.playerLink(uid).toString();
                    final birthday = (data['birthday'] ?? '').toString();
                    final country = (data['country'] ?? '').toString();

                    // L7/L8: cap the column at 720px and centre it on wide
                    // desktop windows, like the hub and home screens.
                    return KivooResponsive.centered(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
                        children: <Widget>[
                          _heroCard(
                            name: name,
                            playerId: playerId,
                            level: level,
                            xp: xp,
                            progress: progress,
                            frame: frame,
                            frameId: frameId,
                            birthday: birthday,
                            country: country,
                          ),
                          if (widget.isMe) ...<Widget>[
                            const SizedBox(height: 14),
                            _currencyRow(coins: coins, gems: gems),
                          ],
                          const SizedBox(height: 14),
                          _statsRow(games: games, wins: wins, points: points),
                          const SizedBox(height: 14),
                          _badgesCard(
                            games: games,
                            wins: wins,
                            points: points,
                            level: level,
                          ),
                          if (widget.isMe) ...<Widget>[
                            const SizedBox(height: 14),
                            _qrCard(link),
                            const SizedBox(height: 14),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: _actionTile(
                                  Icons.monetization_on_rounded,
                                  AppLocalizations.tr3(
                                    'المتجر',
                                    'المتجر',
                                    'Shop',
                                  ),
                                  () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => CoinShopScreen(
                                        isArabic: widget.isArabic,
                                        isDarkMode: widget.isDarkMode,
                                        initialTab: ShopTab.frames,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _actionTile(
                                  Icons.emoji_events_rounded,
                                  AppLocalizations.tr3(
                                    'الترتيب',
                                    'الترتيب',
                                    'Leaderboard',
                                  ),
                                  () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => LeaderboardScreen(
                                        currentLanguage:
                                            AppLocalizations.currentLanguage,
                                        isDarkMode: widget.isDarkMode,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          ] else ...<Widget>[
                            const SizedBox(height: 14),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: KivooTheme.accent(
                                      widget.isDarkMode,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                  ),
                                  onPressed: _busy.isNotEmpty
                                      ? null
                                      : () => _addFriend(data),
                                  icon: const Icon(
                                    Icons.person_add_alt_1_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  label: Text(
                                    AppLocalizations.tr3(
                                      'إضافة صديق',
                                      'إضافة صديق',
                                      'Add friend',
                                    ),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => showPlayerActions(
                                    context,
                                    uid: _resolvedUid,
                                    name: name,
                                    isArabic: widget.isArabic,
                                    isDarkMode: widget.isDarkMode,
                                  ),
                                  icon: const Icon(
                                    Icons.flag_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    AppLocalizations.tr3(
                                      'بلاغ / حظر',
                                      'بلاغ / حظر',
                                      'Report / block',
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          ],
                        // M18: privacy policy and terms.
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            TextButton(
                              onPressed: () async {
                                await AppLinks.open(AppLinks.privacyPolicy);
                              },
                              child: Text(
                                AppLocalizations.tr3(
                                  'سياسة الخصوصية',
                                  'سياسة الخصوصية',
                                  'Privacy policy',
                                ),
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                await AppLinks.open(AppLinks.termsOfService);
                              },
                              child: Text(
                                AppLocalizations.tr3(
                                  'شروط الاستخدام',
                                  'شروط الاستخدام',
                                  'Terms of service',
                                ),
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  /// The premium header: avatar with a level-progress ring and a level badge,
  /// the player's name, and the player ID chip a friend can copy.
  Widget _heroCard({
    required String name,
    required String playerId,
    required int level,
    required int xp,
    required double progress,
    required Color frame,
    required String frameId,
    required String birthday,
    required String country,
  }) {
    final dark = widget.isDarkMode;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const <Color>[Color(0xFF2A1B4E), Color(0xFF123A4A)]
              : const <Color>[Color(0xFFEDE7FF), Color(0xFFDFF6FF)],
        ),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.06),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: KivooTheme.violet.withValues(alpha: dark ? 0.35 : 0.18),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Column(
        children: <Widget>[
          GestureDetector(
            onTap: widget.isMe ? _changeProfilePhoto : null,
            child: SizedBox(
              width: 118,
              height: 118,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  CustomPaint(
                    size: const Size(118, 118),
                    painter: _LevelRingPainter(
                      progress: progress,
                      isDarkMode: dark,
                    ),
                  ),
                  if (frameId.isNotEmpty)
                    FramedAvatar(
                      frameId: frameId,
                      size: 102,
                      child: UserAvatar(
                        uid: widget.uid,
                        name: name,
                        size: 82,
                        background: dark ? KivooTheme.bgDeep : Colors.white,
                        textStyle: TextStyle(
                          color: _textColor,
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: <Color>[frame, KivooTheme.violet],
                        ),
                      ),
                      child: UserAvatar(
                        uid: widget.uid,
                        name: name,
                        size: 88,
                        background: dark ? KivooTheme.bgDeep : Colors.white,
                        textStyle: TextStyle(
                          color: _textColor,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: <Color>[Color(0xFFFFC53D), Color(0xFFFF8A00)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: dark ? KivooTheme.bgDeep : Colors.white,
                          width: 2,
                        ),
                      ),
                      child: Text(
                        'Lv $level',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(
                  name.isEmpty ? 'Player' : name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.verified, color: KivooTheme.violet, size: 19),
            ],
          ),
          if (playerId.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            _idChip(playerId),
          ],
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Text(
                AppLocalizations.tr3(
                  'المستوى $level',
                  'المستوى $level',
                  'Level $level',
                ),
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const Spacer(),
              Text(
                'XP ${xp % 100} / 100',
                style: TextStyle(color: _mutedColor, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: dark
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.08),
              valueColor: AlwaysStoppedAnimation<Color>(
                KivooTheme.accent(dark),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _heroFacts(birthday: birthday, country: country),
        ],
          ),
          if (widget.isMe)
            Positioned(
              top: 0,
              right: 0,
              child: _editPill(
                birthday: birthday,
                country: country,
                username: name,
              ),
            ),
        ],
      ),
    );
  }

  /// The profile edit affordance in the hero card's top corner.
  Widget _editPill({
    required String birthday,
    required String country,
    required String username,
  }) {
    final dark = widget.isDarkMode;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _editDetails(_resolvedUid, birthday, country, username),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.28)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.edit_rounded,
                size: 14,
                color: dark ? Colors.white : KivooTheme.inkLight,
              ),
              const SizedBox(width: 5),
              Text(
                AppLocalizations.tr3('تعديل', 'تعديل', 'Edit'),
                style: TextStyle(
                  color: dark ? Colors.white : KivooTheme.inkLight,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Username, birthday and country kept inside the banner: small, quiet and
  /// separated by hairlines so the header still reads as a card, not a form.
  Widget _heroFacts({required String birthday, required String country}) {
    final dark = widget.isDarkMode;
    final notSet = AppLocalizations.tr3('مش متحدد', 'مو محدد', 'Not set');

    Widget fact(IconData icon, String label, String value) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 11, color: _mutedColor),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _mutedColor,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              value.trim().isEmpty ? notSet : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _textColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    Widget hairline() => Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: dark
          ? Colors.white.withValues(alpha: 0.10)
          : Colors.black.withValues(alpha: 0.06),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: dark
            ? Colors.black.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        children: <Widget>[
          fact(
            Icons.cake_rounded,
            AppLocalizations.tr3('الميلاد', 'الميلاد', 'Birthday'),
            birthday,
          ),
          hairline(),
          fact(
            Icons.public_rounded,
            AppLocalizations.tr3('البلد', 'البلد', 'Country'),
            country,
          ),
        ],
      ),
    );
  }

  /// The player ID as a copyable chip: one tap copies it for a friend.
  Widget _idChip(String playerId) {
    final dark = widget.isDarkMode;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        await AppLinks.copy(playerId);
        _toast(
          AppLocalizations.tr3('الـ ID اتنسخ', 'تم نسخ المعرف', 'ID copied'),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: dark
              ? Colors.black.withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: KivooTheme.cyan.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.tag_rounded, size: 15, color: KivooTheme.cyan),
            const SizedBox(width: 6),
            Text(
              playerId,
              style: TextStyle(
                color: _textColor,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.copy_rounded, size: 15, color: _mutedColor),
          ],
        ),
      ),
    );
  }

  /// Coins and gems balances. Each pill deep-links to its own tab in the one
  /// shop screen. Coins are only ever earned in the app, never bought with
  /// real money, and the gems tab says gems are not on sale yet.
  Widget _currencyRow({required int coins, required int gems}) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _currencyPill(
            value: coins,
            label: AppLocalizations.tr3('كوينز', 'كوينز', 'Coins'),
            icon: Icons.toll_rounded,
            colors: const <Color>[Color(0xFFFFB300), Color(0xFFFF6D00)],
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CoinShopScreen(
                  isArabic: widget.isArabic,
                  isDarkMode: widget.isDarkMode,
                  initialTab: ShopTab.coins,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _currencyPill(
            value: gems,
            label: AppLocalizations.tr3('جيمز', 'جيمز', 'Gems'),
            icon: Icons.diamond_rounded,
            colors: const <Color>[Color(0xFF00C6FF), Color(0xFF0072FF)],
            // Opens the same shop, already on the Gems tab. That tab says
            // plainly that gems are not for sale yet.
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CoinShopScreen(
                  isArabic: widget.isArabic,
                  isDarkMode: widget.isDarkMode,
                  initialTab: ShopTab.gems,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _currencyPill({
    required int value,
    required String label,
    required IconData icon,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors),
            borderRadius: BorderRadius.circular(18),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: colors.last.withValues(alpha: 0.4),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(
                  color: Colors.white24,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$value',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white70),
            ],
          ),
        ),
      ),
    );
  }

  /// Games, wins and points as three premium tiles.
  Widget _statsRow({
    required int games,
    required int wins,
    required int points,
  }) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _statTile(
            icon: Icons.sports_esports_rounded,
            value: '$games',
            label: AppLocalizations.tr3('ألعاب', 'ألعاب', 'Games'),
            color: const Color(0xFF7C4DFF),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            icon: Icons.emoji_events_rounded,
            value: '$wins',
            label: AppLocalizations.tr3('فوز', 'فوز', 'Wins'),
            color: const Color(0xFFFFB300),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statTile(
            icon: Icons.star_rounded,
            value: '$points',
            label: AppLocalizations.tr3('نقط', 'نقاط', 'Points'),
            color: const Color(0xFF29B6F6),
          ),
        ),
      ],
    );
  }

  Widget _statTile({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    final dark = widget.isDarkMode;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.06) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: Column(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 19),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              color: _textColor,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(color: _mutedColor, fontSize: 10)),
        ],
      ),
    );
  }

  Widget _cardBox(List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _cardTitle(String text) {
    return Text(
      text,
      style: TextStyle(
        color: _textColor,
        fontWeight: FontWeight.bold,
        fontSize: 14,
      ),
    );
  }

  /// Badges come from the numbers already on the profile, so nothing new has
  /// to be stored or secured. Locked badges show as greyed medals.
  Widget _badgesCard({
    required int games,
    required int wins,
    required int points,
    required int level,
  }) {
    final dark = widget.isDarkMode;
    final badges = <Map<String, Object>>[
      <String, Object>{
        'earned': games >= 1,
        'label': AppLocalizations.tr3('أول لعبة', 'أول لعبة', 'First game'),
        'icon': Icons.sports_esports_rounded,
      },
      <String, Object>{
        'earned': wins >= 1,
        'label': AppLocalizations.tr3('أول فوز', 'أول فوز', 'First win'),
        'icon': Icons.emoji_events_rounded,
      },
      <String, Object>{
        'earned': wins >= 5,
        'label': AppLocalizations.tr3('5 انتصارات', '5 انتصارات', '5 wins'),
        'icon': Icons.military_tech_rounded,
      },
      <String, Object>{
        'earned': points >= 100,
        'label': AppLocalizations.tr3('100 نقطة', '100 نقطة', '100 points'),
        'icon': Icons.stars_rounded,
      },
      <String, Object>{
        'earned': level >= 5,
        'label': AppLocalizations.tr3('مستوى 5', 'مستوى 5', 'Level 5'),
        'icon': Icons.workspace_premium_rounded,
      },
    ];

    return _cardBox(<Widget>[
      _cardTitle(AppLocalizations.tr3('الشارات', 'الشارات', 'Badges')),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: badges.map((badge) {
          final earned = badge['earned'] == true;
          return Expanded(
            child: Column(
              children: <Widget>[
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: earned
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              Color(0xFFFFE082),
                              Color(0xFFFF8F00),
                            ],
                          )
                        : null,
                    color: earned
                        ? null
                        : (dark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.black.withValues(alpha: 0.05)),
                    border: Border.all(
                      color: earned
                          ? const Color(0xFFFFC107)
                          : (dark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.08)),
                      width: 1.5,
                    ),
                    boxShadow: earned
                        ? <BoxShadow>[
                            BoxShadow(
                              color: const Color(
                                0xFFFFB300,
                              ).withValues(alpha: 0.45),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    earned ? badge['icon'] as IconData : Icons.lock_rounded,
                    size: 22,
                    color: earned ? Colors.white : _mutedColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  badge['label'] as String,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: earned ? _textColor : _mutedColor,
                    fontSize: 10,
                    fontWeight: earned ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    ]);
  }

  /// The QR a friend scans to open this profile, in a gradient frame, with
  /// copy and share underneath.
  Widget _qrCard(String link) {
    final dark = widget.isDarkMode;
    return Container(
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            KivooTheme.cyan.withValues(alpha: 0.7),
            KivooTheme.violet.withValues(alpha: 0.7),
          ],
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF14101F) : Colors.white,
          borderRadius: BorderRadius.circular(22.5),
        ),
        child: Column(
          children: <Widget>[
            Text(
              AppLocalizations.tr3(
                'كود بروفايلك',
                'كود ملفك',
                'Your profile code',
              ),
              style: TextStyle(
                color: _textColor,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              AppLocalizations.tr3(
                'صاحبك يصوره بكاميرا الموبايل ويفتح بروفايلك',
                'صديقك يصوره بكاميرا الجوال ويفتح ملفك',
                'A friend scans it with the phone camera to open your profile',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: _mutedColor, fontSize: 11),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: QrImageView(
                data: link,
                version: QrVersions.auto,
                size: 190,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              link,
              textAlign: TextAlign.center,
              style: TextStyle(color: _mutedColor, fontSize: 10),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await AppLinks.copy(link);
                      _toast(
                        AppLocalizations.tr3(
                          'اللينك اتنسخ',
                          'تم نسخ الرابط',
                          'Link copied',
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: Text(
                      AppLocalizations.tr3('نسخ', 'نسخ', 'Copy'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                    ),
                    onPressed: () async {
                      final text = AppLocalizations.tr3(
                        'ده بروفايلي على Kivoo: $link',
                        'هذا ملفي في Kivoo: $link',
                        'This is my Kivoo profile: $link',
                      );
                      final opened = await AppLinks.open(
                        AppLinks.whatsapp(text),
                      );
                      if (!opened) await AppLinks.copy(text);
                    },
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: Text(
                      AppLocalizations.tr3('مشاركة', 'مشاركة', 'Share'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One sheet for everything a player can edit about themselves: the photo,
  /// the username (through the paid change flow so the coin ladder stays
  /// enforced), the birthday and the country. Only the fields that actually
  /// changed are written on save.
  Future<void> _editDetails(
    String uid,
    String birthday,
    String country,
    String currentUsername,
  ) async {
    final originalBirthday = birthday;
    final originalCountry = country;
    String dateText = birthday;
    // Starts unset unless the player already saved one, so Save never
    // writes a country nobody picked.
    String? chosen = country.isEmpty ? null : country;
    String username = currentUsername;
    final dark = widget.isDarkMode;
    final notSet = AppLocalizations.tr3('مش متحدد', 'مو محدد', 'Not set');
    // The avatar frame lives on the same doc, so read it once here and keep
    // the owned list for the picker.
    String currentFrame = '';
    Set<String> ownedFrames = <String>{};
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final data = doc.data() ?? <String, dynamic>{};
      final shop = data['shop'];
      if (shop is Map) {
        currentFrame = (shop['frame'] ?? '').toString();
        if (shop['owned'] is List) {
          ownedFrames = (shop['owned'] as List)
              .where((e) => e != null)
              .map((e) => e.toString())
              .toSet();
        }
      }
    } catch (_) {}
    final originalFrame = currentFrame;
    String chosenFrame = currentFrame;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: dark ? KivooTheme.bgDeep : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 12,
            bottom: 16 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: dark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  AppLocalizations.tr3(
                    'تعديل البروفايل',
                    'تعديل الملف',
                    'Edit profile',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: GestureDetector(
                    onTap: () async {
                      await _changeProfilePhoto();
                      if (sheetContext.mounted) setSheetState(() {});
                    },
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: <Widget>[
                        UserAvatar(
                          uid: uid,
                          name: username,
                          size: 84,
                          background: dark ? KivooTheme.bgDeep : Colors.white,
                          textStyle: TextStyle(
                            color: _textColor,
                            fontSize: 30,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: KivooTheme.accent(dark),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: dark ? KivooTheme.bgDeep : Colors.white,
                              width: 2,
                            ),
                          ),
                          child: const Icon(
                            Icons.photo_camera_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  AppLocalizations.tr3(
                    'اضغط الصورة عشان تغيرها',
                    'اضغط الصورة لتغييرها',
                    'Tap the photo to change it',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _mutedColor, fontSize: 11),
                ),
                const SizedBox(height: 14),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: dark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  leading: Icon(
                    Icons.badge_rounded,
                    color: KivooTheme.accent(dark),
                  ),
                  title: Text(
                    username,
                    style: TextStyle(
                      color: _textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    AppLocalizations.tr3(
                      'اسم المستخدم',
                      'اسم المستخدم',
                      'Username',
                    ),
                    style: TextStyle(color: _mutedColor, fontSize: 11),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      final newName = await showUsernameChangeDialog(
                        context,
                        uid: uid,
                        currentName: username,
                      );
                      if (newName != null && sheetContext.mounted) {
                        setSheetState(() => username = newName);
                      }
                    },
                    child: Text(
                      AppLocalizations.tr3('تغيير', 'تغيير', 'Change'),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: dark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  leading: Icon(
                    Icons.cake_rounded,
                    color: KivooTheme.accent(dark),
                  ),
                  title: Text(
                    dateText.isEmpty ? notSet : dateText,
                    style: TextStyle(
                      color: dateText.isEmpty ? _mutedColor : _textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    AppLocalizations.tr3(
                      'تاريخ الميلاد',
                      'تاريخ الميلاد',
                      'Birthday',
                    ),
                    style: TextStyle(color: _mutedColor, fontSize: 11),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: sheetContext,
                        initialDate:
                            DateTime.tryParse(dateText) ?? DateTime(2000, 1, 1),
                        firstDate: DateTime(1940),
                        lastDate: DateTime.now(),
                      );
                      if (picked == null) return;
                      final month = picked.month.toString().padLeft(2, '0');
                      final day = picked.day.toString().padLeft(2, '0');
                      setSheetState(() {
                        dateText = '${picked.year}-$month-$day';
                      });
                    },
                    child: Text(
                      dateText.isEmpty
                          ? AppLocalizations.tr3('اختار', 'اختر', 'Pick')
                          : AppLocalizations.tr3('تغيير', 'تغيير', 'Change'),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: dark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  leading: chosen == null
                      ? Icon(
                          Icons.public_rounded,
                          color: KivooTheme.accent(dark),
                        )
                      : CircleFlag(_countryCode(chosen!), size: 26),
                  title: Text(
                    chosen ?? notSet,
                    style: TextStyle(
                      color: chosen == null ? _mutedColor : _textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    AppLocalizations.tr3('البلد', 'البلد', 'Country'),
                    style: TextStyle(color: _mutedColor, fontSize: 11),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      final picked = await _pickCountry(chosen ?? '');
                      if (picked != null && sheetContext.mounted) {
                        setSheetState(() => chosen = picked);
                      }
                    },
                    child: Text(
                      AppLocalizations.tr3('تغيير', 'تغيير', 'Change'),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: dark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  leading: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: chosenFrame.isEmpty
                          ? null
                          : LinearGradient(
                              colors: <Color>[
                                _frameColorById(chosenFrame),
                                KivooTheme.violet,
                              ],
                            ),
                      border: Border.all(
                        color: dark ? Colors.white24 : Colors.black12,
                      ),
                    ),
                    child: chosenFrame.isEmpty
                        ? Icon(
                            Icons.block_rounded,
                            size: 14,
                            color: _mutedColor,
                          )
                        : null,
                  ),
                  title: Text(
                    chosenFrame.isEmpty
                        ? AppLocalizations.tr3(
                            'بدون إطار',
                            'بدون إطار',
                            'No frame',
                          )
                        : _frameNameById(chosenFrame),
                    style: TextStyle(
                      color: _textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    AppLocalizations.tr3(
                      'إطار الصورة',
                      'إطار الصورة',
                      'Avatar frame',
                    ),
                    style: TextStyle(color: _mutedColor, fontSize: 11),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      final picked = await _pickFrame(chosenFrame, ownedFrames);
                      if (picked != null && sheetContext.mounted) {
                        setSheetState(() => chosenFrame = picked);
                      }
                    },
                    child: Text(
                      AppLocalizations.tr3('تغيير', 'تغيير', 'Change'),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: KivooTheme.accent(dark),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () async {
                      // Only write what the player actually picked; an
                      // untouched sheet must not save anything for them.
                      final updates = <String, dynamic>{};
                      if (dateText.isNotEmpty && dateText != originalBirthday) {
                        updates['birthday'] = dateText;
                      }
                      if (chosen != null && chosen != originalCountry) {
                        updates['country'] = chosen;
                      }
                      if (chosenFrame != originalFrame) {
                        updates['shop'] = <String, dynamic>{
                          'frame': chosenFrame,
                        };
                      }
                      if (updates.isEmpty) {
                        Navigator.pop(sheetContext);
                        return;
                      }
                      try {
                        await FirebaseFirestore.instance
                            .collection('users')
                            .doc(uid)
                            .set(updates, SetOptions(merge: true));
                      } catch (_) {
                        if (sheetContext.mounted) {
                          _toast(
                            AppLocalizations.tr3(
                              'تعذر الحفظ، حاول تاني',
                              'تعذّر الحفظ، حاول مجددًا',
                              'Could not save, please try again',
                            ),
                          );
                        }
                        return;
                      }
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                    child: Text(
                      AppLocalizations.tr3('حفظ', 'حفظ', 'Save'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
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

  /// ISO code for a saved country name, for drawing its flag.
  String _countryCode(String name) {
    for (final entry in kCountries) {
      if (entry[1] == name) return entry[0];
    }
    return '';
  }

  String _frameNameById(String id) {
    for (final item in kShopItems) {
      if (item.id == id) return widget.isArabic ? item.ar : item.en;
    }
    return id;
  }

  Color _frameColorById(String id) {
    for (final item in kShopItems) {
      if (item.id == id) return item.color;
    }
    return KivooTheme.cyan;
  }

  /// The searchable country picker: every country with a real SVG flag.
  Future<String?> _pickCountry(String current) async {
    final dark = widget.isDarkMode;
    final controller = TextEditingController();
    String query = '';
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: dark ? KivooTheme.bgDeep : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final list = query.isEmpty
              ? kCountries
              : kCountries
                    .where(
                      (entry) =>
                          entry[1].toLowerCase().contains(query.toLowerCase()),
                    )
                    .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
            ),
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * 0.8,
              child: Column(
                children: <Widget>[
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: dark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    AppLocalizations.tr3(
                      'اختار البلد',
                      'اختر البلد',
                      'Choose country',
                    ),
                    style: TextStyle(
                      color: _textColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: controller,
                      style: TextStyle(color: _textColor),
                      decoration: InputDecoration(
                        hintText: AppLocalizations.tr3(
                          'دور على البلد',
                          'ابحث عن البلد',
                          'Search country',
                        ),
                        prefixIcon: const Icon(Icons.search_rounded),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onChanged: (value) =>
                          setSheetState(() => query = value),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, index) {
                        final entry = list[index];
                        final selected = entry[1] == current;
                        return ListTile(
                          leading: CircleFlag(entry[0], size: 26),
                          title: Text(
                            entry[1],
                            style: TextStyle(color: _textColor),
                          ),
                          trailing: selected
                              ? Icon(
                                  Icons.check_rounded,
                                  color: KivooTheme.accent(dark),
                                )
                              : null,
                          onTap: () =>
                              Navigator.pop(sheetContext, entry[1]),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// The avatar frame picker: owned frames plus "no frame"; an empty state
  /// that leads to the shop when nothing is owned yet.
  Future<String?> _pickFrame(String current, Set<String> owned) async {
    final dark = widget.isDarkMode;
    final frames = kShopItems
        .where((item) => item.kind == 'frame' && owned.contains(item.id))
        .toList();
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: dark ? KivooTheme.bgDeep : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 12),
            Text(
              AppLocalizations.tr3('إطار الصورة', 'إطار الصورة', 'Avatar frame'),
              style: TextStyle(
                color: _textColor,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 8),
            if (frames.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                child: Column(
                  children: <Widget>[
                    Icon(Icons.style_rounded, size: 44, color: _mutedColor),
                    const SizedBox(height: 10),
                    Text(
                      AppLocalizations.tr3(
                        'لسه معندكش إطارات. تقدر تشتري إطار من المتجر أو تكسبه من مهام اليوم.',
                        'ما عندك إطارات بعد. تقدر تشتري إطار من المتجر أو تكسبه من مهام اليوم.',
                        'You do not own any frames yet. Buy one in the shop or earn one from the daily tasks.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _mutedColor, fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.accent(dark),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => CoinShopScreen(
                                isArabic: widget.isArabic,
                                isDarkMode: dark,
                              ),
                            ),
                          );
                        },
                        child: Text(
                          AppLocalizations.tr3(
                            'افتح المتجر',
                            'افتح المتجر',
                            'Open the shop',
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else ...<Widget>[
              ListTile(
                leading: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: dark ? Colors.white24 : Colors.black12,
                    ),
                  ),
                  child: Icon(
                    Icons.block_rounded,
                    size: 14,
                    color: _mutedColor,
                  ),
                ),
                title: Text(
                  AppLocalizations.tr3('بدون إطار', 'بدون إطار', 'No frame'),
                  style: TextStyle(color: _textColor),
                ),
                trailing: current.isEmpty
                    ? Icon(
                        Icons.check_rounded,
                        color: KivooTheme.accent(dark),
                      )
                    : null,
                onTap: () => Navigator.pop(sheetContext, ''),
              ),
              ...frames.map(
                (item) => ListTile(
                  leading: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: <Color>[item.color, KivooTheme.violet],
                      ),
                    ),
                  ),
                  title: Text(
                    widget.isArabic ? item.ar : item.en,
                    style: TextStyle(color: _textColor),
                  ),
                  trailing: current == item.id
                      ? Icon(
                          Icons.check_rounded,
                          color: KivooTheme.accent(dark),
                        )
                      : null,
                  onTap: () => Navigator.pop(sheetContext, item.id),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actionTile(IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: widget.isDarkMode
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: <Widget>[
              Icon(icon, color: KivooTheme.accent(widget.isDarkMode), size: 22),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: _textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Circular progress ring around the profile avatar: the track is faint, the
/// filled arc is the XP progress to the next level.
class _LevelRingPainter extends CustomPainter {
  final double progress;
  final bool isDarkMode;

  const _LevelRingPainter({required this.progress, required this.isDarkMode});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.5;
    final ringRect = (Offset.zero & size).deflate(stroke);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = isDarkMode
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.08);
    canvas.drawArc(ringRect, 0, 2 * math.pi, false, track);
    if (progress <= 0) return;
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader =
          const SweepGradient(
            colors: <Color>[Color(0xFF00E5FF), Color(0xFF7C4DFF)],
          ).createShader(ringRect);
    canvas.drawArc(
      ringRect,
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      fill,
    );
  }

  @override
  bool shouldRepaint(_LevelRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isDarkMode != isDarkMode;
}
