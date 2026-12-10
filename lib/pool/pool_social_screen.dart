import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_cues.dart';
import 'pool_pass.dart';
import 'pool_settings.dart';
import 'pool_social.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';

/// The social collection screen: tabs Avatars / Avatar Frames / Chat
/// Packs / Stickers. Buy with pool coins/cash, equip to show in the hub
/// and on the profile. All art is original Kivoo-style, drawn in code.
class PoolSocialScreen extends StatefulWidget {
  const PoolSocialScreen({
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
  State<PoolSocialScreen> createState() => _PoolSocialScreenState();
}

enum _SocialTab { avatars, frames, chats, stickers }

class _PoolSocialScreenState extends State<PoolSocialScreen> {
  final _wallet = PoolWalletService();
  final _social = PoolSocialService();
  final _cues = PoolCueOwnership();
  final _pass = PoolPassService();
  final _settings = PoolSettingsService();
  _SocialTab _tab = _SocialTab.avatars;
  Set<String> _ownedAvatars = <String>{'mega'};
  Set<String> _ownedFrames = <String>{'none'};
  Set<String> _ownedChats = <String>{'classic'};
  Set<String> _ownedStickers = <String>{'faces'};
  String _avatar = 'mega';
  String _frame = 'none';
  String _chat = 'classic';
  int _coins = 0;
  int _cash = 0;
  bool _premium = false;
  bool _loading = true;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ownedAvatars = await _social.ownedAvatars();
    final ownedFrames = await _social.ownedFrames();
    final ownedChats = await _social.ownedChats();
    final ownedStickers = await _social.ownedStickers();
    final avatar = await _social.equippedAvatarId();
    final frame = await _social.equippedFrameId();
    final chat = await _social.equippedChatId();
    final coins = await _wallet.coins();
    final cash = await _wallet.cash();
    final premium = await _pass.hasPremium();
    if (!mounted) return;
    setState(() {
      _ownedAvatars = ownedAvatars;
      _ownedFrames = ownedFrames;
      _ownedChats = ownedChats;
      _ownedStickers = ownedStickers;
      _avatar = avatar;
      _frame = frame;
      _chat = chat;
      _coins = coins;
      _cash = cash;
      _premium = premium;
      _loading = false;
    });
  }

  Future<bool> _pay(int priceCoins, int priceCash) async {
    if (priceCash > 0) {
      if (_cash < priceCash) {
        AppBanner.show(
          context,
          _tr('معاكش كاش كفاية', 'ليس لديك كاش كافٍ', 'Not enough cash'),
          type: AppBannerType.error,
        );
        return false;
      }
      return _wallet.spendCash(priceCash);
    }
    if (priceCoins > 0) {
      if (_coins < priceCoins) {
        AppBanner.show(
          context,
          _tr('معاكش كوينز كفاية', 'ليس لديك عملات كافية', 'Not enough coins'),
          type: AppBannerType.error,
        );
        return false;
      }
      return _wallet.spendCoins(priceCoins);
    }
    return true;
  }

  void _bought(String what) {
    AppBanner.show(
      context,
      _tr('اشتريت $what 🎉', 'اشتريت $what 🎉', 'Bought $what 🎉'),
      type: AppBannerType.success,
    );
  }

  void _equipped(String what) {
    AppBanner.show(
      context,
      _tr('جهّزت $what', 'جهّزت $what', 'Equipped $what'),
      type: AppBannerType.success,
    );
  }

  /// Celebrates any collection set completed by the latest grant —
  /// once per set (the helper persists the celebrated ids). Called
  /// after every buy/equip so a set completed by a grant from another
  /// screen (pass / box) still gets its one toast here.
  Future<void> _maybeCollectionToast() async {
    final fresh = await PoolCollectionCompletion.newlyCompletedRings(
      ownedCues: await _cues.ownedIds(),
      ownedAvatars: await _social.ownedAvatars(),
      ownedFrames: await _social.ownedFrames(),
      ownedChats: await _social.ownedChats(),
      ownedStickers: await _social.ownedStickers(),
    );
    if (fresh.isEmpty || !mounted) return;
    final label = widget.currentLanguage == 'English'
        ? fresh.first.labelEn
        : fresh.first.labelAr;
    AppBanner.show(
      context,
      'Collection missions unlocked! 🎉 ($label)',
      type: AppBannerType.success,
    );
  }

  /// Chat Order editor for the equipped chat pack. The Settings round
  /// already built this editor (same storage, same pack) — this button
  /// opens the same reorder sheet from the Social screen, so the
  /// player never has to leave the collection to reorder phrases.
  Future<void> _onChatOrder() async {
    SoundManager.playClick();
    final pack = kPoolChatPacks.firstWhere(
      (p) => p.id == _chat,
      orElse: () => kPoolChatPacks.first,
    );
    var order = await _settings.chatOrderForPack(pack.id, pack.phrases);
    if (!mounted) return;
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final packName =
        widget.currentLanguage == 'English' ? pack.nameEn : pack.nameAr;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.8,
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: StatefulBuilder(
            builder: (context, setSheetState) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _tr(
                    'ترتيب الشات — $packName',
                    'ترتيب الشات — $packName',
                    'Chat order — $packName',
                  ),
                  style: TextStyle(
                    color: ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _tr(
                    'اسحب الجمل عشان ترتّبها — الترتيب ده هو اللي هيظهر في الشات في الماتشات الأونلاين.',
                    'اسحب الجمل لترتيبها — هذا الترتيب هو الذي سيظهر في الشات في المباريات أونلاين.',
                    'Drag phrases to reorder them — this order is what shows in match chat online.',
                  ),
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    itemCount: order.length,
                    onReorder: (oldIndex, newIndex) async {
                      setSheetState(() {
                        if (newIndex > oldIndex) newIndex -= 1;
                        final item = order.removeAt(oldIndex);
                        order.insert(newIndex, item);
                      });
                      await _settings.setChatOrderForPack(pack.id, order);
                    },
                    itemBuilder: (context, index) => Material(
                      key: ValueKey<String>(order[index]),
                      color: Colors.transparent,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '“${order[index]}”',
                                style: TextStyle(color: ink, fontSize: 14),
                              ),
                            ),
                            Icon(
                              Icons.drag_handle_rounded,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _priceLabel(int priceCoins, int priceCash) {
    if (priceCash > 0) return '$priceCash 💎';
    if (priceCoins > 0) return '$priceCoins 🪙';
    return _tr('مجاني', 'مجاني', 'Free');
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _tr('سوشيال', 'سوشيال', 'Social'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: PoolPill(dark: dark, icon: '🪙', text: '$_coins'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: PoolPill(
                dark: dark,
                icon: '💎',
                text: '$_cash',
                color: const Color(0xFF38BDF8),
              ),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        for (final tab in _SocialTab.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _TabChip(
                              dark: dark,
                              label: _socialTabLabel(tab),
                              selected: _tab == tab,
                              onTap: () {
                                SoundManager.playClick();
                                setState(() => _tab = tab);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _tabBody(dark),
                  ),
                ],
              ),
      ),
    );
  }

  String _socialTabLabel(_SocialTab tab) {
    switch (tab) {
      case _SocialTab.avatars:
        return _tr('أفاتار', 'أفاتار', 'Avatars');
      case _SocialTab.frames:
        return _tr('إطارات', 'إطارات', 'Avatar Frames');
      case _SocialTab.chats:
        return _tr('شات', 'شات', 'Chat Packs');
      case _SocialTab.stickers:
        return _tr('ستيكرز', 'ستيكرز', 'Stickers');
    }
  }

  Widget _tabBody(bool dark) {
    switch (_tab) {
      case _SocialTab.avatars:
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.82,
          ),
          itemCount: kPoolAvatars.length,
          itemBuilder: (context, i) {
            final a = kPoolAvatars[i];
            final owned = _ownedAvatars.contains(a.id);
            final equipped = _avatar == a.id;
            return _ItemCard(
              dark: dark,
              equipped: equipped,
              onTap: () async {
                SoundManager.playClick();
                if (!owned) {
                  if (!await _pay(a.priceCoins, a.priceCash)) return;
                  await _social.grantAvatar(a.id);
                  _bought(a.nameEn);
                }
                await _social.equipAvatar(a.id);
                _equipped(a.nameEn);
                await _load();
                await _maybeCollectionToast();
              },
              label: widget.currentLanguage == 'English' ? a.nameEn : a.nameAr,
              actionLabel: equipped
                  ? _tr('مجهّز', 'مجهّز', 'Equipped')
                  : owned
                      ? _tr('جهّز', 'جهّز', 'Equip')
                      : _priceLabel(a.priceCoins, a.priceCash),
              child: PoolPortraitAvatar(
                initials: a.initials,
                gradient: a.gradient,
                accessory: a.accessory,
                size: 56,
              ),
            );
          },
        );
      case _SocialTab.frames:
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.82,
          ),
          itemCount: kPoolAvatarFrames.length,
          itemBuilder: (context, i) {
            final f = kPoolAvatarFrames[i];
            final owned = _ownedFrames.contains(f.id);
            final equipped = _frame == f.id;
            final avatar = poolAvatarById(_avatar);
            // Pass-gated frames: premium pass only, never sold.
            final passLocked = f.requiresPass && !_premium;
            final passUnclaimed = f.requiresPass && _premium && !owned;
            return _ItemCard(
              dark: dark,
              equipped: equipped,
              onTap: () async {
                SoundManager.playClick();
                if (passLocked) {
                  AppBanner.show(
                    context,
                    _tr(
                      'الإطار ده للـ KIVOO PASS المميز 👑',
                      'هذا الإطار للـ KIVOO PASS المميز 👑',
                      'This frame needs the premium KIVOO PASS 👑',
                    ),
                    type: AppBannerType.info,
                  );
                  return;
                }
                if (passUnclaimed) {
                  AppBanner.show(
                    context,
                    _tr(
                      'افتح الإطار ده من جوايز الـ KIVOO PASS 🎁',
                      'افتح هذا الإطار من جوائز الـ KIVOO PASS 🎁',
                      'Unlock this frame from the KIVOO PASS rewards 🎁',
                    ),
                    type: AppBannerType.info,
                  );
                  return;
                }
                if (!owned) {
                  if (!await _pay(f.priceCoins, f.priceCash)) return;
                  await _social.grantFrame(f.id);
                  _bought(f.nameEn);
                }
                await _social.equipFrame(f.id);
                _equipped(f.nameEn);
                await _load();
                await _maybeCollectionToast();
              },
              label: widget.currentLanguage == 'English' ? f.nameEn : f.nameAr,
              actionLabel: equipped
                  ? _tr('مجهّز', 'مجهّز', 'Equipped')
                  : passLocked
                      ? _tr('👑 KIVOO PASS', '👑 KIVOO PASS', '👑 KIVOO PASS')
                      : passUnclaimed
                          ? _tr('من الباس', 'من الباس', 'From Pass')
                          : owned
                              ? _tr('جهّز', 'جهّز', 'Equip')
                              : _priceLabel(f.priceCoins, f.priceCash),
              child: PoolPortraitAvatar(
                initials: avatar.initials,
                gradient: avatar.gradient,
                accessory: avatar.accessory,
                size: 56,
                ring: f.ring == Colors.transparent ? null : f.ring,
                inner: f.inner == Colors.transparent ? null : f.inner,
              ),
            );
          },
        );
      case _SocialTab.chats:
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _onChatOrder,
                  icon: const Icon(Icons.reorder_rounded, size: 18),
                  label: Text(
                    _tr('ترتيب الشات', 'ترتيب الشات', 'Chat Order'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: KivooTheme.ink(dark),
                    side: BorderSide(
                      color:
                          KivooTheme.accent(dark).withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: kPoolChatPacks.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  final p = kPoolChatPacks[i];
                  final owned = _ownedChats.contains(p.id);
                  final equipped = _chat == p.id;
                  return _PackCard(
                    dark: dark,
                    title: widget.currentLanguage == 'English'
                        ? p.nameEn
                        : p.nameAr,
                    lines: p.phrases,
                    equipped: equipped,
                    actionLabel: equipped
                        ? _tr('مجهّز', 'مجهّز', 'Equipped')
                        : owned
                            ? _tr('جهّز', 'جهّز', 'Equip')
                            : _priceLabel(p.priceCoins, p.priceCash),
                    onTap: () async {
                      SoundManager.playClick();
                      if (!owned) {
                        if (!await _pay(p.priceCoins, p.priceCash)) return;
                        await _social.grantChat(p.id);
                        _bought(p.nameEn);
                      }
                      await _social.equipChat(p.id);
                      _equipped(p.nameEn);
                      await _load();
                      await _maybeCollectionToast();
                    },
                  );
                },
              ),
            ),
          ],
        );
      case _SocialTab.stickers:
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          itemCount: kPoolStickerPacks.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, i) {
            final p = kPoolStickerPacks[i];
            final owned = _ownedStickers.contains(p.id);
            return _PackCard(
              dark: dark,
              title: widget.currentLanguage == 'English' ? p.nameEn : p.nameAr,
              lines: <String>[p.stickers.join('  ')],
              equipped: false,
              actionLabel: owned
                  ? _tr('عندك', 'لديك', 'Owned')
                  : _priceLabel(p.priceCoins, p.priceCash),
              onTap: () async {
                SoundManager.playClick();
                if (owned) return;
                if (!await _pay(p.priceCoins, p.priceCash)) return;
                await _social.grantStickers(p.id);
                _bought(p.nameEn);
                await _load();
                await _maybeCollectionToast();
              },
            );
          },
        );
    }
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.dark,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final bool dark;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = KivooTheme.accent(dark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.2)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? accent
                  : (dark
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.black.withValues(alpha: 0.08)),
              width: selected ? 2 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? accent : KivooTheme.ink(dark),
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.dark,
    required this.equipped,
    required this.onTap,
    required this.label,
    required this.actionLabel,
    required this.child,
  });

  final bool dark;
  final bool equipped;
  final VoidCallback onTap;
  final String label;
  final String actionLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: equipped
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
              width: equipped ? 2.5 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              child,
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: KivooTheme.ink(dark),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                actionLabel,
                style: TextStyle(
                  color: equipped
                      ? KivooTheme.goldCoin
                      : KivooTheme.mutedFor(dark),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({
    required this.dark,
    required this.title,
    required this.lines,
    required this.equipped,
    required this.actionLabel,
    required this.onTap,
  });

  final bool dark;
  final String title;
  final List<String> lines;
  final bool equipped;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: equipped
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
              width: equipped ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: KivooTheme.ink(dark),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: equipped
                          ? KivooTheme.goldCoin
                          : KivooTheme.accent(dark).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      actionLabel,
                      style: TextStyle(
                        color: equipped
                            ? const Color(0xFF201600)
                            : KivooTheme.ink(dark),
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '“$line”',
                    style: TextStyle(
                      color: KivooTheme.mutedFor(dark),
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
