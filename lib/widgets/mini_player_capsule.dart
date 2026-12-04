import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../models/room_memory.dart';

/// Floating mini-player capsule (item 8b/8c).
///
/// A horizontal pill — never a square box — for a minimized voice room:
///
///  * mic button at the START toggles mute/unmute from outside the room
///    ([onToggleMute], icon follows [isMuted]);
///  * tapping the MIDDLE (the room name) re-enters the room ([onReenter]);
///  * power button at the END leaves ([onLeave] — the caller shows the
///    leave confirmation, exactly like the old bubble did).
///
/// The capsule is draggable anywhere on screen ([onPanUpdate]) and on
/// release snaps to the left or right screen edge ([onPanEnd]); the snapped
/// side is persisted with [RoomMemory] (SharedPreferences, same pattern as
/// the remembered room) and restored on the next minimize.
///
/// This widget is intentionally standalone: the minimized room lives in
/// `voice_room_screen.dart` (`_buildMinimizedRoom`), which this worker does
/// not own. The owner wires it in as a drop-in replacement for the old
/// square bubble:
///
/// ```dart
/// MiniPlayerCapsule(
///   roomName: widget.roomName,
///   isMuted: _isMuted,
///   onToggleMute: _toggleMute,
///   onLeave: _showMinimizedLeaveSheet,
///   onReenter: _toggleMinimized,
///   isDark: widget.isDarkMode,
/// )
/// ```
class MiniPlayerCapsule extends StatefulWidget {
  const MiniPlayerCapsule({
    super.key,
    required this.roomName,
    required this.isMuted,
    required this.onToggleMute,
    required this.onLeave,
    required this.onReenter,
    required this.isDark,
  });

  /// Name shown in the middle of the capsule.
  final String roomName;

  /// Current mute state; drives the mic / mic-off icon.
  final bool isMuted;

  /// Mic button at the start of the capsule.
  final VoidCallback onToggleMute;

  /// Power button at the end of the capsule.
  final VoidCallback onLeave;

  /// Tap on the middle of the capsule.
  final VoidCallback onReenter;

  final bool isDark;

  @override
  State<MiniPlayerCapsule> createState() => _MiniPlayerCapsuleState();
}

class _MiniPlayerCapsuleState extends State<MiniPlayerCapsule> {
  static const double _capsuleHeight = 52;
  static const double _edgeMargin = 12;

  final GlobalKey _capsuleKey = GlobalKey();

  /// Persisted snap side; `false` = right edge (the historical default).
  bool _dockLeft = false;

  /// Vertical position while idle; clamped to the screen in [build].
  double _top = 60;

  /// Live drag position; `null` while idle (then the capsule is edge-anchored).
  Offset? _dragOffset;

  @override
  void initState() {
    super.initState();
    unawaited(
      RoomMemory.miniPlayerSideLeft().then((left) {
        if (mounted) setState(() => _dockLeft = left);
      }),
    );
  }

  double _capsuleWidth() =>
      _capsuleKey.currentContext?.size?.width ?? 200;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final topPad = MediaQuery.of(context).padding.top + 12;
        final bottomPad = MediaQuery.of(context).padding.bottom + 12;
        final maxTop = constraints.maxHeight > _capsuleHeight + bottomPad + 8
            ? constraints.maxHeight - _capsuleHeight - bottomPad
            : topPad;
        final top = _top.clamp(topPad, maxTop).toDouble();
        final maxX = constraints.maxWidth > _capsuleWidth() + 16
            ? constraints.maxWidth - _capsuleWidth() - 8
            : 8.0;

        return Stack(
          children: [
            Positioned(
              left: _dragOffset?.dx ??
                  (_dockLeft ? _edgeMargin : null),
              right: _dragOffset == null && !_dockLeft ? _edgeMargin : null,
              top: _dragOffset?.dy ?? top,
              child: GestureDetector(
                onPanUpdate: (details) {
                  final current = _dragOffset ??
                      Offset(
                        _dockLeft
                            ? _edgeMargin
                            : constraints.maxWidth -
                                _capsuleWidth() -
                                _edgeMargin,
                        top,
                      );
                  setState(() {
                    _dragOffset = Offset(
                      (current.dx + details.delta.dx)
                          .clamp(8.0, maxX)
                          .toDouble(),
                      (current.dy + details.delta.dy)
                          .clamp(topPad, maxTop)
                          .toDouble(),
                    );
                  });
                },
                onPanEnd: (_) {
                  final current = _dragOffset;
                  if (current == null) return;
                  // Snap to the nearest edge, by the capsule's centre.
                  final dockLeft =
                      current.dx + _capsuleWidth() / 2 <
                          constraints.maxWidth / 2;
                  setState(() {
                    _top = current.dy;
                    _dragOffset = null;
                    _dockLeft = dockLeft;
                  });
                  unawaited(
                    RoomMemory.rememberMiniPlayerSide(left: dockLeft),
                  );
                },
                child: Container(
                  key: _capsuleKey,
                  height: _capsuleHeight,
                  constraints: const BoxConstraints(maxWidth: 260),
                  decoration: BoxDecoration(
                    color: widget.isDark
                        ? KivooTheme.surfaceDark.withValues(alpha: 0.96)
                        : Colors.white.withValues(alpha: 0.96),
                    // Pill shape: radius is half the height.
                    borderRadius:
                        BorderRadius.circular(_capsuleHeight / 2),
                    border: Border.all(
                      color: widget.isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.08),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: widget.isDark ? 0.35 : 0.18,
                        ),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Mic at the START: mute/unmute from outside the room.
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onToggleMute,
                        child: Semantics(
                          button: true,
                          label: widget.isMuted ? 'Unmute' : 'Mute',
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Icon(
                              widget.isMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              color: widget.isMuted
                                  ? KivooTheme.errorAccent
                                  : KivooTheme.cyanPale,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                      // MIDDLE: tap re-enters the room.
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onReenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 132),
                          child: Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 2),
                            child: Text(
                              widget.roomName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.isDark
                                    ? KivooTheme.inkOnDark
                                    : KivooTheme.inkBlack,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Power at the END: leave (caller confirms first).
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onLeave,
                        child: Semantics(
                          button: true,
                          label: 'Leave room',
                          child: const Padding(
                            padding: EdgeInsets.all(10),
                            child: Icon(
                              Icons.power_settings_new_rounded,
                              color: KivooTheme.errorAccent,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
