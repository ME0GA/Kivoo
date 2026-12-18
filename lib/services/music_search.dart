import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'retry.dart';

/// One song found by the online search (Audius, free, no key).
class MusicSearchResult {
  const MusicSearchResult({
    required this.id,
    required this.title,
    required this.artist,
    required this.durationSeconds,
    required this.streamUrl,
    required this.artUrl,
  });

  final String id;
  final String title;
  final String artist;
  final int durationSeconds;
  final String streamUrl;
  final String artUrl;
}

class MusicSearchService {
  static const String _host = 'https://api.audius.co';
  static const String _app = 'Kivoo';

  // Both calls below are idempotent GETs, so they retry transient
  // failures (timeout / connection error / 5xx, see retry.dart) with a
  // 12 s deadline per attempt. A final failure still throws: the search
  // sheet catches it and shows its "not working right now" state, which
  // an empty list would silently turn into "no results".

  static Future<List<MusicSearchResult>> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const <MusicSearchResult>[];
    final uri = Uri.parse(
      '$_host/v1/tracks/search?query=${Uri.encodeQueryComponent(text)}'
      '&app_name=$_app&limit=20',
    );
    final response = await retryingHttpGet(
      uri,
      timeout: const Duration(seconds: 12),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Search failed (${response.statusCode}).');
    }
    return _parse(response.bodyBytes);
  }

  /// The most-played songs right now: the sheet opens on these before anyone
  /// types a letter.
  static Future<List<MusicSearchResult>> trending() async {
    final uri = Uri.parse(
      '$_host/v1/tracks/trending?app_name=$_app&limit=20&time=week',
    );
    final response = await retryingHttpGet(
      uri,
      timeout: const Duration(seconds: 12),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Trending failed (${response.statusCode}).');
    }
    return _parse(response.bodyBytes);
  }

  static List<MusicSearchResult> _parse(List<int> bodyBytes) {
    final body = jsonDecode(utf8.decode(bodyBytes));
    final data = body is Map ? body['data'] : null;
    if (data is! List) return const <MusicSearchResult>[];
    final results = <MusicSearchResult>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? '').toString();
      if (id.isEmpty) continue;
      if (raw['is_streamable'] == false || raw['is_delete'] == true) continue;
      final user = raw['user'];
      final artwork = raw['artwork'];
      final duration = raw['duration'];
      results.add(
        MusicSearchResult(
          id: id,
          title: (raw['title'] ?? 'Song').toString(),
          artist: user is Map ? (user['name'] ?? '').toString() : '',
          durationSeconds: duration is num ? duration.toInt() : 0,
          streamUrl: streamUrlFor(id),
          artUrl: artwork is Map ? (artwork['150x150'] ?? '').toString() : '',
        ),
      );
    }
    return results;
  }

  static String streamUrlFor(String id) =>
      '$_host/v1/tracks/$id/stream?app_name=$_app';
}

/// Opens the "search a song" sheet. [onPick] gets the chosen song; the sheet
/// stays open so several songs can be added in a row.
Future<void> showMusicSearchSheet(
  BuildContext context, {
  required Color accent,
  required Color panel,
  required Color textColor,
  required Color mutedColor,
  required bool isArabic,
  required void Function(MusicSearchResult result) onPick,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _MusicSearchSheet(
      accent: accent,
      panel: panel,
      textColor: textColor,
      mutedColor: mutedColor,
      isArabic: isArabic,
      onPick: onPick,
    ),
  );
}

class _MusicSearchSheet extends StatefulWidget {
  const _MusicSearchSheet({
    required this.accent,
    required this.panel,
    required this.textColor,
    required this.mutedColor,
    required this.isArabic,
    required this.onPick,
  });

  final Color accent;
  final Color panel;
  final Color textColor;
  final Color mutedColor;
  final bool isArabic;
  final void Function(MusicSearchResult result) onPick;

  @override
  State<_MusicSearchSheet> createState() => _MusicSearchSheetState();
}

class _MusicSearchSheetState extends State<_MusicSearchSheet> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  List<MusicSearchResult> _results = const <MusicSearchResult>[];
  List<MusicSearchResult> _trending = const <MusicSearchResult>[];
  final Set<String> _added = <String>{};
  bool _loading = false;
  bool _failed = false;
  bool _searched = false;
  bool _trendingLoaded = false;
  bool _trendingFailed = false;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    // Open on suggestions, not a blank page: trending first, search after.
    unawaited(_loadTrending());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadTrending() async {
    try {
      final found = await MusicSearchService.trending();
      if (!mounted) return;
      setState(() {
        _trending = found;
        _trendingLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _trending = const <MusicSearchResult>[];
        _trendingLoaded = true;
        _trendingFailed = true;
      });
    }
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), _runSearch);
  }

  Future<void> _runSearch() async {
    final query = _controller.text.trim();
    final ticket = ++_ticket;
    if (query.isEmpty) {
      setState(() {
        _results = const <MusicSearchResult>[];
        _loading = false;
        _failed = false;
        _searched = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final found = await MusicSearchService.search(query);
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _results = found;
        _loading = false;
        _searched = true;
      });
    } catch (_) {
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _results = const <MusicSearchResult>[];
        _loading = false;
        _failed = true;
        _searched = true;
      });
    }
  }

  String _clock(int seconds) {
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _art(MusicSearchResult item) {
    final fallback = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: widget.accent.withValues(alpha: 0.25),
      ),
      child: Icon(Icons.music_note_rounded, color: widget.accent, size: 22),
    );
    if (item.artUrl.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      // KIVOO_SPEED (K9): decode at ~2x the 48px display size instead of
      // full resolution — the artwork is shown at 48px.
      child: Image.network(
        item.artUrl,
        width: 48,
        height: 48,
        fit: BoxFit.cover,
        cacheWidth: 96,
        cacheHeight: 96,
        errorBuilder: (context, error, stack) => fallback,
      ),
    );
  }

  Widget _row(MusicSearchResult item) {
    final added = _added.contains(item.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.06),
            Colors.white.withValues(alpha: 0.02),
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: _art(item),
        title: Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: widget.textColor,
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
          ),
        ),
        subtitle: Text(
          item.durationSeconds > 0
              ? '${item.artist}  -  ${_clock(item.durationSeconds)}'
              : item.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: widget.mutedColor, fontSize: 11.5),
        ),
        trailing: Icon(
          added ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
          color: added ? widget.accent : widget.mutedColor,
        ),
        onTap: added
            ? null
            : () {
                widget.onPick(item);
                setState(() => _added.add(item.id));
              },
      ),
    );
  }

  Widget _message(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: widget.mutedColor, fontSize: 12.5),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ar = widget.isArabic;
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    Widget body;
    if (_loading) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (_failed) {
      body = _message(
        ar ? 'البحث مش شغال دلوقتي، جرب تاني' : 'Search is not working right now, try again',
      );
    } else if (_searched && _results.isEmpty) {
      body = _message(ar ? 'مفيش نتائج' : 'No results');
    } else if (!_searched) {
      if (!_trendingLoaded) {
        body = const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      } else if (_trendingFailed || _trending.isEmpty) {
        body = _message(
          ar ? 'اكتب اسم الأغنية أو الفنان' : 'Type a song or an artist',
        );
      } else {
        body = ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                ar ? 'الأكثر سماعًا على Audius' : 'Trending on Audius',
                style: TextStyle(
                  color: widget.mutedColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ..._trending.map(_row),
          ],
        );
      }
    } else {
      // KIVOO_SPEED (K13): the results list is data-driven, so it builds
      // lazily instead of inflating every row up front.
      body = ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        itemCount: _results.length,
        itemBuilder: (context, index) => _row(_results[index]),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          color: widget.panel,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 8),
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: TextField(
                controller: _controller,
                autofocus: false,
                onChanged: _onChanged,
                onSubmitted: (_) => _runSearch(),
                textInputAction: TextInputAction.search,
                style: TextStyle(color: widget.textColor),
                decoration: InputDecoration(
                  hintText: ar ? 'ابحث عن أغنية' : 'Search a song',
                  hintStyle: TextStyle(color: widget.mutedColor),
                  prefixIcon: Icon(Icons.search_rounded, color: widget.accent),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: widget.accent.withValues(alpha: 0.4),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: widget.accent.withValues(alpha: 0.4),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: widget.accent, width: 1.5),
                  ),
                ),
              ),
            ),
            Flexible(child: body),
          ],
        ),
      ),
    );
  }
}
