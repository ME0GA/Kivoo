import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Social collection (stage 2, LOCAL ONLY): avatars, avatar frames,
/// chat packs and stickers. All art is original Kivoo-style — gradient
/// discs + emoji, drawn in code. No copied characters or stickers from
/// any other game.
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
    this.priceCoins = 0,
    this.priceCash = 0,
  });

  final String id;
  final String nameEn;
  final String nameAr;
  final String emoji;
  final List<Color> gradient;
  final int priceCoins;
  final int priceCash;

  bool get isFree => priceCoins == 0 && priceCash == 0;
}

/// Original Kivoo avatar designs (emoji + gradient, drawn in code).
const List<PoolAvatar> kPoolAvatars = <PoolAvatar>[
  PoolAvatar(
    id: 'mega',
    nameEn: 'Mega',
    nameAr: 'ميجا',
    emoji: '😼',
    gradient: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
  ),
  PoolAvatar(
    id: 'shark',
    nameEn: 'Shark',
    nameAr: 'قرش',
    emoji: '🦈',
    gradient: [Color(0xFF38BDF8), Color(0xFF0C4A6E)],
    priceCoins: 2000,
  ),
  PoolAvatar(
    id: 'lion',
    nameEn: 'Lion',
    nameAr: 'أسد',
    emoji: '🦁',
    gradient: [Color(0xFFFB923C), Color(0xFF7C2D12)],
    priceCoins: 3000,
  ),
  PoolAvatar(
    id: 'panda',
    nameEn: 'Panda',
    nameAr: 'باندا',
    emoji: '🐼',
    gradient: [Color(0xFFE5E7EB), Color(0xFF4B5563)],
    priceCoins: 2500,
  ),
  PoolAvatar(
    id: 'fox',
    nameEn: 'Fox',
    nameAr: 'ثعلب',
    emoji: '🦊',
    gradient: [Color(0xFFFBBF24), Color(0xFF92400E)],
    priceCoins: 3500,
  ),
  PoolAvatar(
    id: 'robot',
    nameEn: 'Robot',
    nameAr: 'روبوت',
    emoji: '🤖',
    gradient: [Color(0xFFA78BFA), Color(0xFF312E81)],
    priceCoins: 4000,
  ),
  PoolAvatar(
    id: 'ghost',
    nameEn: 'Ghost',
    nameAr: 'شبح',
    emoji: '👻',
    gradient: [Color(0xFFC4B5FD), Color(0xFF6B21A8)],
    priceCoins: 4500,
  ),
  PoolAvatar(
    id: 'king',
    nameEn: 'King',
    nameAr: 'ملك',
    emoji: '👑',
    gradient: [Color(0xFFFACC15), Color(0xFF78350F)],
    priceCoins: 8000,
  ),
  PoolAvatar(
    id: 'alien',
    nameEn: 'Alien',
    nameAr: 'فضائي',
    emoji: '👽',
    gradient: [Color(0xFF4ADE80), Color(0xFF14532D)],
    priceCoins: 5000,
  ),
  PoolAvatar(
    id: 'fire',
    nameEn: 'Fire',
    nameAr: 'نار',
    emoji: '🔥',
    gradient: [Color(0xFFF87171), Color(0xFF7F1D1D)],
    priceCoins: 6000,
  ),
  PoolAvatar(
    id: 'diamond',
    nameEn: 'Diamond',
    nameAr: 'ماسة',
    emoji: '💎',
    gradient: [Color(0xFF7DD3FC), Color(0xFF1E3A8A)],
    priceCash: 30,
  ),
  PoolAvatar(
    id: 'neon',
    nameEn: 'Neon',
    nameAr: 'نيون',
    emoji: '🌈',
    gradient: [Color(0xFFE879F9), Color(0xFF4C1D95)],
    priceCash: 50,
  ),
];

PoolAvatar poolAvatarById(String? id) {
  for (final a in kPoolAvatars) {
    if (a.id == id) return a;
  }
  return kPoolAvatars.first;
}

/// Avatar frames: coloured rings drawn around the avatar.
class PoolAvatarFrame {
  const PoolAvatarFrame({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.ring,
    required this.inner,
    this.priceCoins = 0,
    this.priceCash = 0,
  });

  final String id;
  final String nameEn;
  final String nameAr;
  final Color ring;
  final Color inner;
  final int priceCoins;
  final int priceCash;

  bool get isFree => priceCoins == 0 && priceCash == 0;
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
    ],
    priceCoins: 6000,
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
