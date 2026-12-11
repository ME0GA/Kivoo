import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_links.dart';
import '../services/firebase_auth_service.dart';
import '../services/sound_cubit.dart';
import 'pool_settings_catalog.dart';
import 'pool_shell.dart';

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
  static const Color _gold = Color(0xFFF6C453);
  static const Color _violet = Color(0xFF8B5CF6);
  static const Color _plate = Color(0xFF14102A);
  static const Color _edge = Color(0xFF2C2350);
  static const Color _trackOff = Color(0xFF241E44);
  static const Color _knobOff = Color(0xFF6B6B7A);
  static const Color _skeletonFill = Color(0xFF1B1735);
  static const Color _danger = Color(0xFFB4545A);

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

  @override
  Widget build(BuildContext context) {
    final PoolMetrics metrics = PoolMetrics.of(context);
    final PoolSettingsCatalog? catalog = _catalog;
    return PoolScreenShell(
      metrics: metrics,
      hubChrome: true,
      hubCoins: 0,
      dark: widget.isDarkMode,
      title: _t('الإعدادات', 'Settings'),
      onBack: () => Navigator.of(context).maybePop(),
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      chromeBodyBuilder: catalog == null ? null : (double ck) => _body(catalog),
      child: _error != null
          ? Center(
              child: Text(
                _t('مش قادرين نحمّل الإعدادات ($_error)', 'Cannot load the settings ($_error)'),
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            )
          : _skeleton(),
    );
  }

  Widget _body(PoolSettingsCatalog catalog) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: _plate.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _edge, width: 1),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // RTL: the first child is the right-hand column.
            Expanded(flex: 5, child: _playColumn(catalog)),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(horizontal: 10),
              color: _edge,
            ),
            Expanded(flex: 5, child: _accountColumn(catalog)),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
      );

  // ---- right column: اللعب ---------------------------------------------------

  Widget _playColumn(PoolSettingsCatalog catalog) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(_t('اللعب', 'Play')),
        const SizedBox(height: 3),
        for (final PoolSettingSwitch s in catalog.playSwitches)
          _switchRow(s, play: true),
        const SizedBox(height: 2),
        _segmentedLabel(_t('جودة الرسومات', 'Graphics quality')),
        _qualitySegments(catalog.graphicsQuality),
        const SizedBox(height: 3),
        _segmentedLabel(_t('اللغة', 'Language')),
        _languageSegments(catalog.language),
      ],
    );
  }

  Widget _switchRow(PoolSettingSwitch s, {required bool play}) {
    return Container(
      height: 21,
      // A hairline per row: the label sits at the reading side and the switch at
      // the far end, and without it the pair reads as two separate columns.
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05), width: 0.7),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              s.label(widget.currentLanguage),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 9.5),
            ),
          ),
          const SizedBox(width: 6),
          _toggle(
            key: ValueKey<String>('settings-toggle-${s.id}'),
            value: s.value,
            onTap: () => _flip(play: play, which: s),
          ),
        ],
      ),
    );
  }

  /// The switch itself: violet track with the knob at the end when it is on, a
  /// dark track with a grey knob at the start when it is off. No Material
  /// Switch, so "off" cannot be mistaken for a dimmed "on".
  Widget _toggle({required Key key, required bool value, required VoidCallback onTap}) {
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 32,
        height: 17,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: value ? _violet : _trackOff,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: value ? _violet : _edge,
            width: 1,
          ),
        ),
        child: Align(
          // Physical sides, not directional: Muse's spec puts the off knob on
          // the left, and a mirrored switch reads as on to anyone who checks.
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: value ? Colors.white : _knobOff,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }

  Widget _segmentedLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white54, fontSize: 8.5),
        ),
      );

  Widget _qualitySegments(PoolGraphicsQuality current) {
    final List<(PoolGraphicsQuality, String, String)> items = <(PoolGraphicsQuality, String, String)>[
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

  Widget _segments(List<Widget> children) {
    return Container(
      height: 21,
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1735),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: _edge, width: 1),
      ),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < children.length; i++) ...<Widget>[
            Expanded(child: children[i]),
            if (i != children.length - 1) const SizedBox(width: 2),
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
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? _violet : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : Colors.white54,
            fontSize: 8.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // ---- left column: الحساب والدعم --------------------------------------------

  Widget _accountColumn(PoolSettingsCatalog catalog) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(_t('الحساب والدعم', 'Account & support')),
        const SizedBox(height: 3),
        _accountRow(catalog),
        const SizedBox(height: 3),
        _signOutButton(),
        const SizedBox(height: 2),
        for (final PoolSettingSwitch s in catalog.accountSwitches)
          _switchRow(s, play: false),
        const Spacer(),
        _linkRow(
          key: const ValueKey<String>('settings-privacy'),
          label: _t('سياسة الخصوصية', 'Privacy policy'),
          onTap: () => _openPage(privacy: true),
        ),
        _linkRow(
          key: const ValueKey<String>('settings-terms'),
          label: _t('شروط الاستخدام', 'Terms of use'),
          onTap: () => _openPage(privacy: false),
        ),
        const SizedBox(height: 2),
        GestureDetector(
          key: const ValueKey<String>('settings-delete'),
          onTap: _confirmDelete,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              _t('حذف الحساب', 'Delete account'),
              style: TextStyle(
                color: _danger.withValues(alpha: 0.75),
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        // Two runs, not one: an Arabic label and a Latin version inside a single
        // LTR paragraph reverses the pair, which is how «1.0.0+2 الإصدار» reads
        // backwards on screen.
        Row(
          children: <Widget>[
            Text(
              _t('الإصدار', 'Version'),
              style: const TextStyle(color: Colors.white24, fontSize: 7.5),
            ),
            const SizedBox(width: 3),
            Text(
              catalog.version,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white24, fontSize: 7.5),
            ),
          ],
        ),
      ],
    );
  }

  Widget _accountRow(PoolSettingsCatalog catalog) {
    final String line = catalog.level > 0
        ? '${catalog.playerName} · ${_t('المستوى ${catalog.level}', 'Level ${catalog.level}')}'
        : catalog.playerName;
    return Row(
      children: <Widget>[
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: <Color>[Color(0xFF6D3FD8), Color(0xFF2A1650)]),
            border: Border.all(color: _violet, width: 1.1),
          ),
          child: Text(
            catalog.playerInitial,
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 1),
              Text(
                catalog.signedInWith(widget.currentLanguage),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white38, fontSize: 7.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _signOutButton() {
    return GestureDetector(
      key: const ValueKey<String>('settings-signout'),
      onTap: _confirmSignOut,
      child: Container(
        height: 21,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _edge, width: 1.1),
        ),
        child: Text(
          _t('تسجيل الخروج', 'Sign out'),
          style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }

  Widget _linkRow({required Key key, required String label, required VoidCallback onTap}) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 9),
              ),
            ),
            // RTL: left is the way forward, so the chevron points that way.
            const Icon(Icons.chevron_left_rounded, color: Colors.white24, size: 13),
          ],
        ),
      ),
    );
  }

  // ---- confirmations ---------------------------------------------------------

  Future<bool> _confirm({
    required Key key,
    required String title,
    required String body,
    required String confirmLabel,
    String? cancelLabel,
    double? bodyMaxWidth,
  }) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Directionality(
        textDirection:
            widget.currentLanguage == 'English' ? TextDirection.ltr : TextDirection.rtl,
        child: AlertDialog(
          key: key,
          backgroundColor: _plate,
          title: Text(
            title,
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
          ),
          content: ConstrainedBox(
            // A long warning at the dialog's full width runs as one line that is
            // hard to read in one gulp; this keeps it to a few short lines.
            constraints: BoxConstraints(maxWidth: bodyMaxWidth ?? double.infinity),
            child: Text(
              body,
              style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.6),
            ),
          ),
          actions: <Widget>[
            // No cancel button when the dialog is a warning that commits
            // nothing: an «إلغاء» beside «تمام» would imply «تمام» decides.
            if (cancelLabel != null)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(cancelLabel, style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel, style: const TextStyle(color: _gold, fontSize: 11)),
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
      // A heading, not a question: a question mark promises a yes/no, and
      // nothing here can be answered yes.
      title: _t('حذف الحساب', 'Delete account'),
      body: _t(PoolSettingsCatalog.deleteWarningAr, PoolSettingsCatalog.deleteWarningEn),
      confirmLabel: _t('تمام', 'Got it'),
      bodyMaxWidth: 340,
    );
  }

  /// Privacy and terms are the pages the web app publishes, opened the way the
  /// rest of the app opens them ([AppLinks] owns the addresses). If the platform
  /// refuses the launch, the address is shown so the tap is not dead.
  Future<void> _openPage({required bool privacy}) async {
    final Uri uri = privacy ? AppLinks.privacyPolicy : AppLinks.termsOfService;
    final bool opened = await AppLinks.open(uri);
    if (opened || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => Directionality(
        textDirection:
            widget.currentLanguage == 'English' ? TextDirection.ltr : TextDirection.rtl,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: _plate,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _edge, width: 1.2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                privacy ? _t('سياسة الخصوصية', 'Privacy policy') : _t('شروط الاستخدام', 'Terms of use'),
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              SelectableText(
                uri.toString(),
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: _gold, fontSize: 10),
              ),
              const SizedBox(height: 6),
              Text(
                _t(
                  'الصفحة منشورة على الويب، والمتصفح بيفتحها من نفس العنوان ده.',
                  'The page is published on the web and opens at this address.',
                ),
                style: const TextStyle(color: Colors.white60, fontSize: 9.5, height: 1.5),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF241C46),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _edge, width: 1.1),
                    ),
                    child: Text(
                      _t('تمام', 'Got it'),
                      style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skeleton() {
    Widget block(double width, double height) => Container(
          width: width,
          height: height,
          margin: const EdgeInsets.only(bottom: 5),
          decoration: BoxDecoration(
            color: _skeletonFill,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF262044), width: 1),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: _plate.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _edge, width: 1),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  block(60, 10),
                  for (int i = 0; i < 5; i++) block(double.infinity, 14),
                  block(90, 10),
                  block(double.infinity, 16),
                ],
              ),
            ),
            Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: 10), color: _edge),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  block(90, 10),
                  block(double.infinity, 24),
                  block(double.infinity, 16),
                  block(double.infinity, 14),
                  block(double.infinity, 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
