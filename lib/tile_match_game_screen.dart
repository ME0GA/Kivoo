import 'dart:math';
import 'package:flutter/material.dart';
import 'socket_service.dart';

class TileMatchGameScreen extends StatefulWidget {
  final String roomCode;
  final List<dynamic> initialPlayers;
  final bool isHost;
  final String currentLanguage;
  final bool isDarkMode;

  const TileMatchGameScreen({
    super.key,
    this.roomCode = '',
    this.initialPlayers = const [],
    this.isHost = false,
    required this.currentLanguage,
    required this.isDarkMode,
  });

  @override
  State<TileMatchGameScreen> createState() => _TileMatchGameScreenState();
}

class _TileMatchGameScreenState extends State<TileMatchGameScreen> {
  static const int boardSize = 7;

  static const List<List<String>> _themePools = [
    [
      '🍋',
      '🍎',
      '🍇',
      '🍉',
      '🍓',
      '🍊',
      '🍏',
      '🥕',
      '🌽',
      '🍅',
      '🥒',
      '💖',
      '👗',
      '🧤',
      '🧵',
      '🎀',
    ],
    [
      '🍉',
      '🍓',
      '🍏',
      '🍊',
      '🍋',
      '🥕',
      '🥬',
      '🌶️',
      '🍅',
      '🍠',
      '💜',
      '💙',
      '🩷',
      '🧣',
      '👠',
      '🎁',
    ],
    [
      '🍎',
      '🍊',
      '🍇',
      '🍍',
      '🍉',
      '🍓',
      '🥥',
      '🥑',
      '🍐',
      '🧊',
      '💎',
      '💖',
      '👗',
      '🧤',
      '🧵',
      '✨',
    ],
    [
      '🍋',
      '🍏',
      '🍓',
      '🍑',
      '🥭',
      '🍉',
      '🌽',
      '🥒',
      '🥬',
      '🍅',
      '🧸',
      '🎀',
      '💗',
      '💚',
      '🧣',
      '👒',
    ],
  ];

  late List<List<String>> _board;
  late List<String> _tray;
  late List<String> _currentTheme;
  final List<String> _collection = [];
  final List<_PlayerState> _players = [
    const _PlayerState(name: 'أنت', avatar: '😎', progress: 68),
    const _PlayerState(name: 'سارة', avatar: '🧑‍🎨', progress: 52),
    const _PlayerState(name: 'مروان', avatar: '🧑‍💻', progress: 41),
    const _PlayerState(name: 'لينا', avatar: '👩‍🚀', progress: 74),
  ];

  String? _selectedSlot;
  String? _selectedTrayItem;
  int _score = 0;
  int _combo = 0;
  int _turns = 0;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _resetBoard();
    _setupSocketListeners();
  }

  void _resetBoard() {
    _currentTheme = List<String>.from(
      _themePools[Random().nextInt(_themePools.length)],
    );
    _board = List.generate(
      boardSize,
      (_) => List.generate(boardSize, (_) => _randomItem()),
    );
    _tray = List.generate(6, (_) => _randomItem());
    _collection.clear();
    _score = 0;
    _combo = 0;
    _turns = 0;
    _selectedSlot = null;
    _selectedTrayItem = null;
  }

  String _randomItem() => _currentTheme[Random().nextInt(_currentTheme.length)];

  void _setupSocketListeners() {
    SocketService.socket.off('tileMatchState');
    SocketService.socket.off('tileMatchActionResult');
    SocketService.socket.off('tileMatchError');

    SocketService.socket.on('tileMatchState', (data) {
      if (!mounted || data is! Map) return;
      final boxes = data['boxes'];
      if (boxes is List) {
        setState(() {
          _collection.clear();
          for (final item in boxes.expand(
            (e) => e is List ? e : const <dynamic>[],
          )) {
            _collection.add(item.toString());
          }
        });
      }
    });

    SocketService.socket.on('tileMatchActionResult', (data) {
      if (!mounted || data is! Map) return;
      final message = (data['message'] ?? 'Updated').toString();
      _showMessage(message);
    });

    SocketService.socket.on('tileMatchError', (data) {
      if (!mounted) return;
      final message =
          (data is Map ? (data['message'] ?? 'Error') : data ?? 'Error')
              .toString();
      _showMessage(message);
    });
  }

  void _emitSocketAction(String action, {String? item, int? targetIndex}) {
    if (widget.roomCode.isEmpty) return;
    SocketService.socket.emit('tileMatchAction', {
      'roomCode': widget.roomCode,
      'action': action,
      'playerId': SocketService.myPlayerId,
      'item': item,
      'targetIndex': targetIndex,
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  int _countBoardMatches(String item) {
    var count = 0;
    for (final row in _board) {
      for (final value in row) {
        if (value == item) count++;
      }
    }
    return count;
  }

  int _countTrayMatches(String item) =>
      _tray.where((value) => value == item).length;

  void _fillBoard() {
    for (int row = 0; row < boardSize; row++) {
      for (int col = 0; col < boardSize; col++) {
        if (_board[row][col].isEmpty) {
          _board[row][col] = _randomItem();
        }
      }
    }
  }

  void _onBoardTap(int row, int col) {
    if (_isBusy) return;
    final item = _board[row][col];
    if (item.isEmpty) return;
    _tryMatchTriplet(item);
  }

  void _tryMatchTriplet(String item) {
    final boardCount = _countBoardMatches(item);
    final trayCount = _countTrayMatches(item);
    final totalMatches = boardCount + trayCount;

    if (totalMatches < 3) {
      setState(() => _selectedSlot = 'board');
      _showMessage('تحتاج 3 عناصر متطابقة على الأقل');
      return;
    }

    _isBusy = true;

    setState(() {
      final boardToRemove = <_Point>[];
      for (int row = 0; row < boardSize; row++) {
        for (int col = 0; col < boardSize; col++) {
          if (_board[row][col] == item && boardToRemove.length < 3) {
            boardToRemove.add(_Point(row, col));
          }
        }
      }

      for (final point in boardToRemove) {
        _board[point.row][point.col] = '';
      }

      final trayToRemove = min(3, trayCount);
      var removedFromTray = 0;
      for (
        int i = _tray.length - 1;
        i >= 0 && removedFromTray < trayToRemove;
        i--
      ) {
        if (_tray[i] == item) {
          _tray.removeAt(i);
          removedFromTray++;
        }
      }

      while (_tray.length < 6) {
        _tray.add(_randomItem());
      }

      _fillBoard();
      _score += 30 + (totalMatches * 12) + (_combo * 10);
      _combo += 1;
      _turns += 1;
      _selectedSlot = null;
      _selectedTrayItem = null;
    });

    _showMessage('تمت إزالة 3 $item من اللوحة والشريط');

    Future.delayed(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() => _isBusy = false);
    });
  }

  void _selectTrayItem(String item) {
    final totalMatches = _countBoardMatches(item) + _countTrayMatches(item);
    if (totalMatches < 3) {
      _showMessage('لا يوجد 3 عناصر متطابقة للتنظيف');
      return;
    }

    setState(() {
      _selectedSlot = 'tray';
      _selectedTrayItem = item;
    });
    _tryMatchTriplet(item);
  }

  void _sendSelectedItemToPlayer(int targetIndex) {
    if (_selectedTrayItem == null) {
      _showMessage('اختر عنصر من الشريط أولاً');
      return;
    }

    final item = _selectedTrayItem!;
    _tray.remove(item);
    if (_tray.length < 6) {
      _tray.add(_randomItem());
    }

    _collection.add(item);
    _score += 25;

    setState(() {
      _selectedTrayItem = null;
      _selectedSlot = null;
    });

    _emitSocketAction('send_item', item: item, targetIndex: targetIndex);
    _showMessage('تم إرسال $item إلى ${_players[targetIndex].name}');
  }

  void _onLeaveRoom() {
    if (widget.roomCode.isNotEmpty) {
      SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
    }
  }

  @override
  void dispose() {
    SocketService.socket.off('tileMatchState');
    SocketService.socket.off('tileMatchActionResult');
    SocketService.socket.off('tileMatchError');
    super.dispose();
  }

  Widget _buildPlayerRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cardWidth = (width / 4) - 10;

        return SizedBox(
          height: 94,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount: _players.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final player = _players[index];
              final isActive = index == 0;
              return Container(
                width: cardWidth.clamp(70.0, 96.0),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                decoration: BoxDecoration(
                  color: isActive
                      ? const Color(0xFF8B5CF6).withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isActive
                        ? const Color(0xFF8B5CF6)
                        : Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      child: Text(
                        player.avatar,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      player.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: widget.isDarkMode
                            ? Colors.white
                            : Colors.black87,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${player.progress}%',
                      style: const TextStyle(
                        color: Color(0xFFFBBF24),
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildBoard() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boardSide = constraints.maxWidth;
        return Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: widget.isDarkMode
                ? const Color(0xFF121420).withValues(alpha: 0.9)
                : const Color(0xFFF4EBC9),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: widget.isDarkMode
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.brown.withValues(alpha: 0.2),
            ),
          ),
          child: SizedBox(
            width: boardSide,
            height: boardSide,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: boardSize * boardSize,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: boardSize,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 1,
              ),
              itemBuilder: (context, index) {
                final row = index ~/ boardSize;
                final col = index % boardSize;
                final item = _board[row][col];
                final selected = _selectedSlot == '$row:$col';

                return GestureDetector(
                  onTap: () => _onBoardTap(row, col),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: selected
                          ? const Color(0xFF22C55E).withValues(alpha: 0.2)
                          : const Color(0xFF8B5CF6).withValues(alpha: 0.06),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFF22C55E)
                            : Colors.white.withValues(alpha: 0.08),
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        item.isEmpty ? ' ' : item,
                        style: TextStyle(fontSize: boardSide / 18),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildTray() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? const Color(0xFF171A2B).withValues(alpha: 0.9)
            : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.32),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                widget.currentLanguage == 'العربية' ? 'الشريط السفلي' : 'Tray',
                style: TextStyle(
                  color: widget.isDarkMode ? Colors.white : Colors.black87,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Score: $_score',
                    style: const TextStyle(
                      color: Color(0xFFFBBF24),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    'Turns: $_turns',
                    style: TextStyle(
                      color: widget.isDarkMode
                          ? Colors.grey[300]
                          : Colors.grey[700],
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: _tray.map((item) {
              final selected = _selectedTrayItem == item;
              return GestureDetector(
                onTap: () => _selectTrayItem(item),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.15)
                        : const Color(0xFF2D3748).withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFFF59E0B)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Center(
                    child: Text(item, style: const TextStyle(fontSize: 24)),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildCollectionBar() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? const Color(0xFF111827).withValues(alpha: 0.9)
            : Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.currentLanguage == 'العربية'
                ? 'منطقة التجميع'
                : 'Collection Zone',
            style: TextStyle(
              color: widget.isDarkMode ? Colors.white : Colors.black87,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _collection.isEmpty
                ? [
                    Text(
                      widget.currentLanguage == 'العربية'
                          ? 'لا توجد عناصر بعد'
                          : 'No items yet',
                      style: TextStyle(
                        color: widget.isDarkMode
                            ? Colors.grey[400]
                            : Colors.grey[600],
                      ),
                    ),
                  ]
                : _collection
                      .map(
                        (item) => Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: Text(
                              item,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                        ),
                      )
                      .toList(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark =
        widget.isDarkMode || Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _onLeaveRoom();
        }
      },
      child: Directionality(
        textDirection: widget.currentLanguage == 'العربية'
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: isDark
              ? const Color(0xFF090B15)
              : const Color(0xFFF6EDD9),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              onPressed: () {
                _onLeaveRoom();
                Navigator.pop(context);
              },
              icon: const Icon(Icons.arrow_back_ios_new_rounded),
              color: textColor,
            ),
            title: Text(
              widget.currentLanguage == 'العربية'
                  ? 'مباراة البلاطات'
                  : 'Tile Match',
              style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
            ),
            centerTitle: true,
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final content = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildPlayerRow(),
                  const SizedBox(height: 12),
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth,
                      ),
                      child: _buildBoard(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildTray(),
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Text(
                        widget.currentLanguage == 'العربية'
                            ? 'إرسال إلى:'
                            : 'Send to:',
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      ...List.generate(3, (index) {
                        final player = _players[index + 1];
                        return ElevatedButton(
                          onPressed: () => _sendSelectedItemToPlayer(index + 1),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF22C55E),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(player.name),
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildCollectionBar(),
                ],
              );

              return SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: content,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PlayerState {
  final String name;
  final String avatar;
  final int progress;

  const _PlayerState({
    required this.name,
    required this.avatar,
    required this.progress,
  });
}

class _Point {
  final int row;
  final int col;

  const _Point(this.row, this.col);

  bool isValid(int rows, int cols) =>
      row >= 0 && row < rows && col >= 0 && col < cols;

  @override
  bool operator ==(Object other) =>
      other is _Point && other.row == row && other.col == col;

  @override
  int get hashCode => Object.hash(row, col);
}
