import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/ai.dart';
import '../engine/model.dart';
import '../game/controller.dart';
import '../profile.dart';
import 'effects.dart';
import 'notice.dart';
import 'scoreboard.dart';
import 'table.dart';
import 'theme.dart';

String typeLabel(String t) {
  if (t == 'human') return 'Human';
  if (t == 'remote') return 'Online';
  return kPersonas[t]?.title ?? 'Computer';
}

const _kindHelp = {
  'freeze': 'They leave the round with the points they have now.',
  'neg': 'Their round points flip to negative.',
  'flip3': 'They must draw 3 cards in a row.',
  'give': 'You already hold one, so this one goes to another player.',
  'minus': 'These points come off their round.',
  'div2': 'Their number cards count for half.',
  'onemore': 'They draw one card, then must stop.',
  'steal': 'Then choose which of their cards to take.',
  'swap': 'Your lowest number for their highest.',
};

class GameScreen extends StatefulWidget {
  final GameController controller;
  final String? myClientId;

  /// The solo daily challenge: fixed rounds, score goes to the profile.
  final bool daily;
  const GameScreen({super.key, required this.controller, this.myClientId, this.daily = false});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  GameController get ctl => widget.controller;

  // An action card that resolved by itself is shown briefly so nobody misses it.
  int? _seenCard;
  int _seenEvent = -1;

  // Floating +12 / −8 over a seat when its round points change.
  final Map<int, int> _prevVal = {};
  final Map<int, List<int>> _float = {};
  int _floatKey = 0;
  int _floatRound = -1;

  // Stats are recorded once per round, for the one player on this device.
  bool _roundRecorded = false;
  bool _wasNegative = false;

  int? _mySeat(GameState s) {
    final me = widget.myClientId;
    if (me != null) {
      final i = s.players.indexWhere((p) => p.clientId == me);
      return i < 0 ? null : i;
    }
    final humans = [for (var i = 0; i < s.players.length; i++) if (s.players[i].type == 'human') i];
    return humans.length == 1 ? humans.first : null;
  }

  void _record(GameState s) {
    final playing = s.phase == 'deal' || s.phase == 'play';
    final me = _mySeat(s);
    if (me != null && s.players[me].total < 0) _wasNegative = true;
    if (playing) {
      _roundRecorded = false;
      return;
    }
    if (_roundRecorded || me == null) return;
    _roundRecorded = true;
    final mine = s.results.where((r) => r.player == me).toList();
    if (mine.isEmpty) return;
    final r = mine.first;
    final fresh = <String>[
      ...Profile.I.recordRound(
        points: r.value,
        bust: r.status == PStatus.bust,
        seven: r.status != PStatus.bust && s.players[me].hand.nums.length >= 7,
      ),
    ];
    if (s.phase == 'gameOver') {
      fresh.addAll(widget.daily
          ? Profile.I.recordDaily(s.players[me].total)
          : Profile.I.recordGame(won: s.winner == me, wasNegative: _wasNegative));
      _wasNegative = false;
    }
    if (fresh.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Achievement unlocked: ${fresh.join(', ')}  (+${fresh.length * 25} coins)')));
      });
    }
  }

  // The strip at the top that says what just happened.
  Notice? _notice;
  Timer? _noticeTimer;

  // The action card last waiting for a target, and the newest log line then,
  // to find the line that says how it was played.
  Decision? _lastPick;
  String? _lastLog;

  // How long the table has been waiting on the same decision.
  int _waitVersion = -1;
  DateTime _waitSince = DateTime.now();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    ctl.addListener(_onState);
    // Redraw once a second only while a turn timer is counting down, or while
    // the host may need the "not responding?" button. Otherwise leave the
    // table alone so animations are not interrupted by a full rebuild.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (ctl.secondsLeft != null || ctl.canTakeOverSeats)) setState(() {});
    });
  }

  @override
  void dispose() {
    ctl.removeListener(_onState);
    _noticeTimer?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  void _show(GameCard card, String title, String line, {bool bad = false, int ms = 2200}) {
    _noticeTimer?.cancel();
    _notice = Notice(key: ValueKey('$title$line'), card: card, title: title, line: line, bad: bad);
    _noticeTimer = Timer(Duration(milliseconds: ms), () {
      if (mounted) setState(() => _notice = null);
    });
    if (mounted) setState(() {});
  }

  /// The log line written when the last action card was played.
  String? _played(GameState s) {
    final old = _lastLog;
    if (old == null) return null;
    final i = s.log.indexOf(old);
    return i > 0 ? s.log[i - 1] : null;
  }

  void _onState() {
    final s = ctl.state;
    if (s == null) return;
    if (s.version != _waitVersion) {
      _waitVersion = s.version;
      _waitSince = DateTime.now();
    }
    if (s.phase == 'deal' || s.phase == 'play') {
      if (s.round != _floatRound) _float.clear();
      for (var i = 0; i < s.players.length; i++) {
        final v = scoreOf(s.players[i].hand).value;
        final old = _prevVal[i];
        if (old != null && old != v && s.round == _floatRound) _float[i] = [v - old, ++_floatKey];
        _prevVal[i] = v;
      }
      _floatRound = s.round;
    }
    _record(s);
    final d = s.pending;
    final was = _lastPick;
    final played = was != null && was.card!.id != d?.card?.id ? _played(s) : null;
    _lastPick = d != null && d.type == DType.target && d.card != null ? d : null;
    _lastLog = s.log.isEmpty ? null : s.log.first;
    if (s.lastCardId != null && s.lastCardId != _seenCard) HapticFeedback.selectionClick();
    // A bust, or a duplicate that Second Chance absorbed.
    if (s.evId != _seenEvent) {
      final fresh = _seenEvent != -1 || s.evId == 1;
      _seenEvent = s.evId;
      if (fresh && s.evId > 0 && s.evType != null && s.evPlayer < s.players.length) {
        _seenCard = s.lastCardId;
        final name = s.players[s.evPlayer].name;
        final dup = GameCard(-100 - s.evId, CardType.num, s.evValue);
        if (s.evType == 'saved') {
          _show(dup, 'Duplicate ${s.evValue}', 'Second Chance saved $name. Both cards are discarded.', ms: 2800);
        } else if (s.evType == 'bust') {
          HapticFeedback.heavyImpact();
          _show(dup, 'Bust', '$name drew a second ${s.evValue}.', bad: true);
        } else if (s.evType == 'seven') {
          _show(GameCard(-900 - s.evId, CardType.add, 15), 'Seven numbers', '$name gets 15 extra points.');
        } else if (s.evType == 'shield') {
          _show(GameCard(-900 - s.evId, CardType.shield), 'Blocked', played ?? "$name's Shield stopped it.");
        }
        return;
      }
    }
    if (played != null) {
      _seenCard = s.lastCardId;
      _show(was!.card!, was.card!.label, played, ms: 2600);
      return;
    }
    final id = s.lastCardId;
    if (id == null || id == _seenCard) return;
    _seenCard = id;
    if (d != null && d.type == DType.target && d.card?.id == id) return; // shown while they choose
    for (final p in s.players) {
      for (final c in [...p.hand.acts, ...p.hand.mods]) {
        if (c.id == id && (c.isAction || c.t == CardType.x2)) {
          _show(c, c.label, c.t == CardType.x2 ? '${p.name} doubles their numbers.' : '${p.name} drew it.');
          return;
        }
      }
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave the game?'),
        content: const Text('The current scores will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep playing')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Leave')),
        ],
      ),
    );
    if (ok == true && mounted) {
      ctl.leave();
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        body: TableBg(
          child: SafeArea(child: ListenableBuilder(
            listenable: ctl,
            builder: (context, _) {
              final s = ctl.state;
              if (s == null) {
                return Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(ctl.connectionNote ?? 'Waiting for the host…'),
                  ]),
                );
              }
              final playing = s.phase == 'deal' || s.phase == 'play';
              final d = s.pending;
              final asking = playing && d != null && d.type == DType.target && d.card != null;
              final mine = asking && ctl.canControl(d.player);
              Widget notice = const SizedBox.shrink(key: ValueKey('quiet'));
              if (_notice != null) {
                notice = _notice!;
              } else if (asking && !mine) {
                notice = Notice(
                  key: ValueKey('wait${d.card!.id}'),
                  card: d.card!,
                  title: d.card!.label,
                  line: '${s.players[d.player].name} is choosing a player…',
                );
              }
              return Stack(children: [
                Column(children: [
                  _topBar(s),
                  Scoreboard(state: s, myClientId: widget.myClientId),
                  const SizedBox(height: 8),
                  Expanded(child: _table(s)),
                  _bottom(s),
                ]),
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: mine
                        ? TargetPicker(
                            key: ValueKey('pick${d.card!.id}'),
                            state: s,
                            decision: d,
                            help: _kindHelp[d.kind],
                            onPick: (target, [card]) => ctl.act(d.player, 'target', target: target, card: card),
                          )
                        : const SizedBox.shrink(key: ValueKey('none')),
                  ),
                ),
                if (!mine)
                  Positioned(
                    left: 8,
                    right: 8,
                    top: 4,
                    child: IgnorePointer(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: notice,
                      ),
                    ),
                  ),
              ]);
            },
          )),
        ),
      ),
    );
  }

  static const _emotes = ['😂', '😱', '🔥', '😈', '👏', '😭'];
  static const _phrases = ['One more!', 'Stop now!', 'Nooo!', 'Nice one!', 'Ouch!', 'Too easy'];

  void _openEmotes() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: C.felt2,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (final e in [..._emotes, ..._phrases])
              OutlinedButton(
                onPressed: () {
                  ctl.sendEmote(e);
                  Navigator.pop(sheet);
                },
                child: Text(e, style: TextStyle(fontSize: e.length <= 2 ? 26 : 15)),
              ),
          ]),
        ),
      ),
    );
  }

  // ---------------- top ----------------

  Widget _topBar(GameState s) {
    Widget stat(String v, String l) => Row(crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic, children: [
          Text(l, style: const TextStyle(fontSize: 12, color: C.inkSoft)),
          const SizedBox(width: 4),
          Text(v, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, fontFeatures: figures)),
        ]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
      child: Row(children: [
        // Shrinks to fit: with a room code this is wider than a phone.
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(children: [
              const Text('1More', style: TextStyle(color: C.saffron, fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(width: 12),
              stat(s.maxRounds > 0 ? '${s.round}/${s.maxRounds}' : '${s.round}', 'Round'),
              if (s.maxRounds == 0) ...[
                const SizedBox(width: 12),
                stat('${s.target}', 'Target'),
              ],
              if (ctl.roomCode != null) ...[
                const SizedBox(width: 12),
                stat(ctl.roomCode!, 'Room'),
              ],
            ]),
          ),
        ),
        if (ctl.connectionNote != null)
          Flexible(
            child: Text(ctl.connectionNote!,
                overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.coral, fontSize: 12)),
          ),
        if (ctl.canEmote)
          IconButton(
              onPressed: _openEmotes, icon: const Icon(Icons.emoji_emotions_outlined), tooltip: 'React'),
        IconButton(onPressed: _confirmLeave, icon: const Icon(Icons.close), tooltip: 'Leave game'),
      ]),
    );
  }

  // ---------------- the table: seats round a felt top ----------------

  Widget _table(GameState s) {
    return Column(children: [
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth <= 0 || box.maxHeight <= 0) return const SizedBox.shrink();
          final n = s.players.length;
          final bottom = _mySeat(s) ?? 0;
          final size = box.biggest * tableZoom(box.biggest, n);
          final w = size.width, h = size.height;
          final portrait = w < h;
          final seats = seatRects(size, n, bottom);
          final deckW = (min(w, h) * 0.11).clamp(34.0, 58.0).toDouble();
          final deck = Offset(w * 0.5, h * (portrait ? 0.5 : 0.46));
          final table = Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: w * (portrait ? 0.07 : 0.06),
                  vertical: h * (portrait ? 0.06 : 0.09),
                ),
                child: const RepaintBoundary(child: PokerTable()),
              ),
            ),
            Positioned(
              left: deck.dx - (deckW + 8) / 2,
              top: deck.dy - (deckW * 1.4 + 8) / 2,
              child: RepaintBoundary(child: DeckPile(count: s.deck.length, width: deckW)),
            ),
            for (var i = 0; i < n; i++) _placeSeat(s, i, seats[i], i == bottom, deck),
          ]);
          return FittedBox(child: SizedBox.fromSize(size: size, child: table));
        }),
      ),
      _ticker(s),
    ]);
  }

  Widget _placeSeat(GameState s, int i, Rect r, bool big, Offset deck) {
    final handCentre = Offset(r.center.dx, r.top + r.height * 0.62);
    return Positioned.fromRect(
      rect: r,
      child: RepaintBoundary(child: _seat(s, i, r.size, deck - handCentre, big)),
    );
  }

  bool _isMine(Player p) => widget.myClientId != null && p.clientId == widget.myClientId;

  Widget _seat(GameState s, int i, Size box, Offset toDeck, bool big) {
    final p = s.players[i];
    final h = p.hand;
    final col = playerColor(i);
    final v = scoreOf(h).value;
    final isTurn = s.pending?.player == i && (s.phase == 'deal' || s.phase == 'play');
    final frozen = h.status == PStatus.frozen;
    final bust = h.status == PStatus.bust;
    final av = (box.height * (big ? 0.24 : 0.3)).clamp(24.0, 46.0).toDouble();
    final tags = <Widget>[
      if (h.status == PStatus.stayed) seatTag('Stayed', C.stock),
      if (frozen) seatTag('Frozen', C.ice),
      if (h.neg) seatTag('Neg', C.plum),
      if (h.sc > 0) seatTag('2nd', C.mint),
      if (h.nums.length >= 7 && !bust) seatTag('+15', C.mint),
    ];
    final float = _float[i];
    final emote = ctl.emoteFor(p);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      foregroundDecoration: frozen
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x667FDBFF), Color(0x26FFFFFF), Color(0x737FDBFF)],
              ),
            )
          : (bust ? BoxDecoration(borderRadius: BorderRadius.circular(16), color: const Color(0x33E5173F)) : null),
      decoration: BoxDecoration(
        // See-through plates so the felt shows; the cards stay fully opaque.
        color: isTurn ? Color.lerp(const Color(0xFF0A0604), col, 0.25)!.withValues(alpha: 0.6) : const Color(0x4D0A0604),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: frozen ? C.ice : (bust ? C.red : (isTurn ? col : C.line)),
          width: isTurn || frozen || bust ? 2 : 1,
        ),
      ),
      child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
        Column(children: [
          Row(children: [
            SeatAvatar(
              name: p.name,
              color: col,
              size: av,
              active: isTurn,
              cpu: p.isCpu,
              seconds: isTurn ? ctl.secondsLeft : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Flexible(
                    child: Text(
                      p.name + (_isMine(p) ? ' (you)' : ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: col, fontWeight: FontWeight.w500, fontSize: big ? 15 : 13, height: 1.15),
                    ),
                  ),
                  if (leaders(s).contains(i))
                    const Padding(padding: EdgeInsets.only(left: 4), child: Crown(size: 14)),
                ]),
                Text('${p.total}',
                    style: TextStyle(fontSize: big ? 18 : 15, fontWeight: FontWeight.w600, height: 1.15, fontFeatures: figures)),
              ]),
            ),
            RoundChip(value: v, size: av * 0.92),
          ]),
          const SizedBox(height: 4),
          Expanded(child: HandFan(hand: h, lastId: s.lastCardId, toDeck: toDeck, maxCard: big ? 96 : 56)),
          if (tags.isNotEmpty)
            SizedBox(
              height: 15,
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: tags)),
            ),
        ]),
        if (frozen)
          Center(
            child: Icon(Icons.ac_unit,
                color: Colors.white, size: av * 1.1, shadows: const [Shadow(color: C.ice, blurRadius: 14)]),
          ),
        if (bust)
          Center(
            child: TweenAnimationBuilder<double>(
              key: ValueKey('bust$i-${s.round}'),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutBack,
              builder: (context, t, child) => Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.scale(scale: 2.2 - 1.2 * t, child: child),
              ),
              child: Transform.rotate(
                angle: -0.22,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0x8C000000),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: C.red, width: 3),
                  ),
                  child: Text('BUST',
                      style: TextStyle(
                          color: C.coral, fontSize: big ? 26 : 20, fontWeight: FontWeight.w900, letterSpacing: 3)),
                ),
              ),
            ),
          ),
        if (float != null)
          Positioned(
            // Keyed, or a Bust stamp coming or going would replay the number.
            key: const ValueKey('float'),
            left: 0,
            right: 0,
            top: box.height * 0.3,
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(float[1]),
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 1300),
                builder: (context, t, _) => Opacity(
                  opacity: t < 0.65 ? 1.0 : ((1 - t) / 0.35).clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, 10 - 26 * t),
                    child: Text(
                      float[0] > 0 ? '+${float[0]}' : '${float[0]}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: big ? 26 : 22,
                        fontWeight: FontWeight.w900,
                        color: float[0] > 0 ? C.mint : C.coral,
                        shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (emote != null)
          Positioned(
            left: av * 0.7,
            top: -av * 0.55,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                  bottomRight: Radius.circular(12),
                  bottomLeft: Radius.circular(3),
                ),
                boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 6, offset: Offset(0, 2))],
              ),
              child: Text(emote,
                  style: const TextStyle(color: C.stockInk, fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ),
      ]),
    );
  }

  /// The latest table event, like a dealer calling it out.
  Widget _ticker(GameState s) {
    final line = s.log.isEmpty ? '' : s.log.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: Container(
          key: ValueKey(line),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0x80000000),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: C.ink, fontSize: 13, fontWeight: FontWeight.w500)),
        ),
      ),
    );
  }

  // ---------------- bottom: actions or results ----------------

  Widget _bottom(GameState s) {
    Widget content;
    if (s.phase == 'roundEnd' || s.phase == 'gameOver') {
      content = _results(s);
    } else {
      // One height for the whole round, whoever's turn it is, so the table
      // above never changes size and the seats stay where they are.
      content = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 96),
        child: Align(heightFactor: 1, child: _actions(s)),
      );
    }
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xF50E0306),
        border: Border(top: BorderSide(color: C.line)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: content,
    );
  }

  /// Seconds left for the current decision, beside the status line.
  Widget _clock() {
    final secs = ctl.secondsLeft;
    if (secs == null) return const SizedBox.shrink();
    final col = secs <= 5 ? C.coral : C.inkSoft;
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.timer_outlined, size: 16, color: col),
        const SizedBox(width: 4),
        Text('${secs}s', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFeatures: figures, color: col)),
      ]),
    );
  }

  Future<void> _confirmTakeOver(int seat) async {
    final name = ctl.state?.players[seat].name ?? 'This player';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Let the computer play for $name?'),
        content: Text('Use this only if $name has left or lost connection. '
            'They can take their seat back from their own phone at any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep waiting')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Computer plays')),
        ],
      ),
    );
    if (ok == true) ctl.takeOverSeat(seat);
  }

  /// Shown to a player whose seat the computer is covering.
  Widget? _takenOverBar(GameState s) {
    final me = widget.myClientId;
    if (me == null) return null;
    final i = s.players.indexWhere((p) => p.clientId == me);
    if (i < 0 || !s.players[i].isCpu) return null;
    return Row(children: [
      const Expanded(child: Text('The computer is playing your seat.', style: TextStyle(fontWeight: FontWeight.w700))),
      FilledButton(onPressed: ctl.reclaimSeat, child: const Text('Take my seat back')),
    ]);
  }

  Widget _actions(GameState s) {
    final back = _takenOverBar(s);
    if (back != null) return back;
    final d = s.pending;
    if (d == null) return const SizedBox.shrink();
    final p = s.players[d.player];
    final mine = ctl.canControl(d.player);
    if (!mine) {
      return Row(children: [
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: p.name, style: const TextStyle(color: C.saffron, fontWeight: FontWeight.w600)),
            TextSpan(text: p.isCpu ? ' is thinking…' : ' is playing…'),
          ])),
        ),
        // Only offered after a long wait, and only after the host confirms.
        if (ctl.canTakeOverSeats &&
            p.type == 'remote' &&
            DateTime.now().difference(_waitSince).inSeconds >= 45)
          TextButton(onPressed: () => _confirmTakeOver(d.player), child: Text('${p.name} not responding?')),
        _clock(),
      ]);
    }
    final name = TextSpan(text: p.name, style: const TextStyle(color: C.saffron, fontWeight: FontWeight.w600));
    switch (d.type) {
      case DType.draw:
        return Row(children: [
          Expanded(child: Text.rich(TextSpan(children: [name, const TextSpan(text: ', your first card is mandatory.')]))),
          _clock(),
          const SizedBox(width: 16),
          HitButton(onPressed: () => ctl.act(d.player, 'draw')),
        ]);
      case DType.turn:
        final h = p.hand;
        final risk = h.sc > 0
            ? 'a Second Chance protects you'
            : '${(dupChance(s, d.player) * 100).round()}% chance of a duplicate';
        final text = Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(TextSpan(children: [
                name,
                TextSpan(text: ': ${scoreOf(h).value} this round'),
                TextSpan(text: ' · $risk', style: const TextStyle(color: C.inkSoft)),
              ])),
            ),
          ),
          _clock(),
        ]);
        final stay = FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: C.stock,
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
          ),
          onPressed: () => ctl.act(d.player, 'stay'),
          child: const Text('Stay'),
        );
        final hit = HitButton(onPressed: () => ctl.act(d.player, 'draw'));
        // HIT stays in the right corner, where the first draw had it, and far
        // enough from Stay that its glow and a hurried thumb both miss it.
        return LayoutBuilder(
          builder: (context, box) => box.maxWidth < 620
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  text,
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [stay, hit]),
                ])
              : Row(children: [Expanded(child: text), const SizedBox(width: 16), stay, const SizedBox(width: 40), hit]),
        );
      case DType.target:
        return Row(children: [
          Expanded(
              child: Text.rich(TextSpan(children: [name, TextSpan(text: ', pick a player for your ${d.card?.label ?? 'card'}.')]))),
          _clock(),
        ]);
    }
  }

  Widget _results(GameState s) {
    final rows = [...s.results]..sort((a, b) => s.players[b.player].total - s.players[a.player].total);
    const statusName = {
      PStatus.stayed: 'Stayed',
      PStatus.frozen: 'Frozen',
      PStatus.bust: 'Busted',
      PStatus.active: '—',
    };
    final over = s.phase == 'gameOver';
    // The rows scroll when there are many players; the button is always in view.
    final list = SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (over)
            Center(
              child: Text(
                  widget.daily
                      ? 'Daily score: ${s.players[s.winner!].total}'
                      : '${s.players[s.winner!].name} wins',
                  style: const TextStyle(color: C.saffron, fontSize: 32, fontWeight: FontWeight.w700)),
            )
          else
            Text('Round ${s.round} results',
                style: const TextStyle(color: C.saffron, fontSize: 20, fontWeight: FontWeight.w600)),
          Text(
            over
                ? (widget.daily ? 'Same deck for everyone today. Compare with your friends.' : 'Target was ${s.target}')
                : (s.tie ? 'Tie at the top above the target. One more round to settle it.' : 'Target: ${s.target} points'),
            style: const TextStyle(color: C.inkSoft, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Row(children: [
            const Spacer(),
            for (final l in const ['Round', 'Total'])
              SizedBox(
                width: 60,
                child: Text(l, textAlign: TextAlign.end, style: const TextStyle(color: C.inkSoft, fontSize: 12)),
              ),
          ]),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.players[r.player].name, style: const TextStyle(fontWeight: FontWeight.w500)),
                    Text('${statusName[r.status]} · ${r.calc}', style: const TextStyle(color: C.inkSoft, fontSize: 12)),
                  ]),
                ),
                SizedBox(
                  width: 60,
                  child: Text('${r.value > 0 ? '+' : ''}${r.value}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 18, color: C.inkSoft, fontFeatures: figures)),
                ),
                SizedBox(
                  width: 60,
                  child: Text('${s.players[r.player].total}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, fontFeatures: figures)),
                ),
              ]),
            ),
        ]),
    );
    final next = Align(
            alignment: Alignment.centerRight,
            child: over
                ? Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    OutlinedButton(
                        onPressed: () {
                          ctl.leave();
                          Navigator.of(context).pop();
                        },
                        child: const Text('Leave')),
                    if (ctl.canReturnToRoom)
                      FilledButton(onPressed: ctl.returnToRoom, child: const Text('Back to room'))
                    else if (ctl.canRestart)
                      FilledButton(
                          onPressed: ctl.restart, child: Text(widget.daily ? 'Try again' : 'Play again'))
                    else
                      const Text('Waiting for the host to reopen the room…', style: TextStyle(color: C.inkSoft)),
                  ])
                : (ctl.canAdvanceRound
                    ? FilledButton(onPressed: ctl.nextRound, child: const Text('Next round'))
                    : const Text('Waiting for the host to start the next round…',
                        style: TextStyle(color: C.inkSoft))),
    );
    return Align(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 640, maxHeight: MediaQuery.of(context).size.height * 0.55),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: list),
          const SizedBox(height: 12),
          next,
        ]),
      ),
    );
  }
}
