import 'package:flutter/material.dart';

import 'package:kivoo/ghamza/ghamza_theme.dart';
import 'package:kivoo/screens/hub_game_icon.dart';
import 'package:kivoo/screens/hub_game_tile.dart';

/// A design sheet, not part of the app: renders the hub's All-games list with
/// the new icon system so it can be reviewed as pixels before anything ships.
///
///   flutter build web -t tool/hub_sheet/main.dart
void main() => runApp(const HubSheetApp());

class HubSheetApp extends StatelessWidget {
  const HubSheetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', brightness: Brightness.dark),
      home: const _Sheet(),
    );
  }
}

class _Game {
  const _Game(this.mark, this.title, this.sub, {this.isNew = false, this.playing = 0});
  final HubGameMark mark;
  final String title;
  final String sub;
  final bool isNew;
  final int playing;
}

const List<_Game> _games = <_Game>[
  _Game(HubGameMark.ghamza, 'غمزة', 'لعبة القاتل — كلكم على جوال واحد', isNew: true),
  _Game(HubGameMark.chess, 'شطرنج', 'مبارزة عقل'),
  _Game(HubGameMark.ludo, 'لودو', 'اللي يخلص الأول يكسب'),
  _Game(HubGameMark.uno, 'أونو', 'العب كوتشينة مع أصحابك', playing: 3),
  _Game(HubGameMark.tileMatch, 'تطابق البلاطات', 'لعبة سريعة أونلاين'),
  _Game(HubGameMark.racing, 'سباق', 'سرعة وسباق'),
  _Game(HubGameMark.caseFile, 'ملف القضية', 'حلّ القضية مع أصحابك'),
  _Game(HubGameMark.domino, 'دومينو', 'ركّب البلاطات وخلّص إيدك الأول'),
  _Game(HubGameMark.jackaroo, 'جاكارو', 'أحجار وورق مع شريكك'),
  _Game(HubGameMark.tarneeb, 'ترنيب', 'مزايدة وطرنيب مع شريكك'),
  _Game(HubGameMark.backgammon, 'طاولة', 'زهر وطاولة وحظ وذكاء'),
  _Game(HubGameMark.pool, 'بلياردو', 'صوّب واضرب وكسّر الطاولة'),
];

class _Sheet extends StatelessWidget {
  const _Sheet();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF0B0A14), Color(0xFF06050E)],
        ),
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 26, 18, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const _SheetTitle('كل الألعاب', 'نفس الكارت ونفس نظام الأيقونات'),
              ..._games.map(
                (g) => HubGameTile(
                  mark: g.mark,
                  title: g.title,
                  subtitle: g.sub,
                  isNew: g.isNew,
                  playingCount: g.playing,
                  onTap: () {},
                ),
              ),
              const SizedBox(height: 18),
              const _SheetTitle('الأيقونات على 54 و34 بكسل', 'وضوح الحجم الصغير'),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF100D17),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: GhamzaColors.surfaceEdge),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    for (final _Game g in _games)
                      HubGameIcon(mark: g.mark, size: 54),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF100D17),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: GhamzaColors.surfaceEdge),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    for (final _Game g in _games)
                      HubGameIcon(mark: g.mark, size: 34),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.title, this.sub);
  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: GhamzaColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            sub,
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: GhamzaColors.textMuted,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
