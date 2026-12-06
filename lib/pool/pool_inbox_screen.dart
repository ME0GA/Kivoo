import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../widgets/app_banner.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';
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
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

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

  @override
  void initState() {
    super.initState();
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
    if (gift.claimed) return;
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
    for (final gift in _gifts.where((g) => !g.claimed).toList()) {
      await _claim(gift);
    }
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
    var sent = 0;
    for (final uid in _picked) {
      final res = await _service.sendGift(
        toUid: uid,
        kind: 'coins',
        amount: 500,
      );
      if (res['ok'] == true) sent++;
    }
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
    var sent = 0;
    for (final uid in _picked) {
      final res = await _service.sendGift(toUid: uid, kind: 'request');
      if (res['ok'] == true) sent++;
    }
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

  @override
  Widget build(BuildContext context) {
    final online = _service.isOnline;
    final unclaimed = _gifts.where((g) => !g.claimed).length;
    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _tr('الهدايا', 'الهدايا', 'Inbox'),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
          ),
        ),
        actions: [
          if (unclaimed > 0)
            TextButton(
              onPressed: _claimAll,
              child: Text(
                _tr('خد الكل ($unclaimed)', 'خذ الكل ($unclaimed)', 'Accept All ($unclaimed)'),
                style: const TextStyle(
                  color: KivooTheme.goldCoin,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          if (online)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: PoolLiveChip(),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                PoolOfflineBanner(online: online),
                const PoolSectionTitle('🎁 Gifts'),
                if (_gifts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _tr(
                        'مفيش هدايا دلوقتي — صحابك يقدروا يبعتولك من شاشة الهدايا بتاعتهم.',
                        'لا توجد هدايا الآن — يمكن لأصدقائك إرسال هدايا لك من شاشة الهدايا.',
                        'No gifts right now — friends can send you gifts from their Inbox.',
                      ),
                      style: const TextStyle(color: Colors.white54),
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final gift in _gifts)
                  PoolGlassCard(
                    child: Row(
                      children: [
                        const Text('🎁', style: TextStyle(fontSize: 26)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _giftLabel(gift),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14.5,
                                ),
                              ),
                              Text(
                                '${_tr('من', 'من', 'from')} ${gift.fromName} • ${gift.receivedText}',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          onPressed: gift.claimed ? null : () => _claim(gift),
                          style: FilledButton.styleFrom(
                            backgroundColor: gift.claimed
                                ? Colors.white12
                                : const Color(0xFF22C55E),
                            foregroundColor: Colors.white,
                          ),
                          child: Text(
                            gift.claimed
                                ? '✓ ${_tr('اتاخدت', 'أُخذت', 'Claimed')}'
                                : _tr('خدها', 'خذها', 'Accept'),
                          ),
                        ),
                      ],
                    ),
                  ),
                const PoolSectionTitle('👥 Send / Request'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    _tr(
                      'علّم على صحابك تحت، وبعدين اختار: ابعت عملات مجانية أو اطلب هدايا.',
                      'حدّد أصدقاءك أدناه، ثم اختر: أرسل عملات مجانية أو اطلب هدايا.',
                      'Tick your friends below, then choose: send free coins or request gifts.',
                    ),
                    style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                  ),
                ),
                for (final friend in _friends)
                  PoolGlassCard(
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: KivooTheme.violet,
                      value: _picked.contains(friend.uid),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _picked.add(friend.uid);
                        } else {
                          _picked.remove(friend.uid);
                        }
                      }),
                      title: Text(
                        friend.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _sendFreeCoins,
                          icon: const Icon(Icons.card_giftcard),
                          label: Text(
                            _tr('ابعت عملات مجانية', 'أرسل عملات مجانية', 'Send Free Coins'),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: KivooTheme.violet,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _requestGifts,
                          icon: const Icon(Icons.handshake_rounded),
                          label: Text(
                            _tr('اطلب هدايا', 'اطلب هدايا', 'Request Gifts'),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 20),
                  child: Text(
                    'Server validates every gift (it must exist and be '
                    'unclaimed); the grant itself is applied locally until '
                    'the server-side economy (Blaze).',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
    );
  }
}

/// Minimal friend row for the picker (the full shape lives in
/// pool_friends_screen.dart).
class PoolFriendInfoLite {
  const PoolFriendInfoLite({required this.uid, required this.name});

  factory PoolFriendInfoLite.fromJson(Map<String, dynamic> json) =>
      PoolFriendInfoLite(
        uid: json['uid']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Player',
      );

  final String uid;
  final String name;
}
