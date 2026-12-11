import 'package:flutter_bloc/flutter_bloc.dart';

import 'pool_social.dart';

/// The social collection (avatars, frames, chat packs, stickers) as
/// Cubit state — step 4 of the incremental Cubit adoption (2026-12-11).
///
/// Provided at the app root: the social screen, the profile
/// collections, and the settings chat pack display it.
/// [PoolSocialService] stays the persistence layer (same prefs keys,
/// same free defaults).
///
/// Freshness: equips/grants through this Cubit emit immediately.
/// Grants banked without a BuildContext (pass rewards through
/// PoolSocialGrants) land in prefs directly, so [load] re-reads and
/// display screens call it on entry.
class SocialState {
  const SocialState({
    this.loading = true,
    this.ownedAvatars = const <String>{'mega'},
    this.ownedFrames = const <String>{'none'},
    this.ownedChats = const <String>{'classic'},
    this.ownedStickers = const <String>{'faces'},
    this.equippedAvatarId = 'mega',
    this.equippedFrameId = 'none',
    this.equippedChatId = 'classic',
  });

  final bool loading;
  final Set<String> ownedAvatars;
  final Set<String> ownedFrames;
  final Set<String> ownedChats;
  final Set<String> ownedStickers;
  final String equippedAvatarId;
  final String equippedFrameId;
  final String equippedChatId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SocialState &&
          loading == other.loading &&
          equippedAvatarId == other.equippedAvatarId &&
          equippedFrameId == other.equippedFrameId &&
          equippedChatId == other.equippedChatId &&
          _sameSet(ownedAvatars, other.ownedAvatars) &&
          _sameSet(ownedFrames, other.ownedFrames) &&
          _sameSet(ownedChats, other.ownedChats) &&
          _sameSet(ownedStickers, other.ownedStickers);

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  @override
  int get hashCode => Object.hash(
    loading,
    equippedAvatarId,
    equippedFrameId,
    equippedChatId,
    Object.hashAllUnordered(ownedAvatars),
    Object.hashAllUnordered(ownedFrames),
    Object.hashAllUnordered(ownedChats),
    Object.hashAllUnordered(ownedStickers),
  );
}

class SocialCubit extends Cubit<SocialState> {
  SocialCubit(this._service) : super(const SocialState());

  final PoolSocialService _service;

  Future<void> load() async {
    final avatars = await _service.ownedAvatars();
    final frames = await _service.ownedFrames();
    final chats = await _service.ownedChats();
    final stickers = await _service.ownedStickers();
    final avatar = await _service.equippedAvatarId();
    final frame = await _service.equippedFrameId();
    final chat = await _service.equippedChatId();
    if (isClosed) return;
    emit(
      SocialState(
        loading: false,
        ownedAvatars: avatars,
        ownedFrames: frames,
        ownedChats: chats,
        ownedStickers: stickers,
        equippedAvatarId: avatar,
        equippedFrameId: frame,
        equippedChatId: chat,
      ),
    );
  }

  Future<void> equipAvatar(String id) async {
    await _service.equipAvatar(id);
    await load();
  }

  Future<void> equipFrame(String id) async {
    await _service.equipFrame(id);
    await load();
  }

  Future<void> equipChat(String id) async {
    await _service.equipChat(id);
    await load();
  }

  Future<void> grantAvatar(String id) async {
    await _service.grantAvatar(id);
    await load();
  }

  Future<void> grantFrame(String id) async {
    await _service.grantFrame(id);
    await load();
  }

  Future<void> grantChat(String id) async {
    await _service.grantChat(id);
    await load();
  }

  Future<void> grantStickers(String id) async {
    await _service.grantStickers(id);
    await load();
  }
}
