import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_links.dart';
import '../services/firebase_auth_service.dart';
import '../services/sound_cubit.dart';
import 'pool_settings_catalog.dart';
import 'pool_landscape.dart';

/// Builds the screen's values. The default reads the keys the app already uses
/// and the build's own package version; a test or a still passes its own.
typedef PoolSettingsLoader = Future<PoolSettingsCatalog> Function();

/// Muse's settings screen (الإعدادات), inside the hub chrome.
///
/// Two columns under one panel: the device's play settings on the right, the
/// account and support on the left. A switch flips immediately and is written
/// back to the key it already lives under, so there is one truth per setting
/// and the pool's own options menu sees the same value.
///
/// Two things this screen deliberately does not do: it does not sign out
/// without the confirmation, and it does not delete anything. «حذف الحساب»
/// opens the warning and stops, because nothing in this repo deletes an
/// account: the existing path only records a request (see
/// lib/services/account_deletion.dart), so a button that says "deleted" would
/// be a lie.
class PoolSettingsHubScreen extends StatefulWidget {
  const PoolSettingsHubScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    this.loader,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;
  final PoolSettingsLoader? loader;

  @override
  State<PoolSettingsHubScreen> createState() => _PoolSettingsHubScreenState();
}

class _PoolSettingsHubScreenState extends State<PoolSettingsHubScreen> {

  PoolSettingsCatalog? _catalog;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final PoolSettingsCatalog catalog = await (widget.loader ?? _loadFromDevice)();
      if (!mounted) return;
      setState(() => _catalog = catalog);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  /// The device's own values, from the keys the app already uses.
  Future<PoolSettingsCatalog> _loadFromDevice() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final PoolSettingsCatalog base = PoolSettingsCatalog.example(version: await _packageVersion());
    PoolSettingSwitch read(PoolSettingSwitch s) =>
        s.withValue(prefs.getBool(s.storageKey) ?? s.value);
    final String storedQuality =
        prefs.getString(PoolSettingsCatalog.graphicsQualityKey) ?? base.graphicsQuality.name;
    return PoolSettingsCatalog(
      playerName: widget.myName.isEmpty ? base.playerName : widget.myName,
      playerInitial: widget.myName.isEmpty ? base.playerInitial : widget.myName.substring(0, 1),
      level: 0,
      signedInWithAr: base.signedInWithAr,
      signedInWithEn: base.signedInWithEn,
      playSwitches: base.playSwitches.map(read).toList(),
      accountSwitches: base.accountSwitches.map(read).toList(),
      graphicsQuality: PoolGraphicsQuality.values.firstWhere(
        (PoolGraphicsQuality q) => q.name == storedQuality,
        orElse: () => base.graphicsQuality,
      ),
      language: prefs.getString(PoolSettingsCatalog.languageKey) ?? base.language,
      version: base.version,
    );
  }

  /// The version comes from the build, never from a literal in this file.
  Future<String> _packageVersion() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return '';
    }
  }

  String _t(String ar, String en) =>
      widget.currentLanguage == 'English' ? en : ar;

  // ---- writing a switch back -------------------------------------------------

  /// Flipping a switch writes to the key the setting already lives under, and
  /// nothing else. Two settings are more than a flag: sound and music go
  /// through [SoundCubit] (the app-wide sound state; the manager under it
  /// owns the players), notifications through the service that also drops
  /// this device's push token.
  Future<void> _write(PoolSettingSwitch next) async {
    switch (next.id) {
      case 'sfx':
        await context.read<SoundCubit>().setSfxEnabled(next.value);
        return;
      case 'music':
        // Music enabled is derived from the volume, so the switch moves
        // the volume and keeps the user's level (SoundCubit owns that).
        await context.read<SoundCubit>().setMusicEnabled(next.value);
        return;
      case 'matchNotifications':
        // The service owns the token side of this switch; the key is its own.
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setBool(PoolSettingsCatalog.notificationsKey, next.value);
        return;
      default:
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setBool(next.storageKey, next.value);
    }
  }

  Future<void> _flip({required bool play, required PoolSettingSwitch which}) async {
    final PoolSettingsCatalog catalog = _catalog!;
    final List<PoolSettingSwitch> list = play ? catalog.playSwitches : catalog.accountSwitches;
    final List<PoolSettingSwitch> next = <PoolSettingSwitch>[
      for (final PoolSettingSwitch s in list) s.id == which.id ? which.withValue(!which.value) : s,
    ];
    setState(() {
      _catalog = play
          ? catalog.copyWith(playSwitches: next)
          : catalog.copyWith(accountSwitches: next);
    });
    await _write(which.withValue(!which.value));
  }

  Future<void> _setQuality(PoolGraphicsQuality quality) async {
    setState(() => _catalog = _catalog!.copyWith(graphicsQuality: quality));
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(PoolSettingsCatalog.graphicsQualityKey, quality.name);
  }

  Future<void> _setLanguage(String language) async {
    setState(() => _catalog = _catalog!.copyWith(language: language));
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(PoolSettingsCatalog.languageKey, language);
  }

  // ---- chrome ----------------------------------------------------------------

  static const Color _gold = Color(0xFFFFD477);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _soft = Color(0xFFF3EFFF);
  static const Color _danger = Color(0xFFFF7A85);

  bool get _en => widget.currentLanguage == 'English';

  @override
  Widget build(BuildContext context) {
    final PoolSettingsCatalog? catalog = _catalog;
    return PoolLandscape(
      isDark: widget.isDarkMode,
      fitToDesignCanvas: false,
      child: Directionality(
        textDirection: _en ? TextDirection.ltr : TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFF0B0805),
          body: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 1600,
              height: 900,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Image.asset('assets/hub/bg_plate.webp', fit: BoxFit.cover),
                  Container(color: const Color(0xFF0B0805).withValues(alpha: 0.34)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(44, 34, 44, 36),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _header(),
                        const SizedBox(height: 24),
                        Expanded(
                          child: _error != null
                              ? _errorState()
                              : catalog == null
                                  ? _skeleton()
                                  : _body(catalog),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: <Widget>[
        GestureDetector(
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF140D22).withValues(alpha: 0.55),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Icon(
              _en ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
              color: _gold,
              size: 30,
            ),
          ),
        ),
        const SizedBox(width: 20),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'SETTINGS',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _soft,
                fontSize: 40,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
              ),
            ),
            Text(
              _t('الإعدادات — حسابك ولعبك في مكان واحد', 'Your account and play, in one place'),
              style: TextStyle(
                fontFamily: 'Cairo',
                color: _soft.withValues(alpha: 0.65),
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _glass({required Widget child, EdgeInsetsGeometry? padding}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _body(PoolSettingsCatalog catalog) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // RTL: first child is the right column (play); LTR: left (account
        // first per brief). Order by language so both read intentionally.
        if (_en) ...<Widget>[
          Expanded(flex: 10, child: _accountPanel(catalog)),
          const SizedBox(width: 24),
          Expanded(flex: 11, child: _playPanel(catalog)),
        ] else ...<Widget>[
          Expanded(flex: 11, child: _playPanel(catalog)),
          const SizedBox(width: 24),
          Expanded(flex: 10, child: _accountPanel(catalog)),
        ],
      ],
    );
  }

  Widget _panelTitle(String ar, String en, String subAr, String subEn) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          _t(ar, en),
          style: const TextStyle(
            fontFamily: 'Cairo',
            color: _soft,
            fontSize: 27,
            fontWeight: FontWeight.w900,
          ),
        ),
        Text(
          _t(subAr, subEn),
          style: TextStyle(
            fontFamily: 'Cairo',
            color: _soft.withValues(alpha: 0.55),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _groupLabel(String ar, String en) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Row(
        children: <Widget>[
          Container(width: 26, height: 3, color: _gold),
          const SizedBox(width: 10),
          Text(
            _t(ar, en),
            style: TextStyle(
              fontFamily: 'Cairo',
              color: _gold.withValues(alpha: 0.95),
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  // ---- play ------------------------------------------------------------------

  Widget _playPanel(PoolSettingsCatalog catalog) {
    PoolSettingSwitch byId(String id) =>
        catalog.playSwitches.firstWhere((PoolSettingSwitch s) => s.id == id);
    return _glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _panelTitle('اللعب', 'Play settings', 'الصوت والمساعدة والجودة', 'Sound, assistance and quality'),
          _groupLabel('الصوت والاهتزاز', 'Sound & feedback'),
          _switchRow(byId('sfx'), play: true, icon: Icons.volume_up_rounded),
          _switchRow(byId('music'), play: true, icon: Icons.music_note_rounded),
          _switchRow(byId('vibration'), play: true, icon: Icons.vibration_rounded),
          _groupLabel('مساعدة اللعب', 'Gameplay assistance'),
          _switchRow(byId('aimGuide'), play: true, icon: Icons.gps_fixed_rounded),
          _switchRow(byId('ballNumbers'), play: true, icon: Icons.looks_one_rounded),
          _groupLabel('جودة الرسومات', 'Graphics quality'),
          _qualitySegments(catalog.graphicsQuality),
          _groupLabel('اللغة', 'Language'),
          _languageSegments(catalog.language),
        ],
      ),
    );
  }

  Widget _switchRow(PoolSettingSwitch s, {required bool play, required IconData icon}) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _violet.withValues(alpha: s.value ? 0.22 : 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: s.value
                    ? _violet.withValues(alpha: 0.55)
                    : Colors.white.withValues(alpha: 0.10),
              ),
            ),
            child: Icon(
              icon,
              size: 22,
              color: s.value ? _soft : _soft.withValues(alpha: 0.45),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              s.label(widget.currentLanguage),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Cairo',
                color: _soft.withValues(alpha: s.value ? 0.95 : 0.70),
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            s.value ? _t('شغّال', 'ON') : _t('مقفول', 'OFF'),
            style: TextStyle(
              fontFamily: 'Cairo',
              color: s.value ? _gold : _soft.withValues(alpha: 0.40),
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 12),
          _toggle(
            key: ValueKey<String>('settings-toggle-${s.id}'),
            value: s.value,
            onTap: () => _flip(play: play, which: s),
          ),
        ],
      ),
    );
  }

  /// Custom Kivoo toggle: gold-lit violet track + white knob when on, dark
  /// track + grey knob when off. Physical sides so it never mirrors.
  Widget _toggle({required Key key, required bool value, required VoidCallback onTap}) {
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 76,
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          gradient: value
              ? const LinearGradient(colors: <Color>[Color(0xFF7B2FFF), Color(0xFF9B4DFF)])
              : null,
          color: value ? null : const Color(0xFF1A1028).withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: value ? _gold.withValues(alpha: 0.75) : Colors.white.withValues(alpha: 0.16),
            width: 1.4,
          ),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: value ? Colors.white : const Color(0xFF8A8496),
              shape: BoxShape.circle,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _segments(List<Widget> children) {
    return Container(
      height: 52,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0805).withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < children.length; i++) ...<Widget>[
            Expanded(child: children[i]),
            if (i != children.length - 1) const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _segment({
    required Key key,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? Colors.white.withValues(alpha: 0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? _gold : Colors.transparent,
            width: 1.6,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            color: active ? _gold : _soft.withValues(alpha: 0.55),
            fontSize: 19,
            fontWeight: active ? FontWeight.w900 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _qualitySegments(PoolGraphicsQuality current) {
    final List<(PoolGraphicsQuality, String, String)> items =
        <(PoolGraphicsQuality, String, String)>[
      (PoolGraphicsQuality.high, 'عالية', 'High'),
      (PoolGraphicsQuality.medium, 'متوسطة', 'Medium'),
      (PoolGraphicsQuality.low, 'منخفضة', 'Low'),
    ];
    return _segments(<Widget>[
      for (final (PoolGraphicsQuality q, String ar, String en) in items)
        _segment(
          key: ValueKey<String>('settings-quality-${q.name}'),
          label: _t(ar, en),
          active: current == q,
          onTap: () => _setQuality(q),
        ),
    ]);
  }

  Widget _languageSegments(String current) {
    return _segments(<Widget>[
      _segment(
        key: const ValueKey<String>('settings-language-ar'),
        label: 'العربية',
        active: current != 'English',
        onTap: () => _setLanguage('ar'),
      ),
      _segment(
        key: const ValueKey<String>('settings-language-en'),
        label: 'English',
        active: current == 'English',
        onTap: () => _setLanguage('English'),
      ),
    ]);
  }

  // ---- account & support -----------------------------------------------------

  Widget _accountPanel(PoolSettingsCatalog catalog) {
    return _glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _panelTitle('الحساب والدعم', 'Account & support', 'حسابك والقوانين والمساعدة', 'Your account, legal and help'),
          const SizedBox(height: 20),
          _identityCard(catalog),
          const SizedBox(height: 18),
          for (final PoolSettingSwitch s in catalog.accountSwitches)
            _switchRow(
              s,
              play: false,
              icon: s.id == 'matchNotifications'
                  ? Icons.notifications_rounded
                  : Icons.save_rounded,
            ),
          _groupLabel('الدعم والقوانين', 'Support & legal'),
          _linkRow(
            key: const ValueKey<String>('settings-privacy'),
            label: _t('سياسة الخصوصية', 'Privacy policy'),
            icon: Icons.shield_rounded,
            onTap: () => _openPage(privacy: true),
          ),
          _linkRow(
            key: const ValueKey<String>('settings-terms'),
            label: _t('شروط الاستخدام', 'Terms of use'),
            icon: Icons.description_rounded,
            onTap: () => _openPage(privacy: false),
          ),
          const Spacer(),
          Row(
            children: <Widget>[
              Expanded(child: _signOutButton()),
              const SizedBox(width: 14),
              Expanded(child: _deleteButton()),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                _t('الإصدار', 'Version'),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: _soft.withValues(alpha: 0.40),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                catalog.version,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: _soft.withValues(alpha: 0.40),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _identityCard(PoolSettingsCatalog catalog) {
    final String line = catalog.level > 0
        ? '${catalog.playerName} · ${_t('المستوى ${catalog.level}', 'Level ${catalog.level}')}'
        : catalog.playerName;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            const Color(0xFF42245B).withValues(alpha: 0.55),
            const Color(0xFF1A1028).withValues(alpha: 0.35),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _gold.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 84,
            height: 84,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFF9B4DFF), Color(0xFF42245B)],
              ),
              border: Border.all(color: _gold, width: 2.4),
            ),
            child: Text(
              catalog.playerInitial,
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: Colors.white,
                fontSize: 38,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: _soft,
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Container(
                      width: 11,
                      height: 11,
                      decoration: const BoxDecoration(
                        color: Color(0xFF4ADE80),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        catalog.signedInWith(widget.currentLanguage),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: _soft.withValues(alpha: 0.70),
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _linkRow({
    required Key key,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 58,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 24, color: _gold.withValues(alpha: 0.9)),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: _soft.withValues(alpha: 0.92),
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Icon(
              _en ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
              color: _soft.withValues(alpha: 0.40),
              size: 28,
            ),
          ],
        ),
      ),
    );
  }

  Widget _signOutButton() {
    return GestureDetector(
      key: const ValueKey<String>('settings-signout'),
      behavior: HitTestBehavior.opaque,
      onTap: _confirmSignOut,
      child: Container(
        height: 60,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 1.4),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.logout_rounded, size: 24, color: _soft.withValues(alpha: 0.9)),
            const SizedBox(width: 10),
            Text(
              _t('تسجيل الخروج', 'Sign out'),
              style: TextStyle(
                fontFamily: 'Cairo',
                color: _soft.withValues(alpha: 0.95),
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deleteButton() {
    return GestureDetector(
      key: const ValueKey<String>('settings-delete'),
      behavior: HitTestBehavior.opaque,
      onTap: _confirmDelete,
      child: Container(
        height: 60,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _danger.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _danger.withValues(alpha: 0.45), width: 1.4),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.delete_outline_rounded, size: 24, color: _danger),
            const SizedBox(width: 10),
            Text(
              _t('حذف الحساب', 'Delete account'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: _danger,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- states ----------------------------------------------------------------

  Widget _errorState() {
    return _glass(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline_rounded, size: 64, color: _danger),
            const SizedBox(height: 18),
            Text(
              _t('مش قادرين نحمّل الإعدادات', 'Cannot load the settings'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: _soft,
                fontSize: 26,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$_error',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _soft.withValues(alpha: 0.55),
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: () {
                setState(() => _error = null);
                _load();
              },
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: const Color(0xFF1A1028),
                padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(
                _t('حاول تاني', 'Retry'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _skeleton() {
    Widget block(double height) => Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: _glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                block(40),
                for (int i = 0; i < 5; i++) block(58),
                block(58),
                block(58),
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          child: _glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                block(40),
                block(124),
                block(58),
                block(58),
                block(58),
                block(58),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---- confirmations ---------------------------------------------------------

  Future<bool> _confirm({
    required Key key,
    required String title,
    required String body,
    required String confirmLabel,
    String? cancelLabel,
    bool danger = false,
  }) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Directionality(
        textDirection: _en ? TextDirection.ltr : TextDirection.rtl,
        child: AlertDialog(
          key: key,
          backgroundColor: const Color(0xFF1A1028),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(
              color: danger
                  ? _danger.withValues(alpha: 0.5)
                  : _gold.withValues(alpha: 0.35),
            ),
          ),
          title: Text(
            title,
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: _soft,
              fontSize: 26,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              body,
              style: TextStyle(
                fontFamily: 'Cairo',
                color: _soft.withValues(alpha: 0.78),
                fontSize: 20,
                height: 1.6,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          actions: <Widget>[
            if (cancelLabel != null)
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _soft.withValues(alpha: 0.85),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  cancelLabel,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: danger ? _danger : _gold,
                foregroundColor: const Color(0xFF1A1028),
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(
                confirmLabel,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  /// No sign-out without this. The sign-out itself is the app's own.
  Future<void> _confirmSignOut() async {
    final bool ok = await _confirm(
      key: const ValueKey<String>('settings-signout-confirm'),
      title: _t('متأكد إنك عاوز تسجّل خروج؟', 'Sign out?'),
      body: _t(
        'هترجع لشاشة الدخول، وتقدر تدخل تاني بنفس الحساب.',
        'You will go back to the sign-in screen and can sign in again with the same account.',
      ),
      confirmLabel: _t('تسجيل الخروج', 'Sign out'),
      cancelLabel: _t('إلغاء', 'Cancel'),
    );
    if (!ok || !mounted) return;
    await FirebaseAuthService.signOut();
    if (!mounted) return;
    Navigator.of(context).maybePop();
  }

  /// The warning, then stop. Nothing in this repo deletes an account: the
  /// existing path only records a request, so this screen does not call it and
  /// does not pretend otherwise.
  Future<void> _confirmDelete() async {
    await _confirm(
      key: const ValueKey<String>('settings-delete-confirm'),
      title: _t('حذف الحساب', 'Delete account'),
      body: _t(PoolSettingsCatalog.deleteWarningAr, PoolSettingsCatalog.deleteWarningEn),
      confirmLabel: _t('تمام', 'Got it'),
      danger: true,
    );
  }

  /// Privacy and terms are the pages the web app publishes, opened the way the
  /// rest of the app opens them ([AppLinks] owns the addresses). If the platform
  /// refuses the launch, the address is shown so the tap is not dead.
  Future<void> _openPage({required bool privacy}) async {
    final Uri uri = privacy ? AppLinks.privacyPolicy : AppLinks.termsOfService;
    final bool opened = await AppLinks.open(uri);
    if (opened || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => Directionality(
        textDirection: _en ? TextDirection.ltr : TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1A1028),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: _gold.withValues(alpha: 0.35)),
          ),
          title: Text(
            privacy ? _t('سياسة الخصوصية', 'Privacy policy') : _t('شروط الاستخدام', 'Terms of use'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: _soft,
              fontSize: 26,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SelectableText(
                uri.toString(),
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: _gold, fontSize: 18),
              ),
              const SizedBox(height: 10),
              Text(
                _t(
                  'الصفحة منشورة على الويب، والمتصفح بيفتحها من نفس العنوان ده.',
                  'The page is published on the web and opens at this address.',
                ),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: _soft.withValues(alpha: 0.70),
                  fontSize: 18,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: const Color(0xFF1A1028),
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(
                _t('تمام', 'Got it'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
