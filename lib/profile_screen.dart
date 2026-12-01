import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'app_links.dart';
import 'app_theme.dart';
import 'kivoo_responsive.dart';
import 'coin_shop_screen.dart';
import 'firebase_database_service.dart';
import 'player_actions.dart';
import 'player_stats.dart';
import 'app_banner.dart';
import 'profile_photo.dart';
import 'localization.dart';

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
                AppLocalizations.tr3(
                  'اختار من الموبايل',
                  'اختر من الجوال',
                  'Choose from phone',
                ),
              ),
              onTap: () => Navigator.pop(sheetContext, 'gallery'),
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
                    final link = AppLinks.playerLink(uid).toString();
                    final birthday = (data['birthday'] ?? '').toString();
                    final country = (data['country'] ?? '').toString();

                    // L7/L8: cap the column at 720px and centre it on wide
                    // desktop windows, like the hub and home screens.
                    return KivooResponsive.centered(
                      child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
                      children: <Widget>[
                        Center(
                          child: GestureDetector(
                            onTap: widget.isMe ? _changeProfilePhoto : null,
                            child: Container(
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
                                background: widget.isDarkMode
                                    ? KivooTheme.bgDeep
                                    : Colors.white,
                                textStyle: TextStyle(
                                  color: _textColor,
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                name.isEmpty ? 'Player' : name,
                                style: TextStyle(
                                  color: _textColor,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.verified,
                                color: KivooTheme.violet,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                        if (playerId.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Center(
                            child: Text(
                              'ID: $playerId',
                              style: TextStyle(
                                color: _mutedColor,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: widget.isDarkMode
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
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
                                      fontSize: 14,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '$xp XP',
                                    style: TextStyle(
                                      color: _mutedColor,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 8,
                                  backgroundColor: widget.isDarkMode
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : Colors.black.withValues(alpha: 0.08),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    KivooTheme.accent(widget.isDarkMode),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                children: <Widget>[
                                  _stat(
                                    AppLocalizations.tr3(
                                      'ألعاب',
                                      'ألعاب',
                                      'Games',
                                    ),
                                    '$games',
                                  ),
                                  _stat(
                                    AppLocalizations.tr3('فوز', 'فوز', 'Wins'),
                                    '$wins',
                                  ),
                                  _stat(
                                    AppLocalizations.tr3(
                                      'نقط',
                                      'نقاط',
                                      'Points',
                                    ),
                                    '$points',
                                  ),
                                  _stat(
                                    AppLocalizations.tr3(
                                      'كوينز',
                                      'كوينز',
                                      'Coins',
                                    ),
                                    '$coins',
                                  ),
                                  _stat(
                                    AppLocalizations.tr3(
                                      'جيمز',
                                      'جيمز',
                                      'Gems',
                                    ),
                                    '$gems',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _badgesCard(
                          games: games,
                          wins: wins,
                          points: points,
                          level: level,
                        ),
                        const SizedBox(height: 12),
                        _detailsCard(
                          birthday: birthday,
                          country: country,
                          uid: uid,
                          username: name,
                        ),
                        const SizedBox(height: 16),
                        if (widget.isMe) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: widget.isDarkMode
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(20),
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
                                  style: TextStyle(
                                    color: _mutedColor,
                                    fontSize: 11,
                                  ),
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
                                  style: TextStyle(
                                    color: _mutedColor,
                                    fontSize: 10,
                                  ),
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
                                        icon: const Icon(
                                          Icons.copy_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          AppLocalizations.tr3(
                                            'نسخ',
                                            'نسخ',
                                            'Copy',
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFF25D366,
                                          ),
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
                                          if (!opened)
                                            await AppLinks.copy(text);
                                        },
                                        icon: const Icon(
                                          Icons.share_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          AppLocalizations.tr3(
                                            'مشاركة',
                                            'مشاركة',
                                            'Share',
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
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

  /// Badges come from the numbers already on the profile, so nothing new has to
  /// be stored or secured.
  Widget _badgesCard({
    required int games,
    required int wins,
    required int points,
    required int level,
  }) {
    final labels = <String>[];
    final icons = <IconData>[];
    void add(bool earned, String label, IconData icon) {
      if (!earned) return;
      labels.add(label);
      icons.add(icon);
    }

    add(
      games >= 1,
      AppLocalizations.tr3('أول لعبة', 'أول لعبة', 'First game'),
      Icons.sports_esports_rounded,
    );
    add(
      wins >= 1,
      AppLocalizations.tr3('أول فوز', 'أول فوز', 'First win'),
      Icons.emoji_events_rounded,
    );
    add(
      wins >= 5,
      AppLocalizations.tr3('5 انتصارات', '5 انتصارات', '5 wins'),
      Icons.military_tech_rounded,
    );
    add(
      points >= 100,
      AppLocalizations.tr3('100 نقطة', '100 نقطة', '100 points'),
      Icons.stars_rounded,
    );
    add(
      level >= 5,
      AppLocalizations.tr3('مستوى 5', 'مستوى 5', 'Level 5'),
      Icons.workspace_premium_rounded,
    );

    return _cardBox(<Widget>[
      _cardTitle(AppLocalizations.tr3('الشارات', 'الشارات', 'Badges')),
      const SizedBox(height: 10),
      if (labels.isEmpty)
        Text(
          AppLocalizations.tr3(
            'لسه مفيش شارات. العب لعبة وخد أول واحدة.',
            'لسا ما في شارات. العب لعبة وخذ أول واحدة.',
            'No badges yet. Play a game to earn your first one.',
          ),
          style: TextStyle(color: _mutedColor, fontSize: 12),
        )
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List<Widget>.generate(labels.length, (index) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: KivooTheme.violet.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icons[index], size: 15, color: KivooTheme.violet),
                  const SizedBox(width: 6),
                  Text(
                    labels[index],
                    style: TextStyle(color: _textColor, fontSize: 12),
                  ),
                ],
              ),
            );
          }),
        ),
    ]);
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 17, color: _mutedColor),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: _mutedColor, fontSize: 13)),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _textColor,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _detailsCard({
    required String birthday,
    required String country,
    required String uid,
    required String username,
  }) {
    final notSet = AppLocalizations.tr3('مش متحدد', 'مو محدد', 'Not set');
    return _cardBox(<Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: _cardTitle(
              AppLocalizations.tr3(
                'بيانات اللاعب',
                'بيانات اللاعب',
                'Player details',
              ),
            ),
          ),
          if (widget.isMe)
            TextButton.icon(
              onPressed: () => _editDetails(uid, birthday, country),
              icon: const Icon(Icons.edit_rounded, size: 15),
              label: Text(AppLocalizations.tr3('تعديل', 'تعديل', 'Edit')),
            ),
        ],
      ),
      const SizedBox(height: 6),
      _detailRow(
        Icons.badge_rounded,
        AppLocalizations.tr3('اسم المستخدم', 'اسم المستخدم', 'Username'),
        username.isEmpty ? notSet : username,
      ),
      const SizedBox(height: 10),
      _detailRow(
        Icons.cake_rounded,
        AppLocalizations.tr3('تاريخ الميلاد', 'تاريخ الميلاد', 'Birthday'),
        birthday.isEmpty ? notSet : birthday,
      ),
      const SizedBox(height: 10),
      _detailRow(
        Icons.public_rounded,
        AppLocalizations.tr3('البلد', 'البلد', 'Country'),
        country.isEmpty ? notSet : country,
      ),
      // M16: the username can be changed after the first setup, with the
      // same uniqueness validation the setup dialog uses.
      if (widget.isMe) ...<Widget>[
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _changeUsername(uid, username),
            icon: const Icon(Icons.badge_rounded, size: 16),
            label: Text(
              AppLocalizations.tr3(
                'تغيير اسم المستخدم',
                'تغيير اسم المستخدم',
                'Change username',
              ),
            ),
          ),
        ),
      ],
    ]);
  }

  /// Changes the username, reusing the same validation as the first-setup
  /// dialog: allowed characters, uniqueness, and the banned-words check in
  /// [FirebaseDatabaseService.saveUserProfile]. The old name is freed so
  /// someone else can take it.
  Future<void> _changeUsername(String uid, String currentName) async {
    if (uid.isEmpty) return;
    final controller = TextEditingController(text: currentName);
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          AppLocalizations.tr3(
            'تغيير اسم المستخدم',
            'تغيير اسم المستخدم',
            'Change username',
          ),
        ),
        content: TextField(
          controller: controller,
          maxLength: 20,
          autofocus: true,
          decoration: InputDecoration(
            hintText: AppLocalizations.tr3(
              'حروف إنجليزية وأرقام و _ بس',
              'حروف إنجليزية وأرقام و _ بس',
              'English letters, numbers and _ only',
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(AppLocalizations.tr3('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(AppLocalizations.tr3('حفظ', 'حفظ', 'Save')),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final cleaned = FirebaseDatabaseService.normalizeUsername(picked);
    if (!FirebaseDatabaseService.isValidUsername(cleaned)) {
      _toast(
        AppLocalizations.tr3(
          'اسم المستخدم لازم يكون حروف إنجليزي وأرقام و _ بس، بدون مسافات أو رموز',
          'اسم المستخدم لازم يكون حروف إنجليزية وأرقام و _ بس، بدون مسافات أو رموز',
          'Username may only contain English letters, numbers and _, with no spaces or symbols',
        ),
      );
      return;
    }
    if (cleaned == FirebaseDatabaseService.normalizeUsername(currentName)) {
      return;
    }
    setState(() => _busy = 'username');
    try {
      final taken = await FirebaseDatabaseService.isUsernameTaken(cleaned);
      if (taken) {
        _toast(
          AppLocalizations.tr3(
            'الاسم ده متاخد، اختار اسم تاني',
            'الاسم هذا محجوز، اختر اسم ثاني',
            'This username is already taken, choose another one',
          ),
        );
        return;
      }
      await FirebaseDatabaseService.saveUserProfile(
        cleaned,
        uid: uid,
        reserveUsername: true,
      );
      await FirebaseDatabaseService.releaseUsernameReservation(
        currentName,
        uid,
      );
      if (!mounted) return;
      setState(() {});
      _toast(
        AppLocalizations.tr3(
          'اسم المستخدم اتحفظ',
          'تم حفظ اسم المستخدم',
          'Username saved',
        ),
      );
    } catch (e) {
      _toast(
        e is StateError
            ? e.message
            : AppLocalizations.tr3(
                'تعذر تغيير الاسم، جرب تاني',
                'ما تم تغيير الاسم، جرّب مرة ثانية',
                'Could not change the username, try again',
              ),
      );
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  Future<void> _editDetails(String uid, String birthday, String country) async {
    final countries = <String>[
      'Egypt',
      'Saudi Arabia',
      'United Arab Emirates',
      'Kuwait',
      'Qatar',
      'Bahrain',
      'Oman',
      'Jordan',
      'Lebanon',
      'Morocco',
      'Algeria',
      'Tunisia',
      'Libya',
      'Iraq',
      'Sudan',
      'Other',
    ];
    if (country.isNotEmpty && !countries.contains(country)) {
      countries.add(country);
    }
    String dateText = birthday;
    String chosen = country.isEmpty ? countries.first : country;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: widget.isDarkMode
              ? KivooTheme.bgDeep
              : Colors.white,
          title: Text(
            AppLocalizations.tr3(
              'بيانات اللاعب',
              'بيانات اللاعب',
              'Player details',
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate:
                          DateTime.tryParse(dateText) ?? DateTime(2000, 1, 1),
                      firstDate: DateTime(1940),
                      lastDate: DateTime.now(),
                    );
                    if (picked == null) return;
                    final month = picked.month.toString().padLeft(2, '0');
                    final day = picked.day.toString().padLeft(2, '0');
                    setDialogState(() {
                      dateText = '${picked.year}-$month-$day';
                    });
                  },
                  icon: const Icon(Icons.cake_rounded, size: 18),
                  label: Text(
                    dateText.isEmpty
                        ? (AppLocalizations.tr3(
                            'اختار تاريخ الميلاد',
                            'اختر تاريخ الميلاد',
                            'Pick your birthday',
                          ))
                        : dateText,
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  value: chosen,
                  dropdownColor: widget.isDarkMode
                      ? KivooTheme.bgDeep
                      : Colors.white,
                  items: countries
                      .map(
                        (name) => DropdownMenuItem<String>(
                          value: name,
                          child: Text(name),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() => chosen = value);
                  },
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(AppLocalizations.tr3('إلغاء', 'إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                // m16: close only on success — the old code swallowed the
                // error and closed anyway, so a failed save looked saved.
                try {
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .set(<String, dynamic>{
                        'birthday': dateText,
                        'country': chosen,
                      }, SetOptions(merge: true));
                } catch (_) {
                  if (dialogContext.mounted) {
                    _toast(AppLocalizations.tr3(
                      'تعذر الحفظ، حاول تاني',
                      'تعذّر الحفظ، حاول مجددًا',
                      'Could not save, please try again',
                    ));
                  }
                  return;
                }
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: Text(AppLocalizations.tr3('حفظ', 'حفظ', 'Save')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Column(
      children: <Widget>[
        Text(
          value,
          style: TextStyle(
            color: _textColor,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(color: _mutedColor, fontSize: 10)),
      ],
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
