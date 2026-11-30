import 'package:flutter/material.dart';

import 'socket_service.dart';
import 'voice_room_screen.dart';

class VoiceRoomSetupScreen extends StatefulWidget {
  final String playerName;
  final String currentLanguage;
  final bool isDarkMode;

  const VoiceRoomSetupScreen({
    super.key,
    required this.playerName,
    this.currentLanguage = 'العربية',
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

  bool get _isArabic => widget.currentLanguage == 'العربية';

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
    SocketService.createVoiceRoom(
      roomName: _nameController.text.trim(),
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
          roomName: data['roomName']?.toString() ?? _nameController.text.trim(),
          roomType: data['roomType']?.toString() ?? _roomType,
          isHost: true,
          playerName: widget.playerName,
          initialMembers: _membersFrom(data['members']),
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  void _onRoomError(dynamic message) {
    if (!mounted) return;
    setState(() => _isCreating = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message?.toString() ??
            (_isArabic ? 'حدث خطأ' : 'Something went wrong'))));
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
    if (!mounted || code == null || code['roomCode']!.isEmpty) return;

    setState(() => _isCreating = true);
    SocketService.socket.once('voiceRoomJoined', _onRoomJoined);
    SocketService.socket.once('voiceRoomError', _onRoomError);
    SocketService.joinVoiceRoom(
      roomCode: code['roomCode']!,
      password: code['password']!,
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
        ? const Color(0xFF090A10)
        : const Color(0xFFF7F9FC);
    final textColor = widget.isDarkMode
        ? Colors.white
        : const Color(0xFF172033);
    final mutedColor = widget.isDarkMode ? Colors.white60 : Colors.black54;

    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: Text(_isArabic ? 'إنشاء غرفة صوتية' : 'Create voice room'),
          centerTitle: true,
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              _buildHero(textColor, mutedColor),
              const SizedBox(height: 22),
              OutlinedButton.icon(
                onPressed: _isCreating ? null : _joinRoomDialog,
                icon: const Icon(Icons.login_rounded),
                label: Text(
                  _isArabic ? 'لدي كود غرفة صوتية' : _isArabic ? 'معايا كود غرفة صوتية' : 'I have a voice room code',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF67E8F9),
                  minimumSize: const Size.fromHeight(50),
                  side: BorderSide(
                    color: const Color(0xFF19C5D8).withValues(alpha: .55),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 18),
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
              const SizedBox(height: 14),
              if (!_isPublic) ...[
                _buildField(
                  controller: _passwordController,
                  label: _isArabic ? 'كلمة مرور الغرفة' : 'Room password',
                  hint: _isArabic
                      ? 'مطلوبة للغرفة الخاصة'
                      : 'Required for private rooms',
                  icon: Icons.lock_outline_rounded,
                  textColor: textColor,
                  obscureText: true,
                  validator: (value) => value == null || value.trim().length < 4
                      ? (_isArabic
                            ? 'اكتب باسوورد من 4 أحرف على الأقل'
                            : 'Use at least 4 characters')
                      : null,
                ),
                const SizedBox(height: 22),
              ],
              Text(
                _isArabic ? 'نوع الغرفة' : 'Room type',
                style: TextStyle(
                  color: mutedColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              // Compact tiles instead of a chip row: each mode gets
              // its own icon and a clear selected state.
              LayoutBuilder(
                builder: (context, constraints) {
                  // Three compact tiles on the first row, two on the next,
                  // like the reference layout the player sent.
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
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _isCreating ? null : _createRoom,
                icon: _isCreating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_forward_rounded),
                label: Text(
                  _isArabic ? 'إنشاء ودخول الغرفة' : _isArabic ? 'إنشاء ودخول' : 'Create and enter',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF19C5D8),
                  foregroundColor: const Color(0xFF03151A),
                  minimumSize: const Size.fromHeight(56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  textStyle: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHero(Color textColor, Color mutedColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF163C4A), Color(0xFF152033)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFF54D9E8).withValues(alpha: .28),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: const Color(0xFF19C5D8).withValues(alpha: .18),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.mic_rounded,
              color: Color(0xFF67E8F9),
              size: 30,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isArabic ? 'مساحتك الخاصة' : 'Your own space',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _isArabic
                      ? 'اختار الجو وابدأ الكلام مع أصحابك'
                      : _isArabic ? 'جهّز الجو واتكلم مع أصحابك' : 'Set the mood and talk with friends',
                  style: TextStyle(color: mutedColor, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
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
    const accent = Color(0xFF7C3AED);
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
          child: Row(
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
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
    final labels = <String, String>{
      'Quiz Game': _isArabic ? 'لعبة الأسئلة' : 'Quiz',
      'UNO': 'UNO',
      'Tile Match': _isArabic ? 'مباراة البلاطات' : 'Tile Match',
    };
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
                items: labels.entries
                    .map(
                      (entry) => DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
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
            value: _isPublic,
            onChanged: (value) => setState(() {
              _isPublic = value;
              if (_isPublic) _passwordController.clear();
            }),
            title: Text(
              _isPublic
                  ? (_isArabic ? 'غرفة عامة' : 'Public room')
                  : (_isArabic ? 'غرفة خاصة' : 'Private room'),
              style: TextStyle(color: textColor),
            ),
            subtitle: Text(
              _isArabic
                  ? (_isPublic
                      ? 'تظهر للأصدقاء في قائمة الغرف'
                      : 'لا تظهر إلا بالكود والباسوورد')
                  : (_isPublic
                      ? 'Visible to friends in the rooms list'
                      : 'Only visible with the code or password'),
              style: TextStyle(color: mutedColor),
            ),
            activeThumbColor: const Color(0xFF19C5D8),
            activeTrackColor: const Color(0xFF19C5D8).withValues(alpha: .35),
          ),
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
