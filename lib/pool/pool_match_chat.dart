import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_settings.dart';
import 'pool_social.dart';

/// In-match chat (audit item 12) + local cheering counters (item 13).
///
/// The chat sheet shows quick-chat phrases from the player's OWNED
/// chat packs (in the Settings chat order). The backend is an
/// interface: local vs-AI matches use [LocalChatBackend] (the AI
/// replies from its phrases after a short delay); the online worker
/// implements the same interface against the socket in stage 3 — the
/// screens never depend on a concrete backend.

/// One chat line in a match.
class PoolChatMessage {
  const PoolChatMessage({
    required this.text,
    required this.fromMe,
    required this.at,
  });

  final String text;
  final bool fromMe;
  final DateTime at;
}

/// A match chat backend: send a phrase, receive the opponent's.
/// [messages] is the whole history so far (for the sheet's initial
/// build); [incoming] streams every new line as it arrives.
abstract class PoolChatBackend {
  List<PoolChatMessage> get messages;
  Stream<PoolChatMessage> get incoming;
  void send(String phrase);
  void dispose();
}

/// Local backend: the AI answers from its own generic phrases after
/// [replyDelay]. [aiReplies] off = no replies (used by the online
/// screen until the live backend lands — the player's own lines still
/// show, but nothing fake answers them).
class LocalChatBackend implements PoolChatBackend {
  LocalChatBackend({
    this.replyDelay = const Duration(milliseconds: 1500),
    this.aiReplies = true,
    math.Random? random,
  }) : _random = random ?? math.Random();

  final Duration replyDelay;
  final bool aiReplies;
  final math.Random _random;

  final List<PoolChatMessage> _messages = <PoolChatMessage>[];
  final StreamController<PoolChatMessage> _controller =
      StreamController<PoolChatMessage>.broadcast();
  Timer? _replyTimer;

  /// Generic AI replies — original Kivoo phrases, nothing copied.
  static const List<String> kAiReplies = <String>[
    'Nice shot!',
    'Good luck!',
    'Well played!',
    'Haha, good one!',
    'Your turn — show me!',
    'GG!',
    'Ooh, close!',
    'Mega vibes!',
  ];

  @override
  List<PoolChatMessage> get messages => List.unmodifiable(_messages);

  @override
  Stream<PoolChatMessage> get incoming => _controller.stream;

  @override
  void send(String phrase) {
    final trimmed = phrase.trim();
    if (trimmed.isEmpty) return;
    final mine = PoolChatMessage(
      text: trimmed,
      fromMe: true,
      at: DateTime.now(),
    );
    _messages.add(mine);
    if (!_controller.isClosed) _controller.add(mine);
    if (!aiReplies) return;
    _replyTimer?.cancel();
    _replyTimer = Timer(replyDelay, () {
      if (_controller.isClosed) return;
      final reply = PoolChatMessage(
        text: kAiReplies[_random.nextInt(kAiReplies.length)],
        fromMe: false,
        at: DateTime.now(),
      );
      _messages.add(reply);
      _controller.add(reply);
    });
  }

  @override
  void dispose() {
    _replyTimer?.cancel();
    _controller.close();
  }
}

/// Local-only cheer counters (audit item 13).
///
/// Cheering's real counters live in [PoolCheering] (online worker,
/// stage 3). Until it lands, cheers in local matches are counted here
/// in SharedPreferences — a tiny local store, NOT a second cheering
/// system: when PoolCheering exists, the screens switch to it and this
/// store is only the local-match fallback.
class PoolLocalCheers {
  static const _sentKey = 'pool_cheers_sent_local';
  static const _receivedKey = 'pool_cheers_received_local';

  /// Cheers the player has sent (to the AI, in local matches).
  static Future<int> sentCount() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_sentKey) ?? 0;
  }

  /// Cheers the player has received (AI cheer-backs).
  static Future<int> receivedCount() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_receivedKey) ?? 0;
  }

  /// Send one cheer. The AI cheers back about two times in three.
  /// Returns the new sent total and whether the AI cheered back.
  static Future<({int sent, bool cheeredBack})> sendCheer({
    math.Random? random,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final sent = (prefs.getInt(_sentKey) ?? 0) + 1;
    await prefs.setInt(_sentKey, sent);
    final cheeredBack = (random ?? math.Random()).nextInt(3) != 0;
    if (cheeredBack) {
      final received = (prefs.getInt(_receivedKey) ?? 0) + 1;
      await prefs.setInt(_receivedKey, received);
    }
    return (sent: sent, cheeredBack: cheeredBack);
  }
}

/// The in-match chat sheet: message history on top, the player's owned
/// chat packs below (each pack a section, phrases in the Settings chat
/// order). Tapping a phrase sends it. When [note] is set (online
/// screen, stage 3 not live yet) it is shown under the title.
Future<void> showPoolChatSheet(
  BuildContext context, {
  required PoolChatBackend backend,
  required String language,
  required String myName,
  required String opponentName,
  String? note,
}) async {
  SoundManager.playClick();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => _PoolChatSheet(
      backend: backend,
      language: language,
      myName: myName,
      opponentName: opponentName,
      note: note,
    ),
  );
}

class _PoolChatSheet extends StatefulWidget {
  const _PoolChatSheet({
    required this.backend,
    required this.language,
    required this.myName,
    required this.opponentName,
    this.note,
  });

  final PoolChatBackend backend;
  final String language;
  final String myName;
  final String opponentName;
  final String? note;

  @override
  State<_PoolChatSheet> createState() => _PoolChatSheetState();
}

class _PoolChatSheetState extends State<_PoolChatSheet> {
  late List<PoolChatMessage> _messages;
  StreamSubscription<PoolChatMessage>? _sub;

  /// Owned packs with their phrases in Settings order.
  List<({PoolChatPack pack, List<String> phrases})> _packs = const [];

  @override
  void initState() {
    super.initState();
    _messages = widget.backend.messages;
    _sub = widget.backend.incoming.listen((m) {
      if (mounted) setState(() => _messages = widget.backend.messages);
    });
    _loadPacks();
  }

  Future<void> _loadPacks() async {
    try {
      final social = PoolSocialService();
      final settings = PoolSettingsService();
      final owned = await social.ownedChats();
      final packs = <({PoolChatPack pack, List<String> phrases})>[];
      for (final pack in kPoolChatPacks) {
        if (!owned.contains(pack.id)) continue;
        final ordered = await settings.chatOrderForPack(
          pack.id,
          pack.phrases,
        );
        packs.add((pack: pack, phrases: ordered));
      }
      if (mounted) setState(() => _packs = packs);
    } catch (_) {
      // Chat packs are a nice-to-have: a load failure still leaves the
      // history visible, just without phrase chips.
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String _tr(String eg, String sa, String en) =>
      widget.language == 'English'
          ? en
          : widget.language == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      decoration: const BoxDecoration(
        color: Color(0xFF14102A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        // Max-sized (bounded by the container's maxHeight) so the
        // Flexible history + pack lists get real space.
        children: [
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.chat_bubble_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _tr('شات الماتش', 'شات الماتش', 'Match chat'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          if (widget.note != null) ...[
            const SizedBox(height: 4),
            Text(
              widget.note!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Flexible(
            child: _messages.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      _tr(
                        'مفيش رسايل لسه — ابعت أول واحدة من تحت 👇',
                        'لا رسائل بعد — أرسل الأولى من الأسفل 👇',
                        'No messages yet — send the first one below 👇',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 13,
                      ),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: _messages.length,
                    itemBuilder: (context, i) {
                      final m = _messages[i];
                      final who = m.fromMe
                          ? widget.myName
                          : widget.opponentName;
                      return Align(
                        alignment: m.fromMe
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: m.fromMe
                                ? KivooTheme.goldCoin.withValues(alpha: 0.25)
                                : Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: m.fromMe
                                  ? KivooTheme.goldCoin.withValues(alpha: 0.5)
                                  : Colors.white.withValues(alpha: 0.15),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                who,
                                style: TextStyle(
                                  color: KivooTheme.goldCoin,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                m.text,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 8),
          if (_packs.isEmpty)
            Text(
              _tr(
                'مفيش حزم شات — اشتري من المتجر',
                'لا توجد حزم شات — اشترِ من المتجر',
                'No chat packs owned yet — buy one in the Shop',
              ),
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 12,
              ),
            )
          else
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in _packs) ...[
                      Text(
                        widget.language == 'English'
                            ? entry.pack.nameEn
                            : entry.pack.nameAr,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final phrase in entry.phrases)
                            ActionChip(
                              label: Text(phrase),
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.10),
                              side: BorderSide(
                                color: KivooTheme.goldCoin.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                              labelStyle: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                              onPressed: () {
                                SoundManager.playClick();
                                widget.backend.send(phrase);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Small toast helper for chat-adjacent notices (kept here so both
/// match screens share one call).
void poolChatToast(BuildContext context, String message) {
  AppBanner.auto(context, message);
}
