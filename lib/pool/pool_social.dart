import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pool_cues.dart';

/// Social collection (stage 2, LOCAL ONLY): avatars, avatar frames,
/// chat packs and stickers. All art is original Kivoo-style — portrait
/// avatars are drawn in code (gradient + initials + an accessory icon),
/// never emoji-only and never copied characters. No copied stickers
/// from any other game.
///
/// Prices are pool coins / cash. The equipped avatar + frame show in
/// the hub top bar and on the profile screen.
class PoolAvatar {
  const PoolAvatar({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.emoji,
    required this.gradient,
    required this.initials,
    this.accessory,
    this.priceCoins = 0,
    this.priceCash = 0,
  });

  final String id;
  final String nameEn;
  final String nameAr;

  /// Legacy emoji (kept for the sticker-style preview; the portrait
  /// avatar shown in the grid is [initials] + [accessory]).
  final String emoji;
  final List<Color> gradient;

  /// 2-letter portrait initials, drawn big on the gradient disc.
  final String initials;

  /// Accessory drawn over the portrait (crown, headphones, …) — an
  /// icon drawn in code, never an emoji.
  final IconData? accessory;
  final int priceCoins;
  final int priceCash;

  bool get isFree => priceCoins == 0 && priceCash == 0;
}

/// Original Kivoo avatar designs (portrait: gradient + initials +
/// accessory icon, drawn in code).
const List<PoolAvatar> kPoolAvatars = <PoolAvatar>[
  PoolAvatar(
    id: 'mega',
    nameEn: 'Mega',
    nameAr: 'ميجا',
    emoji: '😼',
    gradient: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
    initials: 'MG',
    accessory: Icons.auto_awesome,
  ),
  PoolAvatar(
    id: 'shark',
    nameEn: 'Shark',
    nameAr: 'قرش',
    emoji: '🦈',
    gradient: [Color(0xFF38BDF8), Color(0xFF0C4A6E)],
    initials: 'SH',
    accessory: Icons.waves,
    priceCoins: 2000,
  ),
  PoolAvatar(
    id: 'lion',
    nameEn: 'Lion',
    nameAr: 'أسد',
    emoji: '🦁',
    gradient: [Color(0xFFFB923C), Color(0xFF7C2D12)],
    initials: 'LI',
    accessory: Icons.emoji_events,
    priceCoins: 3000,
  ),
  PoolAvatar(
    id: 'panda',
    nameEn: 'Panda',
    nameAr: 'باندا',
    emoji: '🐼',
    gradient: [Color(0xFFE5E7EB), Color(0xFF4B5563)],
    initials: 'PA',
    accessory: Icons.eco,
    priceCoins: 2500,
  ),
  PoolAvatar(
    id: 'fox',
    nameEn: 'Fox',
    nameAr: 'ثعلب',
    emoji: '🦊',
    gradient: [Color(0xFFFBBF24), Color(0xFF92400E)],
    initials: 'FX',
    accessory: Icons.bolt,
    priceCoins: 3500,
  ),
  PoolAvatar(
    id: 'robot',
    nameEn: 'Robot',
    nameAr: 'روبوت',
    emoji: '🤖',
    gradient: [Color(0xFFA78BFA), Color(0xFF312E81)],
    initials: 'RB',
    accessory: Icons.memory,
    priceCoins: 4000,
  ),
  PoolAvatar(
    id: 'ghost',
    nameEn: 'Ghost',
    nameAr: 'شبح',
    emoji: '👻',
    gradient: [Color(0xFFC4B5FD), Color(0xFF6B21A8)],
    initials: 'GH',
    accessory: Icons.nightlight_round,
    priceCoins: 4500,
  ),
  PoolAvatar(
    id: 'king',
    nameEn: 'King',
    nameAr: 'ملك',
    emoji: '👑',
    gradient: [Color(0xFFFACC15), Color(0xFF78350F)],
    initials: 'KG',
    accessory: Icons.emoji_events,
    priceCoins: 8000,
  ),
  PoolAvatar(
    id: 'alien',
    nameEn: 'Alien',
    nameAr: 'فضائي',
    emoji: '👽',
    gradient: [Color(0xFF4ADE80), Color(0xFF14532D)],
    initials: 'AL',
    accessory: Icons.public,
    priceCoins: 5000,
  ),
  PoolAvatar(
    id: 'fire',
    nameEn: 'Fire',
    nameAr: 'نار',
    emoji: '🔥',
    gradient: [Color(0xFFF87171), Color(0xFF7F1D1D)],
    initials: 'FI',
    accessory: Icons.local_fire_department,
    priceCoins: 6000,
  ),
  PoolAvatar(
    id: 'diamond',
    nameEn: 'Diamond',
    nameAr: 'ماسة',
    emoji: '💎',
    gradient: [Color(0xFF7DD3FC), Color(0xFF1E3A8A)],
    initials: 'DM',
    accessory: Icons.diamond,
    priceCash: 30,
  ),
  PoolAvatar(
    id: 'neon',
    nameEn: 'Neon',
    nameAr: 'نيون',
    emoji: '🌈',
    gradient: [Color(0xFFE879F9), Color(0xFF4C1D95)],
    initials: 'NE',
    accessory: Icons.bolt,
    priceCash: 50,
  ),
  // --- Gap-close round: 12 more original portraits (12 -> 24) --------
  PoolAvatar(
    id: 'comet',
    nameEn: 'Comet',
    nameAr: 'شهاب',
    emoji: '☄️',
    gradient: [Color(0xFF818CF8), Color(0xFF1E1B4B)],
    initials: 'CO',
    accessory: Icons.star,
    priceCoins: 5000,
  ),
  PoolAvatar(
    id: 'pharaoh',
    nameEn: 'Pharaoh',
    nameAr: 'فرعون',
    emoji: '🏺',
    gradient: [Color(0xFFFDE047), Color(0xFF92400E)],
    initials: 'PH',
    accessory: Icons.emoji_events,
    priceCoins: 9000,
  ),
  PoolAvatar(
    id: 'ninja',
    nameEn: 'Ninja',
    nameAr: 'نينجا',
    emoji: '🥷',
    gradient: [Color(0xFF64748B), Color(0xFF0F172A)],
    initials: 'NJ',
    accessory: Icons.nightlight_round,
    priceCoins: 6000,
  ),
  PoolAvatar(
    id: 'pirate',
    nameEn: 'Pirate',
    nameAr: 'قرصان',
    emoji: '🏴‍☠️',
    gradient: [Color(0xFFF87171), Color(0xFF450A0A)],
    initials: 'PI',
    accessory: Icons.flag,
    priceCoins: 5500,
  ),
  PoolAvatar(
    id: 'astro',
    nameEn: 'Astronaut',
    nameAr: 'رائد فضاء',
    emoji: '🧑‍🚀',
    gradient: [Color(0xFFBAE6FD), Color(0xFF1E3A8A)],
    initials: 'AS',
    accessory: Icons.rocket_launch,
    priceCoins: 8000,
  ),
  PoolAvatar(
    id: 'samurai',
    nameEn: 'Samurai',
    nameAr: 'ساموراي',
    emoji: '⚔️',
    gradient: [Color(0xFFFCA5A5), Color(0xFF7F1D1D)],
    initials: 'SA',
    accessory: Icons.shield,
    priceCoins: 7500,
  ),
  PoolAvatar(
    id: 'wizard',
    nameEn: 'Wizard',
    nameAr: 'ساحر',
    emoji: '🧙',
    gradient: [Color(0xFFC4B5FD), Color(0xFF4C1D95)],
    initials: 'WZ',
    accessory: Icons.auto_fix_high,
    priceCoins: 7000,
  ),
  PoolAvatar(
    id: 'rockstar',
    nameEn: 'Rockstar',
    nameAr: 'روك',
    emoji: '🎸',
    gradient: [Color(0xFFF472B6), Color(0xFF831843)],
    initials: 'RS',
    accessory: Icons.music_note,
    priceCoins: 6500,
  ),
  PoolAvatar(
    id: 'captain',
    nameEn: 'Captain',
    nameAr: 'كابتن',
    emoji: '🧢',
    gradient: [Color(0xFF93C5FD), Color(0xFF1E3A8A)],
    initials: 'CA',
    accessory: Icons.star,
    priceCoins: 5000,
  ),
  PoolAvatar(
    id: 'blaze',
    nameEn: 'Blaze',
    nameAr: 'لهيب',
    emoji: '🔥',
    gradient: [Color(0xFFFB923C), Color(0xFF7C2D12)],
    initials: 'BL',
    accessory: Icons.local_fire_department,
    priceCoins: 6000,
  ),
  PoolAvatar(
    id: 'frosty',
    nameEn: 'Frosty',
    nameAr: 'ثلج',
    emoji: '⛄',
    gradient: [Color(0xFFE0F2FE), Color(0xFF0369A1)],
    initials: 'FR',
    accessory: Icons.ac_unit,
    priceCoins: 5500,
  ),
  PoolAvatar(
    id: 'queen',
    nameEn: 'Queen',
    nameAr: 'ملكة',
    emoji: '👸',
    gradient: [Color(0xFFF9A8D4), Color(0xFF831843)],
    initials: 'QN',
    accessory: Icons.diamond,
    priceCash: 40,
  ),
];

PoolAvatar poolAvatarById(String? id) {
  for (final a in kPoolAvatars) {
    if (a.id == id) return a;
  }
  return kPoolAvatars.first;
}

/// Avatar frames: coloured rings drawn around the avatar.
///
/// Frames with [requiresPass] unlock only with a premium Pool Pass —
/// they are never sold for coins / cash, and the pass worker grants
/// them through [PoolSocialGrants.grantFrame].
class PoolAvatarFrame {
  const PoolAvatarFrame({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.ring,
    required this.inner,
    this.priceCoins = 0,
    this.priceCash = 0,
    this.requiresPass = false,
  });

  final String id;
  final String nameEn;
  final String nameAr;
  final Color ring;
  final Color inner;
  final int priceCoins;
  final int priceCash;

  /// Pool Pass premium required (granted by the pass, never bought).
  final bool requiresPass;

  bool get isFree => priceCoins == 0 && priceCash == 0 && !requiresPass;
}

const List<PoolAvatarFrame> kPoolAvatarFrames = <PoolAvatarFrame>[
  PoolAvatarFrame(
    id: 'none',
    nameEn: 'None',
    nameAr: 'بدون',
    ring: Color(0x00000000),
    inner: Color(0x00000000),
  ),
  PoolAvatarFrame(
    id: 'gold',
    nameEn: 'Gold Ring',
    nameAr: 'ذهبي',
    ring: Color(0xFFFACC15),
    inner: Color(0xFFFEF3C7),
    priceCoins: 3000,
  ),
  PoolAvatarFrame(
    id: 'neon',
    nameEn: 'Neon Ring',
    nameAr: 'نيون',
    ring: Color(0xFFE879F9),
    inner: Color(0xFF8B5CF6),
    priceCoins: 4000,
  ),
  PoolAvatarFrame(
    id: 'fire',
    nameEn: 'Fire Ring',
    nameAr: 'ناري',
    ring: Color(0xFFEF4444),
    inner: Color(0xFFF97316),
    priceCoins: 5000,
  ),
  PoolAvatarFrame(
    id: 'ice',
    nameEn: 'Ice Ring',
    nameAr: 'ثلجي',
    ring: Color(0xFF38BDF8),
    inner: Color(0xFFDBEAFE),
    priceCoins: 5000,
  ),
  PoolAvatarFrame(
    id: 'royal',
    nameEn: 'Royal',
    nameAr: 'ملكي',
    ring: Color(0xFFA855F7),
    inner: Color(0xFFFACC15),
    priceCash: 25,
  ),
  // Pool Pass-gated frames: premium pass only, never sold.
  PoolAvatarFrame(
    id: 'pass_gold',
    nameEn: 'Pass Gold',
    nameAr: 'ذهبي الباس',
    ring: Color(0xFFFDE047),
    inner: Color(0xFFB45309),
    requiresPass: true,
  ),
  PoolAvatarFrame(
    id: 'pass_neon',
    nameEn: 'Pass Neon',
    nameAr: 'نيون الباس',
    ring: Color(0xFFE879F9),
    inner: Color(0xFF7C3AED),
    requiresPass: true,
  ),
];

PoolAvatarFrame poolFrameById(String? id) {
  for (final f in kPoolAvatarFrames) {
    if (f.id == id) return f;
  }
  return kPoolAvatarFrames.first;
}

/// A chat pack: a set of quick-chat phrases for (stage 3) matches.
/// Phrases are generic — nothing copied from another game.
class PoolChatPack {
  const PoolChatPack({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.phrases,
    this.priceCoins = 0,
    this.priceCash = 0,
  });

  final String id;
  final String nameEn;
  final String nameAr;
  final List<String> phrases;
  final int priceCoins;
  final int priceCash;

  bool get isFree => priceCoins == 0 && priceCash == 0;
}

const List<PoolChatPack> kPoolChatPacks = <PoolChatPack>[
  PoolChatPack(
    id: 'classic',
    nameEn: 'Classic',
    nameAr: 'كلاسيك',
    phrases: <String>[
      'Nice shot!',
      'Good luck!',
      'Well played!',
      'Good game!',
      'Your turn!',
      'Thanks!',
    ],
  ),
  PoolChatPack(
    id: 'taunt',
    nameEn: 'Taunt',
    nameAr: 'استفزاز',
    phrases: <String>[
      'In your face!',
      'Watch and learn',
      'No mercy',
      'Too easy!',
      'Is that all?',
      'Better luck next time!',
    ],
    priceCoins: 4000,
  ),
  PoolChatPack(
    id: 'kivoo',
    nameEn: 'Kivoo',
    nameAr: 'كيفو',
    phrases: <String>[
      'Mega vibes!',
      'Kivoo power!',
      'GG Mega!',
      'Neon Nights!',
      'Mega on fire!',
      'Kivoo forever!',
    ],
    priceCoins: 6000,
  ),
  PoolChatPack(
    id: 'sports',
    nameEn: 'Sports',
    nameAr: 'رياضة',
    phrases: <String>[
      'Great match!',
      'What a shot!',
      'So close!',
      'Unbelievable!',
      'Come on!',
      'You got this!',
    ],
    priceCoins: 5000,
  ),
  PoolChatPack(
    id: 'party',
    nameEn: 'Party',
    nameAr: 'احتفال',
    phrases: <String>[
      'Let’s celebrate!',
      'Party time!',
      'Woohoo!',
      'Amazing!',
      'Dance break!',
      'Cheers!',
    ],
    priceCoins: 5000,
  ),
  PoolChatPack(
    id: 'chill',
    nameEn: 'Chill',
    nameAr: 'روقان',
    phrases: <String>[
      'No rush',
      'Take your time',
      'All good',
      'Relax and play',
      'Nice try',
      'See you next game',
    ],
    priceCoins: 3000,
  ),
];

/// A sticker pack: emoji sets shown in (stage 3) match chat.
class PoolStickerPack {
  const PoolStickerPack({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.stickers,
    this.priceCoins = 0,
    this.priceCash = 0,
  });

  final String id;
  final String nameEn;
  final String nameAr;
  final List<String> stickers;
  final int priceCoins;
  final int priceCash;

  bool get isFree => priceCoins == 0 && priceCash == 0;
}

const List<PoolStickerPack> kPoolStickerPacks = <PoolStickerPack>[
  PoolStickerPack(
    id: 'faces',
    nameEn: 'Faces',
    nameAr: 'وجوه',
    stickers: <String>['😀', '😂', '😎', '😢', '😡', '🤯'],
  ),
  PoolStickerPack(
    id: 'pool',
    nameEn: 'Pool',
    nameAr: 'بلياردو',
    stickers: <String>['🎱', '🏆', '💪', '🎯', '🔥', '👑'],
    priceCoins: 3000,
  ),
  PoolStickerPack(
    id: 'party',
    nameEn: 'Party',
    nameAr: 'احتفال',
    stickers: <String>['🎉', '🥳', '🍾', '🎊', '✨', '💃'],
    priceCoins: 5000,
  ),
];

/// Ownership + equipped state for the whole social collection.
class PoolSocialService {
  static const _avatarsKey = 'pool_social_avatars';
  static const _framesKey = 'pool_social_frames';
  static const _chatsKey = 'pool_social_chats';
  static const _stickersKey = 'pool_social_stickers';
  static const _avatarKey = 'pool_social_avatar';
  static const _frameKey = 'pool_social_frame';
  static const _chatKey = 'pool_social_chat';

  Future<Set<String>> _owned(String key, String freeId) async {
    final prefs = await SharedPreferences.getInstance();
    final owned = prefs.getStringList(key)?.toSet() ?? <String>{};
    owned.add(freeId);
    return owned;
  }

  Future<void> _grant(String key, String id) async {
    final prefs = await SharedPreferences.getInstance();
    final owned = prefs.getStringList(key)?.toSet() ?? <String>{};
    owned.add(id);
    await prefs.setStringList(key, owned.toList());
  }

  Future<Set<String>> ownedAvatars() => _owned(_avatarsKey, 'mega');
  Future<Set<String>> ownedFrames() => _owned(_framesKey, 'none');
  Future<Set<String>> ownedChats() => _owned(_chatsKey, 'classic');
  Future<Set<String>> ownedStickers() => _owned(_stickersKey, 'faces');

  Future<void> grantAvatar(String id) => _grant(_avatarsKey, id);
  Future<void> grantFrame(String id) => _grant(_framesKey, id);
  Future<void> grantChat(String id) => _grant(_chatsKey, id);
  Future<void> grantStickers(String id) => _grant(_stickersKey, id);

  Future<String> equippedAvatarId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_avatarKey) ?? 'mega';
  }

  Future<String> equippedFrameId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_frameKey) ?? 'none';
  }

  Future<String> equippedChatId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_chatKey) ?? 'classic';
  }

  Future<void> equipAvatar(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_avatarKey, id);
  }

  Future<void> equipFrame(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_frameKey, id);
  }

  Future<void> equipChat(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_chatKey, id);
  }
}

/// Static grant APIs other workers call to award social items
/// (Pool Pass rewards, boxes, missions). Grant = mark owned;
/// idempotent — granting twice is a no-op, and granting an unknown id
/// is a harmless no-op too (the pass worker never has to pre-check).
class PoolSocialGrants {
  static Future<void> grantAvatar(String id) async {
    if (kPoolAvatars.any((a) => a.id == id)) {
      await PoolSocialService().grantAvatar(id);
    }
  }

  static Future<void> grantChatPack(String id) async {
    if (kPoolChatPacks.any((p) => p.id == id)) {
      await PoolSocialService().grantChat(id);
    }
  }

  static Future<void> grantFrame(String id) async {
    if (kPoolAvatarFrames.any((f) => f.id == id)) {
      await PoolSocialService().grantFrame(id);
    }
  }
}

/// One completed collection set — a "ring".
///
/// A ring is earned when a whole cue category (Standard / Victory /
/// Surprise / Country) is fully owned OR a whole social set (Avatars /
/// Avatar Frames / Chat Packs / Stickers) is fully owned. The starter
/// items count as owned (maple cue, Mega avatar, no frame, Classic
/// chat, Faces stickers). Categories grew with the catalog (41 cues:
/// Standard 8, Victory 19, Surprise 5, Country 9), so a ring now needs
/// the whole grown category — e.g. all 8 Standard cues.
class PoolCollectionRing {
  const PoolCollectionRing({
    required this.id,
    required this.labelEn,
    required this.labelAr,
  });

  final String id;
  final String labelEn;
  final String labelAr;
}

/// Collection completion math (pure) + the once-only "newly completed"
/// tracking behind the "Collection missions unlocked! 🎉" toast.
///
/// Set ids: `cue_standard`, `cue_victory`, `cue_surprise`,
/// `cue_country`, `social_avatars`, `social_frames`, `social_chats`,
/// `social_stickers`.
class PoolCollectionCompletion {
  static const _seenKey = 'pool_collection_rings_seen';

  /// All rings, in display order.
  static const List<PoolCollectionRing> allRings = <PoolCollectionRing>[
    PoolCollectionRing(
      id: 'cue_standard',
      labelEn: 'Standard Cues',
      labelAr: 'عصيان عادية',
    ),
    PoolCollectionRing(
      id: 'cue_victory',
      labelEn: 'Victory Cues',
      labelAr: 'عصيان النصر',
    ),
    PoolCollectionRing(
      id: 'cue_surprise',
      labelEn: 'Surprise Cues',
      labelAr: 'عصيان المفاجأة',
    ),
    PoolCollectionRing(
      id: 'cue_country',
      labelEn: 'Country Cues',
      labelAr: 'عصيان البلاد',
    ),
    PoolCollectionRing(
      id: 'social_avatars',
      labelEn: 'Avatars',
      labelAr: 'أفاتار',
    ),
    PoolCollectionRing(
      id: 'social_frames',
      labelEn: 'Avatar Frames',
      labelAr: 'إطارات الأفاتار',
    ),
    PoolCollectionRing(
      id: 'social_chats',
      labelEn: 'Chat Packs',
      labelAr: 'حزم الشات',
    ),
    PoolCollectionRing(
      id: 'social_stickers',
      labelEn: 'Stickers',
      labelAr: 'ستيكرز',
    ),
  ];

  /// Rings currently completed for the given owned sets.
  static List<PoolCollectionRing> completedRings({
    required Set<String> ownedCues,
    required Set<String> ownedAvatars,
    required Set<String> ownedFrames,
    required Set<String> ownedChats,
    required Set<String> ownedStickers,
  }) {
    bool cueCategoryDone(PoolCueCategory category) =>
        PoolCueOwnership.byCategory(category)
            .every((c) => ownedCues.contains(c.id));
    bool socialDone<T>(List<T> all, Set<String> owned, String Function(T) id) =>
        all.every((item) => owned.contains(id(item)));
    final done = <String>{
      if (cueCategoryDone(PoolCueCategory.standard)) 'cue_standard',
      if (cueCategoryDone(PoolCueCategory.victory)) 'cue_victory',
      if (cueCategoryDone(PoolCueCategory.surprise)) 'cue_surprise',
      if (cueCategoryDone(PoolCueCategory.country)) 'cue_country',
      if (socialDone(kPoolAvatars, ownedAvatars, (a) => a.id))
        'social_avatars',
      if (socialDone(kPoolAvatarFrames, ownedFrames, (f) => f.id))
        'social_frames',
      if (socialDone(kPoolChatPacks, ownedChats, (p) => p.id))
        'social_chats',
      if (socialDone(kPoolStickerPacks, ownedStickers, (p) => p.id))
        'social_stickers',
    };
    return allRings.where((r) => done.contains(r.id)).toList();
  }

  /// Global Collection Power — Kivoo's formula (documented here):
  /// sum over owned cues of (Force + Aim + Spin + Time) + 10 points
  /// per owned social item (avatar, frame, chat pack, sticker pack —
  /// free starter items count as owned).
  static int collectionPower({
    required Set<String> ownedCues,
    required Set<String> ownedAvatars,
    required Set<String> ownedFrames,
    required Set<String> ownedChats,
    required Set<String> ownedStickers,
  }) {
    var power = 0;
    for (final cue in kPoolCues) {
      if (ownedCues.contains(cue.id)) {
        power += cue.force + cue.aim + cue.spin + cue.time;
      }
    }
    final socialCount = ownedAvatars.length +
        ownedFrames.length +
        ownedChats.length +
        ownedStickers.length;
    return power + socialCount * 10;
  }

  /// Rings completed since the last call: compares the currently
  /// completed sets against the stored "already celebrated" set, stores
  /// the new ones, and returns them — so the toast fires exactly once
  /// per newly completed set.
  static Future<List<PoolCollectionRing>> newlyCompletedRings({
    required Set<String> ownedCues,
    required Set<String> ownedAvatars,
    required Set<String> ownedFrames,
    required Set<String> ownedChats,
    required Set<String> ownedStickers,
  }) async {
    final completed = completedRings(
      ownedCues: ownedCues,
      ownedAvatars: ownedAvatars,
      ownedFrames: ownedFrames,
      ownedChats: ownedChats,
      ownedStickers: ownedStickers,
    );
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getStringList(_seenKey)?.toSet() ?? <String>{};
    final fresh = completed.where((r) => !seen.contains(r.id)).toList();
    if (fresh.isNotEmpty) {
      seen.addAll(fresh.map((r) => r.id));
      await prefs.setStringList(_seenKey, seen.toList());
    }
    return fresh;
  }
}
