import 'dart:ui' as ui;
import '../widgets/offline_overlay.dart';

import 'package:flutter/material.dart';

import '../widgets/app_banner.dart';
import '../services/sound_manager.dart';
import 'pool_landscape.dart';
import 'pool_online_service.dart';
import 'pool_presence_avatar.dart';
import 'pool_wallet.dart';

/// One gift in the inbox, as the server sends it (or the offline preview).
class PoolGiftInfo {
  const PoolGiftInfo({
    required this.id,
    required this.fromUid,
    required this.fromName,
    required this.kind,
    required this.amount,
    required this.receivedText,
    this.claimed = false,
  });

  factory PoolGiftInfo.fromJson(Map<String, dynamic> json) => PoolGiftInfo(
    id: json['id']?.toString() ?? '',
    fromUid: json['fromUid']?.toString() ?? '',
    fromName: json['fromName']?.toString() ?? 'Player',
    kind: json['kind']?.toString() ?? 'coins',
    amount: (json['amount'] as num?)?.toInt() ?? 0,
    receivedText: json['receivedText']?.toString() ?? '',
    claimed: json['claimed'] == true,
  );

  final String id;
  final String fromUid;
  final String fromName;

  /// 'coins' | 'cash' | 'spin' | 'box'.
  final String kind;
  final int amount;
  final String receivedText;
  final bool claimed;
}

/// Gift inbox (audit item 9): gift inbox with Accept All, Send Free
/// Coins / Request Gifts, and a friend picker with checkboxes.
///
/// TRUST BOUNDARY (stated on screen): the server is the RECORD of
/// gifts — it validates that a gift exists and was not already claimed.
/// The client APPLIES the grant locally through [PoolWalletService]
/// (coins/cash go into the local pool wallet). The server-side economy
/// lands with Blaze; until then a gift is a server record + a local
/// grant, and the screen says so.
class PoolInboxScreen extends StatefulWidget {
  const PoolInboxScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    this.debugSeeded = false,
    this.debugOnline = true,
    this.debugEmpty = false,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Render/test seams.
  final bool debugSeeded;
  final bool debugOnline;
  final bool debugEmpty;

  @override
  State<PoolInboxScreen> createState() => _PoolInboxScreenState();
}

class _PoolInboxScreenState extends State<PoolInboxScreen> {
  final _service = PoolOnlineService.instance;
  final _wallet = PoolWalletService();
  List<PoolGiftInfo> _gifts = const [];
  List<PoolFriendInfoLite> _friends = const [];
  final Set<String> _picked = <String>{};
  bool _loading = true;
  final Set<String> _claiming = <String>{};
  bool _claimingAll = false;
  bool _sending = false;
  bool _requesting = false;
  bool _preview = false;

  @override
  void initState() {
    super.initState();
    if (widget.debugSeeded) {
      _loading = false;
      _preview = !widget.debugOnline;
      if (!widget.debugEmpty) {
        _gifts = const [
          PoolGiftInfo(id: 'g1', fromUid: 'u1', fromName: 'CairoShark', kind: 'coins', amount: 1000, receivedText: '2h ago'),
          PoolGiftInfo(id: 'g2', fromUid: 'u2', fromName: 'PoolFan_99', kind: 'cash', amount: 50, receivedText: '5h ago'),
          PoolGiftInfo(id: 'g3', fromUid: 'u3', fromName: 'Ammar', kind: 'spin', amount: 1, receivedText: 'Yesterday'),
          PoolGiftInfo(id: 'g4', fromUid: 'u4', fromName: 'Salma', kind: 'box', amount: 1, receivedText: 'Yesterday', claimed: true),
        ];
        _friends = const [
          PoolFriendInfoLite(uid: 'u1', name: 'CairoShark'),
          PoolFriendInfoLite(uid: 'u3', name: 'Ammar'),
          PoolFriendInfoLite(uid: 'u4', name: 'Salma'),
          PoolFriendInfoLite(uid: 'u5', name: 'Marwan'),
        ];
        _picked.add('u3');
      }
      return;
    }
    _load();
    _service.ensureListening();
    _service.onInbox.listen((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    if (_service.isOnline) {
      final inboxRes = await _service.fetchInbox();
      final friendsRes = await _service.fetchFriends();
      if (mounted && inboxRes['ok'] == true && inboxRes['data'] is Map) {
        final data = inboxRes['data'] as Map<String, dynamic>;
        final gifts = (data['gifts'] as List?) ?? const [];
        final fData = (friendsRes['data'] is Map)
            ? friendsRes['data'] as Map<String, dynamic>
            : null;
        final friends = (fData?['friends'] as List?) ?? const [];
        setState(() {
          _gifts = gifts
              .map(
                (e) => PoolGiftInfo.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList();
          _friends = friends
              .map(
                (e) => PoolFriendInfoLite.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList();
          _loading = false;
        });
        return;
      }
    }
    if (mounted) {
      setState(() {
        _gifts = const [
          PoolGiftInfo(
            id: 'preview-g1',
            fromUid: 'preview-1',
            fromName: 'PoolFan_99',
            kind: 'coins',
            amount: 1000,
            receivedText: '2h ago',
          ),
          PoolGiftInfo(
            id: 'preview-g2',
            fromUid: 'preview-2',
            fromName: 'CairoShark',
            kind: 'spin',
            amount: 1,
            receivedText: '5h ago',
          ),
        ];
        _friends = const [
          PoolFriendInfoLite(uid: 'preview-1', name: 'PoolFan_99'),
          PoolFriendInfoLite(uid: 'preview-2', name: 'CairoShark'),
        ];
        _loading = false;
        _preview = true;
      });
    }
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  String _giftLabel(PoolGiftInfo gift) {
    switch (gift.kind) {
      case 'cash':
        return '💎 ${gift.amount} ${_tr('كاش', 'كاش', 'cash')}';
      case 'spin':
        return '🎡 ${_tr('لفّة مجانية', 'لفة مجانية', 'free spin')}';
      case 'box':
        return '📦 ${_tr('صندوق', 'صندوق', 'box')}';
      case 'coins':
      default:
        return '🪙 ${gift.amount} ${_tr('عملة', 'عملة', 'coins')}';
    }
  }

  Future<void> _claim(PoolGiftInfo gift) async {
    if (gift.claimed || _claiming.contains(gift.id)) return;
    // Economy guard: offline gift claim must not pay out locally.
    if (coinsNeedNet(context)) return;
    SoundManager.playClick();
    setState(() => _claiming.add(gift.id));
    if (_service.isOnline) {
      final res = await _service.claimGift(gift.id);
      if (res['ok'] != true) {
        if (mounted) {
          // KIVOO_SNACKBAR: user messages use the shared top banner
          // (AppBanner), never a bottom SnackBar.
          AppBanner.show(
            context,
            _tr(
              'الهدية دي اتاخدت قبل كده أو مش موجودة',
              'هذه الهدية أُخذت من قبل أو غير موجودة',
              'This gift was already claimed or does not exist',
            ),
            type: AppBannerType.error,
          );
        }
        if (mounted) setState(() => _claiming.remove(gift.id));
        return;
      }
    }
    // The client applies the grant locally (trust boundary — see header).
    if (gift.kind == 'coins') await _wallet.addCoins(gift.amount);
    if (gift.kind == 'cash') await _wallet.addCash(gift.amount);
    if (mounted) {
      setState(() {
        _gifts = _gifts
            .map(
              (g) => g.id == gift.id
                  ? PoolGiftInfo(
                      id: g.id,
                      fromUid: g.fromUid,
                      fromName: g.fromName,
                      kind: g.kind,
                      amount: g.amount,
                      receivedText: g.receivedText,
                      claimed: true,
                    )
                  : g,
            )
            .toList();
      });
      setState(() => _claiming.remove(gift.id));
      AppBanner.show(
        context,
        _tr(
          'اخدت ${_giftLabel(gift)} من ${gift.fromName}',
          'أخذت ${_giftLabel(gift)} من ${gift.fromName}',
          'Claimed ${_giftLabel(gift)} from ${gift.fromName}',
        ),
        type: AppBannerType.success,
      );
    }
  }

  Future<void> _claimAll() async {
    if (_claimingAll) return;
    setState(() => _claimingAll = true);
    for (final gift in _gifts.where((g) => !g.claimed).toList()) {
      await _claim(gift);
    }
    if (mounted) setState(() => _claimingAll = false);
  }

  Future<void> _sendFreeCoins() async {
    if (_picked.isEmpty) {
      AppBanner.show(
        context,
        _tr(
          'اختار صحاب الأول من الليست',
          'اختر أصدقاء أولًا من القائمة',
          'Pick friends from the list first',
        ),
        type: AppBannerType.warning,
      );
      return;
    }
    if (!_service.isOnline) {
      AppBanner.show(
        context,
        _tr(
          'لازم تكون متصل بالسيرفر عشان تبعت هدايا',
          'يجب أن تكون متصلًا بالخادم لإرسال هدايا',
          'Connect to the server to send gifts',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    setState(() => _sending = true);
    var sent = 0;
    for (final uid in _picked) {
      final res = await _service.sendGift(
        toUid: uid,
        kind: 'coins',
        amount: 500,
      );
      if (res['ok'] == true) sent++;
    }
    if (mounted) setState(() => _sending = false);
    if (mounted) {
      setState(() => _picked.clear());
      AppBanner.show(
        context,
        _tr(
          'بعت 500 عملة مجانية لـ $sent من صحابك',
          'أرسلت 500 عملة مجانية إلى $sent من أصدقائك',
          'Sent 500 free coins to $sent friends',
        ),
        type: AppBannerType.success,
      );
    }
  }

  Future<void> _requestGifts() async {
    if (_picked.isEmpty) {
      AppBanner.show(
        context,
        _tr(
          'اختار صحاب الأول من الليست',
          'اختر أصدقاء أولًا من القائمة',
          'Pick friends from the list first',
        ),
        type: AppBannerType.warning,
      );
      return;
    }
    if (!_service.isOnline) {
      AppBanner.show(
        context,
        _tr(
          'لازم تكون متصل بالسيرفر عشان تطلب هدايا',
          'يجب أن تكون متصلًا بالخادم لطلب هدايا',
          'Connect to the server to request gifts',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    setState(() => _requesting = true);
    var sent = 0;
    for (final uid in _picked) {
      final res = await _service.sendGift(toUid: uid, kind: 'request');
      if (res['ok'] == true) sent++;
    }
    if (mounted) setState(() => _requesting = false);
    if (mounted) {
      setState(() => _picked.clear());
      AppBanner.show(
        context,
        _tr(
          'طلبت هدايا من $sent من صحابك',
          'طلبت هدايا من $sent من أصدقائك',
          'Requested gifts from $sent friends',
        ),
        type: AppBannerType.success,
      );
    }
  }

  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  bool get _online =>
      widget.debugSeeded ? widget.debugOnline : _service.isOnline;

  Widget _panel({required Widget child, EdgeInsets? padding}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unclaimed = _gifts.where((g) => !g.claimed).length;
    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.webp', fit: BoxFit.cover),
            ColoredBox(
              color: const Color(0xFF0B0805).withValues(alpha: 0.34),
            ),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(36, 26, 36, 30),
                  child: Column(
                    children: <Widget>[
                      _topBar(unclaimed),
                      const SizedBox(height: 20),
                      if (!_online) ...<Widget>[
                        _offlineStrip(),
                        const SizedBox(height: 16),
                      ],
                      Expanded(
                        child: _loading
                            ? _skeleton()
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Expanded(flex: 3, child: _giftsArea()),
                                  const SizedBox(width: 22),
                                  Expanded(flex: 2, child: _friendsArea()),
                                ],
                              ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _tr(
                          'السيرفر بيتأكد إن كل هدية موجودة ومتاخدتش قبل كده، والمنحة نفسها بتتطبق محلياً لحد ما اقتصاد السيرفر يكمل.',
                          'يتحقق الخادم من وجود كل هدية وأنها لم تُؤخذ من قبل، وتُطبق المنحة محليًا حتى يكتمل اقتصاد الخادم.',
                          'The server validates every gift (it must exist and be unclaimed); the grant itself is applied locally until the server-side economy lands.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.45),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar(int unclaimed) {
    return Row(
      children: <Widget>[
        Material(
          color: const Color(0xFF1A1028).withValues(alpha: 0.86),
          shape: CircleBorder(
            side: BorderSide(color: _violet.withValues(alpha: 0.5)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).maybePop(),
            child: const SizedBox(
              width: 54,
              height: 54,
              child: Icon(Icons.arrow_back_rounded, color: _gold, size: 27),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'INBOX',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _softWhite,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 4,
                height: 1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _tr('الهدايا', 'الهدايا', 'Gifts'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.6),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(width: 22),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _online
                      ? const Color(0xFF4ADE80)
                      : const Color(0xFFF87171),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _online
                    ? _tr('متصل', 'متصل', 'Online')
                    : _tr('غير متصل', 'غير متصل', 'Offline'),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.85),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        if (unclaimed > 0)
          FilledButton.icon(
            onPressed: _claimingAll ? null : _claimAll,
            icon: _claimingAll
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Color(0xFF201600),
                    ),
                  )
                : const Icon(Icons.done_all_rounded, size: 20),
            label: Text(
              _tr('خد الكل ($unclaimed)', 'خذ الكل ($unclaimed)',
                  'Accept All ($unclaimed)'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: const Color(0xFF201600),
              disabledBackgroundColor: _gold.withValues(alpha: 0.5),
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
          ),
      ],
    );
  }

  Widget _offlineStrip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF87171).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFF87171).withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.cloud_off_rounded,
              color: Color(0xFFF87171), size: 21),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              _preview
                  ? _tr(
                      'إنت غير متصل — اللي شايفه ده معاينة بس، مش هدايا حقيقية من السيرفر. الإرسال والطلب محتاجين اتصال.',
                      'أنت غير متصل — ما تراه معاينة فقط، وليس هدايا حقيقية من الخادم. الإرسال والطلب يحتاجان اتصالًا.',
                      'You are offline — this is a preview, not real server gifts. Sending and requesting need a connection.',
                    )
                  : _tr(
                      'إنت غير متصل بالسيرفر — الإرسال والطلب محتاجين اتصال.',
                      'أنت غير متصل بالخادم — الإرسال والطلب يحتاجان اتصالًا.',
                      'You are offline — sending and requesting need a connection.',
                    ),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.88),
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, {String? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              color: _softWhite,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Container(height: 1, color: _gold.withValues(alpha: 0.35)),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 16),
            Text(
              trailing,
              style: const TextStyle(
                color: _gold,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---- received gifts ----

  Widget _giftsArea() {
    final unclaimed = _gifts.where((g) => !g.claimed).length;
    return Column(
      children: <Widget>[
        _sectionTitle(
          _tr('هدايا وصلتك', 'هدايا وصلتك', 'Received gifts'),
          trailing: unclaimed > 0
              ? _tr('$unclaimed مستنية', '$unclaimed بانتظارك',
                  '$unclaimed waiting')
              : null,
        ),
        Expanded(
          child: _gifts.isEmpty
              ? _emptyGifts()
              : ListView.separated(
                  itemCount: _gifts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 14),
                  itemBuilder: (context, i) => _giftCard(_gifts[i]),
                ),
        ),
      ],
    );
  }

  Widget _emptyGifts() {
    return Center(
      child: SizedBox(
        width: 560,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(42, 36, 42, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Image.asset('assets/hub/box_crate.png', width: 96, height: 96),
              const SizedBox(height: 20),
              Text(
                _tr('مفيش هدايا دلوقتي', 'لا توجد هدايا الآن',
                    'No gifts right now'),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                _tr(
                  'صحابك يقدروا يبعتولك من شاشة الهدايا بتاعتهم — أو اطلب منهم من الجنب.',
                  'يمكن لأصدقائك إرسال هدايا لك من شاشة الهدايا — أو اطلب منهم من الجانب.',
                  'Friends can send you gifts from their Inbox — or request some from the side panel.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.7),
                  fontSize: 15.5,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  (Widget, Color) _giftArt(PoolGiftInfo gift) {
    switch (gift.kind) {
      case 'cash':
        return (
          Image.asset('assets/hub/pill_cash.png', width: 56, height: 56),
          const Color(0xFF7DD3FC),
        );
      case 'spin':
        return (
          Image.asset('assets/hub/live_bonus.png', width: 64, height: 64),
          _violet,
        );
      case 'box':
        return (
          Image.asset('assets/hub/box_crate.png', width: 64, height: 64),
          _violet,
        );
      case 'coins':
      default:
        return (
          Image.asset('assets/hub/pill_coins.png', width: 56, height: 56),
          _gold,
        );
    }
  }

  String _giftTitle(PoolGiftInfo gift) {
    switch (gift.kind) {
      case 'cash':
        return '${gift.amount} ${_tr('كاش', 'كاش', 'cash')}';
      case 'spin':
        return _tr('لفّة مجانية', 'لفة مجانية', 'Free spin');
      case 'box':
        return _tr('صندوق', 'صندوق', 'Box');
      case 'coins':
      default:
        return '${gift.amount} ${_tr('عملة', 'عملة', 'coins')}';
    }
  }

  Widget _giftCard(PoolGiftInfo gift) {
    final (art, accent) = _giftArt(gift);
    final claiming = _claiming.contains(gift.id);
    return Opacity(
      opacity: gift.claimed ? 0.62 : 1,
      child: _panel(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        child: Row(
          children: <Widget>[
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.12),
                border: Border.all(color: accent.withValues(alpha: 0.55)),
              ),
              child: Center(child: art),
            ),
            const SizedBox(width: 22),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _giftTitle(gift),
                    style: const TextStyle(
                      color: _softWhite,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: _violet.withValues(alpha: 0.35),
                        child: Text(
                          gift.fromName.isEmpty
                              ? '?'
                              : gift.fromName[0].toUpperCase(),
                          style: const TextStyle(
                            color: _softWhite,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        '${_tr('من', 'من', 'from')} ${gift.fromName}',
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.85),
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(Icons.schedule_rounded,
                          size: 16,
                          color: _softWhite.withValues(alpha: 0.45)),
                      const SizedBox(width: 5),
                      Text(
                        gift.receivedText,
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.55),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (gift.claimed)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(Icons.check_circle_rounded,
                      color: _gold, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    _tr('اتاخدت', 'أُخذت', 'Claimed'),
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.8),
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              )
            else
              FilledButton(
                onPressed: claiming ? null : () => _claim(gift),
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: const Color(0xFF201600),
                  disabledBackgroundColor: _gold.withValues(alpha: 0.5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: claiming
                    ? const SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Color(0xFF201600),
                        ),
                      )
                    : Text(
                        _tr('خدها', 'خذها', 'Accept'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  // ---- send / request ----

  Widget _friendsArea() {
    return Column(
      children: <Widget>[
        _sectionTitle(
          _tr('ابعت / اطلب', 'أرسل / اطلب', 'Send / Request'),
          trailing: _picked.isEmpty
              ? null
              : _tr('${_picked.length} مختارين', '${_picked.length} محددين',
                  '${_picked.length} selected'),
        ),
        Expanded(
          child: _panel(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  _tr(
                    'علّم على صحابك، وبعدين اختار: ابعت 500 عملة مجانية لكل واحد، أو اطلب هدايا.',
                    'حدّد أصدقاءك، ثم اختر: أرسل 500 عملة مجانية لكل واحد، أو اطلب هدايا.',
                    'Tick your friends, then choose: send 500 free coins to each, or request gifts.',
                  ),
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.7),
                    fontSize: 14.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: _friends.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(Icons.group_off_rounded,
                                  color: _softWhite.withValues(alpha: 0.4),
                                  size: 52),
                              const SizedBox(height: 14),
                              Text(
                                _tr('مفيش صحاب لسه', 'لا أصدقاء بعد',
                                    'No friends yet'),
                                style: TextStyle(
                                  color: _softWhite.withValues(alpha: 0.75),
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          itemCount: _friends.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, i) =>
                              _friendRow(_friends[i]),
                        ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _sending || _requesting ? null : _sendFreeCoins,
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Color(0xFF201600),
                          ),
                        )
                      : const Icon(Icons.card_giftcard_rounded, size: 20),
                  label: Text(
                    _tr('ابعت عملات مجانية (500 لكل واحد)',
                        'أرسل عملات مجانية (500 لكل واحد)',
                        'Send Free Coins (500 each)'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF201600),
                    disabledBackgroundColor: _gold.withValues(alpha: 0.45),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 11),
                OutlinedButton.icon(
                  onPressed: _sending || _requesting ? null : _requestGifts,
                  icon: _requesting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: _softWhite,
                          ),
                        )
                      : const Icon(Icons.handshake_rounded, size: 20),
                  label: Text(
                    _tr('اطلب هدايا', 'اطلب هدايا', 'Request Gifts'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _softWhite,
                    side: BorderSide(color: _violet.withValues(alpha: 0.65)),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _friendRow(PoolFriendInfoLite friend) {
    final picked = _picked.contains(friend.uid);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () {
          SoundManager.playClick();
          setState(() {
            if (picked) {
              _picked.remove(friend.uid);
            } else {
              _picked.add(friend.uid);
            }
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: picked
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: picked
                  ? _gold.withValues(alpha: 0.8)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: picked ? _gold : Colors.transparent,
                  border: Border.all(
                    color: picked
                        ? _gold
                        : _softWhite.withValues(alpha: 0.45),
                    width: 1.6,
                  ),
                ),
                child: picked
                    ? const Icon(Icons.check_rounded,
                        size: 18, color: Color(0xFF201600))
                    : null,
              ),
              const SizedBox(width: 14),
              PoolPresenceAvatar(
                name: friend.name,
                presence: poolPresenceFromStatus(friend.status),
                radius: 19,
                backgroundColor: _violet.withValues(alpha: 0.35),
                foregroundColor: _softWhite,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  friend.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: picked
                        ? _gold
                        : _softWhite.withValues(alpha: 0.9),
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skeleton() {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          flex: 3,
          child: Column(
            children: <Widget>[
              for (var i = 0; i < 4; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 14),
                _panel(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: <Widget>[
                      bar(88, 88),
                      const SizedBox(width: 22),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          bar(220, 24),
                          const SizedBox(height: 12),
                          bar(300, 16),
                        ],
                      ),
                      const Spacer(),
                      bar(120, 48),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 22),
        Expanded(
          flex: 2,
          child: _panel(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                bar(420, 16),
                const SizedBox(height: 10),
                bar(340, 16),
                const SizedBox(height: 24),
                for (var i = 0; i < 4; i++) ...<Widget>[
                  bar(520, 56),
                  const SizedBox(height: 12),
                ],
                const Spacer(),
                bar(520, 52),
                const SizedBox(height: 12),
                bar(520, 52),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Minimal friend row for the picker (the full shape lives in
/// pool_friends_screen.dart).
class PoolFriendInfoLite {
  const PoolFriendInfoLite({
    required this.uid,
    required this.name,
    this.status,
    this.lastSeenMs,
  });

  factory PoolFriendInfoLite.fromJson(Map<String, dynamic> json) =>
      PoolFriendInfoLite(
        uid: json['uid']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Player',
        status: json['status']?.toString(),
        lastSeenMs: (json['lastSeenMs'] as num?)?.toInt(),
      );

  final String uid;
  final String name;
  final String? status;
  final int? lastSeenMs;
}
