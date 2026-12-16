import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

int _pool3dViewCounter = 0;

/// Embeds the self-contained WebGL2 3D Pool engine (`web/pool_3d/index.html`)
/// inside Flutter Web via an [HtmlElementView] iframe, bridging `postMessage`
/// events for match completion and Hub exit.
Widget? buildKivooPool3dView({
  required String mode,
  required String p1Name,
  required String p2Name,
  required int pot,
  required String language,
  required String difficulty,
  required VoidCallback onExit,
  required void Function(bool youWon, int ballsPotted) onMatchEnd,
}) {
  return _KivooPool3dWebHost(
    mode: mode,
    p1Name: p1Name,
    p2Name: p2Name,
    pot: pot,
    language: language,
    difficulty: difficulty,
    onExit: onExit,
    onMatchEnd: onMatchEnd,
  );
}

class _KivooPool3dWebHost extends StatefulWidget {
  const _KivooPool3dWebHost({
    required this.mode,
    required this.p1Name,
    required this.p2Name,
    required this.pot,
    required this.language,
    required this.difficulty,
    required this.onExit,
    required this.onMatchEnd,
  });

  final String mode;
  final String p1Name;
  final String p2Name;
  final int pot;
  final String language;
  final String difficulty;
  final VoidCallback onExit;
  final void Function(bool youWon, int ballsPotted) onMatchEnd;

  @override
  State<_KivooPool3dWebHost> createState() => _KivooPool3dWebHostState();
}

class _KivooPool3dWebHostState extends State<_KivooPool3dWebHost> {
  late final String _viewType;
  JSFunction? _msgListener;

  @override
  void initState() {
    super.initState();
    _viewType = 'kivoo-pool-3d-${_pool3dViewCounter++}';

    final Uri src = Uri(
      path: 'pool_3d/index.html',
      queryParameters: <String, String>{
        'mode': widget.mode,
        'p1': widget.p1Name,
        'p2': widget.p2Name,
        'pot': '${widget.pot}',
        'lang': widget.language,
        'diff': widget.difficulty,
      },
    );

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final web.HTMLIFrameElement iframe = web.HTMLIFrameElement()
        ..src = src.toString()
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.backgroundColor = '#070512';
      return iframe;
    });

    _msgListener = ((web.Event event) {
      if (!mounted) return;
      final web.MessageEvent msg = event as web.MessageEvent;
      final Object? dartData = msg.data.dartify();
      if (dartData is! Map) return;
      final String? type = dartData['type']?.toString();
      if (type == 'kivoo_pool_exit') {
        widget.onExit();
      } else if (type == 'kivoo_pool_end') {
        final bool won = dartData['youWon'] == true;
        final int potted = (dartData['ballsPotted'] as num?)?.toInt() ?? 0;
        widget.onMatchEnd(won, potted);
      }
    }).toJS;

    web.window.addEventListener('message', _msgListener);
  }

  @override
  void dispose() {
    if (_msgListener != null) {
      web.window.removeEventListener('message', _msgListener);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070512),
      body: HtmlElementView(viewType: _viewType),
    );
  }
}
