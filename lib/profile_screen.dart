import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'app_links.dart';
import 'app_theme.dart';
import 'coin_shop_screen.dart';
import 'firebase_database_service.dart';
import 'player_actions.dart';
import 'player_stats.dart';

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
      widget.isDarkMode ? Colors.white : const Color(0xFF172033);
  Color get _mutedColor =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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
      _toast(widget.isArabic ? 'اتبعت طلب الصداقة' : 'Friend request sent');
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
              widget.isArabic ? 'الملف الشخصي' : 'Profile',
              style: TextStyle(color: _textColor, fontWeight: FontWeight.bold),
            ),
          ),
          body: uid.isEmpty
              ? Center(
                  child: Text(
                    widget.isArabic ? 'مش مسجل دخول' : 'Not signed in',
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
                            widget.isArabic
                                ? 'مش قادرين نجيب بيانات اللاعب'
                                : 'Could not load this profile',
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

                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
                      children: <Widget>[
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: <Color>[frame, KivooTheme.violet],
                              ),
                            ),
                            child: CircleAvatar(
                              radius: 44,
                              backgroundColor: widget.isDarkMode
                                  ? const Color(0xFF171320)
                                  : Colors.white,
                              child: Text(
                                name.isEmpty
                                    ? 'P'
                                    : name.substring(0, 1).toUpperCase(),
                                style: TextStyle(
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
                                color: Color(0xFF8B5CF6),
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
                                    widget.isArabic
                                        ? 'المستوى $level'
                                        : 'Level $level',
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
                                    widget.isArabic ? 'ألعاب' : 'Games',
                                    '$games',
                                  ),
                                  _stat(
                                    widget.isArabic ? 'فوز' : 'Wins',
                                    '$wins',
                                  ),
                                  _stat(
                                    widget.isArabic ? 'نقط' : 'Points',
                                    '$points',
                                  ),
                                  _stat(
                                    widget.isArabic ? 'كوينز' : 'Coins',
                                    '$coins',
                                  ),
                                  _stat(widget.isArabic ? 'جيمز' : 'Gems', '$gems'),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _badgesCard(games: games, wins: wins, points: points, level: level),
                        const SizedBox(height: 12),
                        _detailsCard(birthday: birthday, country: country, uid: uid),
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
                                  widget.isArabic
                                      ? 'كود بروفايلك'
                                      : 'Your profile code',
                                  style: TextStyle(
                                    color: _textColor,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  widget.isArabic
                                      ? 'صاحبك يصوره بكاميرا الموبايل ويفتح بروفايلك'
                                      : 'A friend scans it with the phone camera to open your profile',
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
                                            widget.isArabic
                                                ? 'اللينك اتنسخ'
                                                : 'Link copied',
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.copy_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          widget.isArabic ? 'نسخ' : 'Copy',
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
                                          final text = widget.isArabic
                                              ? 'ده بروفايلي على Kivoo: $link'
                                              : 'This is my Kivoo profile: $link';
                                          final opened = await AppLinks.open(
                                            AppLinks.whatsapp(text),
                                          );
                                          if (!opened) await AppLinks.copy(text);
                                        },
                                        icon: const Icon(
                                          Icons.share_rounded,
                                          size: 16,
                                        ),
                                        label: Text(
                                          widget.isArabic ? 'مشاركة' : 'Share',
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
                                  widget.isArabic ? 'المتجر' : 'Shop',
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
                                  widget.isArabic ? 'الترتيب' : 'Leaderboard',
                                  () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => LeaderboardScreen(
                                        currentLanguage: widget.isArabic
                                            ? 'العربية'
                                            : 'English',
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
                                    widget.isArabic ? 'إضافة صديق' : 'Add friend',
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
                                    widget.isArabic ? 'بلاغ / حظر' : 'Report / block',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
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

    add(games >= 1, widget.isArabic ? 'أول لعبة' : 'First game',
        Icons.sports_esports_rounded);
    add(wins >= 1, widget.isArabic ? 'أول فوز' : 'First win',
        Icons.emoji_events_rounded);
    add(wins >= 5, widget.isArabic ? '5 انتصارات' : '5 wins',
        Icons.military_tech_rounded);
    add(points >= 100, widget.isArabic ? '100 نقطة' : '100 points',
        Icons.stars_rounded);
    add(level >= 5, widget.isArabic ? 'مستوى 5' : 'Level 5',
        Icons.workspace_premium_rounded);

    return _cardBox(<Widget>[
      _cardTitle(widget.isArabic ? 'الشارات' : 'Badges'),
      const SizedBox(height: 10),
      if (labels.isEmpty)
        Text(
          widget.isArabic
              ? 'لسه مفيش شارات. العب لعبة وخد أول واحدة.'
              : 'No badges yet. Play a game to earn your first one.',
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
  }) {
    final notSet = widget.isArabic ? 'مش متحدد' : 'Not set';
    return _cardBox(<Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: _cardTitle(widget.isArabic ? 'بيانات اللاعب' : 'Player details'),
          ),
          if (widget.isMe)
            TextButton.icon(
              onPressed: () => _editDetails(uid, birthday, country),
              icon: const Icon(Icons.edit_rounded, size: 15),
              label: Text(widget.isArabic ? 'تعديل' : 'Edit'),
            ),
        ],
      ),
      const SizedBox(height: 6),
      _detailRow(
        Icons.cake_rounded,
        widget.isArabic ? 'تاريخ الميلاد' : 'Birthday',
        birthday.isEmpty ? notSet : birthday,
      ),
      const SizedBox(height: 10),
      _detailRow(
        Icons.public_rounded,
        widget.isArabic ? 'البلد' : 'Country',
        country.isEmpty ? notSet : country,
      ),
    ]);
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
          backgroundColor:
              widget.isDarkMode ? const Color(0xFF171320) : Colors.white,
          title: Text(widget.isArabic ? 'بيانات اللاعب' : 'Player details'),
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
                        ? (widget.isArabic
                            ? 'اختار تاريخ الميلاد'
                            : 'Pick your birthday')
                        : dateText,
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  value: chosen,
                  dropdownColor:
                      widget.isDarkMode ? const Color(0xFF171320) : Colors.white,
                  items: countries
                      .map((name) => DropdownMenuItem<String>(
                            value: name,
                            child: Text(name),
                          ))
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
              child: Text(widget.isArabic ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .set(<String, dynamic>{
                    'birthday': dateText,
                    'country': chosen,
                  }, SetOptions(merge: true));
                } catch (_) {}
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: Text(widget.isArabic ? 'حفظ' : 'Save'),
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

