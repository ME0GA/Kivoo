import 'package:flutter/material.dart';
import '../../config/app_theme.dart';

import '../../services/firebase_database_service.dart';
import '../../services/socket_service.dart';
import '../tile_match/room_game_picker.dart';
import 'voice_room_screen.dart';
import '../../widgets/app_banner.dart';

class VoiceRoomSetupScreen extends StatefulWidget {
  final String playerName;
  final String currentLanguage;
  final bool isDarkMode;

  const VoiceRoomSetupScreen({
    super.key,
    required this.playerName,
    this.currentLanguage = 'العربية (مصر)',
    this.isDarkMode = true,
  });

  @override
  State<VoiceRoomSetupScreen> createState() => _VoiceRoomSetupScreenState();
}

class _VoiceRoomSetupScreenState extends State<VoiceRoomSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  String _roomType = 'عادي';
  String _gameType = 'Quiz Game';
  int _maxMembers = 2;
  int _gamePlayers = 4;
  bool _isPublic = true;
  bool _isCreating = false;

  @override
  void initState() {
    super.initState();
    // اسم الغرفة ييجي جاهز «اسم اللاعب room»، ويفضل قابل للتعديل.
    final playerName = widget.playerName.trim();
    if (playerName.isNotEmpty) {
      _nameController.text = playerName + ' room';
    }
  }

  bool get _isArabic => widget.currentLanguage != 'English';

  String _tr3(String eg, String sa, String en) {
    final l = widget.currentLanguage;
    if (l == 'English') return en;
    if (l == 'العربية (السعودية)') return sa;
    return eg;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _createRoom() {
    if (!(_formKey.currentState?.validate() ?? false) || _isCreating) return;

    setState(() => _isCreating = true);
    SocketService.socket.once('voiceRoomCreated', _onRoomCreated);
    SocketService.socket.once('voiceRoomError', _onRoomError);
    // KIVOO_SECFIX (S16): room names go through the shared sanitizer
    // (control/bidi marks stripped, capped at 40 chars).
    SocketService.createVoiceRoom(
      roomName: cleanText(_nameController.text, maxLength: 40),
      roomType: _roomType,
      password: _passwordController.text,
      playerName: widget.playerName,
      maxMembers: _maxMembers,
      isPublic: _isPublic,
      gameType: _gameType,
      gamePlayers: _gamePlayers,
    );
  }

  void _onRoomCreated(dynamic rawData) {
    if (!mounted) return;
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final roomCode = data['roomCode']?.toString() ?? '';
    if (roomCode.isEmpty) {
      _onRoomError(_isArabic ? 'لم يصل كود الغرفة' : 'Room code is missing');
      return;
    }
    Navigator.of(context).pushReplacement(
      VoiceRoomRoute(
        builder: (_) => VoiceRoomScreen(
          roomCode: roomCode,
          roomName: data['roomName']?.toString() ??
              cleanText(_nameController.text, maxLength: 40),
          roomType: data['roomType']?.toString() ?? _roomType,
          isHost: true,
          playerName: widget.playerName,
          initialMembers: _membersFrom(data['members']),
          initialMusicEnabled: data['musicEnabled'] == true,
          initialMusicVolume: (data['musicVolume'] as num?)?.toDouble() ?? 0.8,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  void _onRoomError(dynamic message) {
    if (!mounted) return;
    setState(() => _isCreating = false);
    AppBanner.show(context, message?.toString() ??
            (_isArabic ? 'حدث خطأ' : 'Something went wrong'), type: AppBannerType.error);
  }

  Future<void> _joinRoomDialog() async {
    final codeController = TextEditingController();
    final passwordController = TextEditingController();
    final code = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isArabic ? 'الانضمام لغرفة صوتية' : 'Join voice room'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeController,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: _isArabic ? 'كود الغرفة' : 'Room code',
              ),
            ),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: _isArabic ? 'الباسوورد' : 'Password',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, {
              'roomCode': codeController.text.trim(),
              'password': passwordController.text,
            }),
            child: Text(_isArabic ? 'انضمام' : 'Join'),
          ),
        ],
      ),
    );
    codeController.dispose();
    passwordController.dispose();
    final roomCode = code?['roomCode']?.toString() ?? '';
    if (!mounted || roomCode.isEmpty) return;

    setState(() => _isCreating = true);
    SocketService.socket.once('voiceRoomJoined', _onRoomJoined);
    SocketService.socket.once('voiceRoomError', _onRoomError);
    SocketService.joinVoiceRoom(
      roomCode: roomCode,
      password: (code?['password'] ?? '').toString(),
      playerName: widget.playerName,
    );
  }

  void _onRoomJoined(dynamic rawData) {
    if (!mounted) return;
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final roomCode = data['roomCode']?.toString() ?? '';
    if (roomCode.isEmpty) {
      _onRoomError(_isArabic ? 'لم يصل كود الغرفة' : 'Room code is missing');
      return;
    }
    Navigator.of(context).pushReplacement(
      VoiceRoomRoute(
        builder: (_) => VoiceRoomScreen(
          roomCode: roomCode,
          roomName:
              data['roomName']?.toString() ??
              (_isArabic ? 'غرفة صوتية' : 'Voice room'),
          roomType: data['roomType']?.toString() ?? 'عادي',
          isHost: false,
          playerName: widget.playerName,
          initialMembers: _membersFrom(data['members']),
          initialMusicEnabled: data['musicEnabled'] == true,
          initialMusicVolume: (data['musicVolume'] as num?)?.toDouble() ?? 0.8,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _membersFrom(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((member) => Map<String, dynamic>.from(member))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final background = widget.isDarkMode
        ? KivooTheme.scaffoldDark
        : const Color(0xFFF7F9FC);
    final textColor = widget.isDarkMode
        ? Colors.white
        : KivooTheme.inkLight;
    final mutedColor = widget.isDarkMode ? Colors.white60 : Colors.black54;

    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      // الفورم حوالين الـ Scaffold كله عشان زرار التأكيد اللي تحت يفضل بيفاليديت.
      child: Form(
        key: _formKey,
        child: Scaffold(
          backgroundColor: background,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: Text(_isArabic ? 'إنشاء غرفة صوتية' : 'Create voice room'),
            centerTitle: true,
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            children: [
              // الاسم أول حاجة تحت العنوان.
              _buildField(
                controller: _nameController,
                showClear: true,
                label: _isArabic ? 'اسم الغرفة' : 'Room name',
                hint: _isArabic ? 'مثال: سهرة الأصدقاء' : 'Friends night',
                icon: Icons.title_rounded,
                textColor: textColor,
                validator: (value) => value == null || value.trim().length < 2
                    ? (_isArabic ? 'اكتب اسم الغرفة' : 'Enter a room name')
                    : null,
              ),
              const SizedBox(height: 20),
              Text(
                _isArabic ? 'نوع الغرفة' : 'Room type',
                style: TextStyle(color: mutedColor, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final tileWidth = (constraints.maxWidth - 20) / 3;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _typeTile('عادي', Icons.people_alt_rounded, _isArabic ? 'عادي' : 'Normal', textColor, mutedColor, tileWidth),
                      _typeTile('الموسيقى', Icons.music_note_rounded, _isArabic ? 'موسيقى' : 'Music', textColor, mutedColor, tileWidth),
                      _typeTile('الألعاب', Icons.sports_esports_rounded, _isArabic ? 'ألعاب' : 'Games', textColor, mutedColor, tileWidth),
                      _typeTile('تعـارف', Icons.favorite_rounded, _isArabic ? 'اجتماعي' : 'Social', textColor, mutedColor, tileWidth),
                      _typeTile('مزاد', Icons.campaign_rounded, _isArabic ? 'مزاد' : 'Auction', textColor, mutedColor, tileWidth),
                    ],
                  );
                },
              ),
              if (_roomType == 'الألعاب') ...[
                const SizedBox(height: 18),
                _buildGameChoice(textColor, mutedColor),
              ],
              const SizedBox(height: 22),
              _buildSettingsCard(textColor, mutedColor),
              const SizedBox(height: 10),
              // كود الغرفة بقى لينك صغير تحت بدل زرار كبير فوق.
              Center(
                child: TextButton.icon(
                  onPressed: _isCreating ? null : _joinRoomDialog,
                  icon: const Icon(Icons.key_rounded, size: 16),
                  label: Text(
                    _tr3('معايا كود غرفة', 'معي كود غرفة', 'I have a room code'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: KivooTheme.cyanPale,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  ),
                ),
              ),
            ],
          ),
          // زرار التأكيد ثابت في آخر الشاشة.
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: FilledButton.icon(
              onPressed: _isCreating ? null : _createRoom,
              icon: _isCreating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward_rounded),
              label: Text(_isArabic ? 'إنشاء ودخول الغرفة' : 'Create and enter'),
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.cyanBright,
                foregroundColor: KivooTheme.tealInk,
                minimumSize: const Size.fromHeight(56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                textStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required Color textColor,
    String? Function(String?)? validator,
    bool obscureText = false,
    bool showClear = false,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      validator: validator,
      style: TextStyle(color: textColor),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
        suffixIcon: showClear
            ? IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  controller.clear();
                  setState(() {});
                },
              )
            : null,
        filled: true,
        fillColor: widget.isDarkMode
            ? Colors.white.withValues(alpha: .07)
            : Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  /// One room mode tile: a round icon badge and the mode name, in our purple
  /// instead of the old chip row.
  Widget _typeTile(
    String type,
    IconData icon,
    String english,
    Color textColor,
    Color mutedColor,
    double width,
  ) {
    final selected = _roomType == type;
    final title = _isArabic ? type : english;
    const accent = KivooTheme.glassViolet;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _roomType = type),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected
                ? accent.withValues(alpha: .18)
                : (widget.isDarkMode
                      ? Colors.white.withValues(alpha: .06)
                      : Colors.white),
            border: Border.all(
              color: selected ? accent : Colors.white24,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? accent : accent.withValues(alpha: .12),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: selected ? Colors.white : accent,
                ),
              ),
              const SizedBox(height: 8),
              // الأيقونة فوق والاسم تحتها بخط صغير مقروء، بدون نقاط قص.
              SizedBox(
                height: 16,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    title,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

  Widget _buildGameChoice(Color textColor, Color mutedColor) {
    // One shared list with the room picker (m2): the same four games the
    // lobby can actually launch.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? Colors.white.withValues(alpha: .06)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.sports_esports_rounded, color: mutedColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _isArabic ? 'اللعبة داخل الغرفة' : 'Game in this room',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              DropdownButton<String>(
                value: _gameType,
                underline: const SizedBox(),
                items: kRoomGameChoices
                    .map(
                      (game) => DropdownMenuItem(
                        value: game['id']!,
                        child: Text(
                          _isArabic ? game['ar']! : game['en']!,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) =>
                    setState(() => _gameType = value ?? 'Quiz Game'),
              ),
            ],
          ),
          Divider(color: Colors.white.withValues(alpha: .08), height: 1),
          Row(
            children: [
              Icon(Icons.groups_rounded, color: mutedColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _isArabic ? 'عدد اللاعبين في اللعبة' : 'Players in the game',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              DropdownButton<int>(
                value: _gamePlayers,
                underline: const SizedBox(),
                items: [2, 3, 4, 5, 6, 7, 8]
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text('$value')),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _gamePlayers = value ?? 4),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard(Color textColor, Color mutedColor) {
    return Container(
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? Colors.white.withValues(alpha: .06)
            : Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          SwitchListTile.adaptive(
            // المفتاح بيمثل «خاص»: مفعّل = غرفة خاصة، مقفول = عامة.
            value: !_isPublic,
            onChanged: (value) => setState(() {
              _isPublic = !value;
              if (_isPublic) _passwordController.clear();
            }),
            title: Text(
              !_isPublic
                  ? (_isArabic ? 'غرفة خاصة' : 'Private room')
                  : (_isArabic ? 'غرفة عامة' : 'Public room'),
              style: TextStyle(color: textColor),
            ),
            subtitle: Text(
              _isArabic
                  ? (!_isPublic
                      ? 'مش بتظهر غير بالكود والباسوورد'
                      : 'تظهر للكل في قائمة الغرف')
                  : (!_isPublic
                      ? 'Only visible with the code or password'
                      : 'Visible to everyone in the rooms list'),
              style: TextStyle(color: mutedColor),
            ),
            activeThumbColor: KivooTheme.cyanBright,
            activeTrackColor: KivooTheme.cyanBright.withValues(alpha: .35),
          ),
          // الباسوورد في الغرفة الخاصة بس، وساعتها إجباري.
          if (!_isPublic) ...[
            Divider(color: Colors.white.withValues(alpha: .08), height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded, color: mutedColor, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _passwordController,
                      obscureText: true,
                      style: TextStyle(color: textColor, fontSize: 14),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: _isArabic
                            ? 'كلمة مرور الغرفة (إجباري)'
                            : 'Room password (required)',
                        hintStyle: TextStyle(color: mutedColor, fontSize: 13),
                        border: InputBorder.none,
                      ),
                      validator: (value) {
                        final v = (value ?? '').trim();
                        if (v.length < 4) {
                          return _isArabic
                              ? 'اكتب باسوورد من 4 أحرف على الأقل'
                              : 'Use at least 4 characters';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
          Divider(color: Colors.white.withValues(alpha: .08), height: 1),
          ListTile(
            leading: Icon(Icons.groups_rounded, color: mutedColor),
            title: Text(
              _isArabic ? 'عدد الأعضاء' : _isArabic ? 'الأعضاء' : 'Members',
              style: TextStyle(color: textColor),
            ),
            trailing: DropdownButton<int>(
              value: _maxMembers,
              underline: const SizedBox(),
              items: [2, 3, 4, 5, 6, 7, 8, 9, 10]
                  .map(
                    (value) =>
                        DropdownMenuItem(value: value, child: Text('$value')),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _maxMembers = value ?? 2),
            ),
          ),
        ],
      ),
    );
  }
}

