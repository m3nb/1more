import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/ai.dart';
import '../engine/model.dart';
import '../game/controller.dart';
import '../profile.dart';
import 'card_view.dart';
import 'effects.dart';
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
  'steal': 'You take their highest number you do not have.',
  'swap': 'Your lowest number for their highest.',
};

/// A card that turns over from its back as it appears.
class _FlipIn extends StatelessWidget {
  final double width;
  final Widget child;
  const _FlipIn({super.key, required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    final back = CardBack(width: width);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeOutQuart,
      builder: (context, t, _) {
        final angle = (1 - t) * pi;
        return Transform.scale(
          scale: 0.7 + 0.3 * t,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angle),
            child: angle > pi / 2 ? back : child,
          ),
        );
      },
    );
  }
}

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
  GameCard? _flash;
  GameCard? _flashCard2;
  String? _flashTitle;
  String _flashLine = '';
  String _flashKind = '';
  Timer? _flashTimer;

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
    _flashTimer?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  void _showFlash(GameCard card,
      {GameCard? second, String? title, required String line, required String kind, int ms = 1700}) {
    _flashTimer?.cancel();
    _flash = card;
    _flashCard2 = second;
    _flashTitle = title;
    _flashLine = line;
    _flashKind = kind;
    _flashTimer = Timer(Duration(milliseconds: ms), () {
      if (mounted) setState(() => _flash = null);
    });
    if (mounted) setState(() {});
  }

  void _onState() {
    final s = ctl.state;
    if (s == null) return;
    if (s.version != _waitVersion) {
      _waitVersion = s.version;
      _waitSince = DateTime.now();
    }
    if (s.phase == 'deal' || s.phase == 'play') {
      for (var i = 0; i < s.players.length; i++) {
        final v = scoreOf(s.players[i].hand).value;
        final old = _prevVal[i];
        if (old != null && old != v && s.round == _floatRound) _float[i] = [v - old, ++_floatKey];
        _prevVal[i] = v;
      }
      _floatRound = s.round;
    }
    _record(s);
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
          _showFlash(dup,
              second: GameCard(-500 - s.evId, CardType.sc),
              title: 'Duplicate ${s.evValue}!',
              line: 'Second Chance saved $name. Both cards are discarded.',
              kind: 'saved',
              ms: 2800);
        } else if (s.evType == 'bust') {
          HapticFeedback.heavyImpact();
          _showFlash(dup, title: 'BUST!', line: '$name drew a second ${s.evValue}.', kind: 'bust', ms: 1500);
        } else if (s.evType == 'seven') {
          _showFlash(GameCard(-900 - s.evId, CardType.add, 15),
              title: 'SEVEN!', line: '$name has seven different numbers.', kind: 'seven', ms: 1900);
        } else if (s.evType == 'shield') {
          _showFlash(GameCard(-900 - s.evId, CardType.shield),
              title: 'BLOCKED!', line: "$name's Shield stopped it.", kind: 'shield', ms: 1800);
        }
        return;
      }
    }
    final id = s.lastCardId;
    if (id == null || id == _seenCard) return;
    _seenCard = id;
    final d = s.pending;
    if (d != null && d.type == DType.target && d.card?.id == id) return; // the chooser overlay shows it
    for (final p in s.players) {
      for (final c in [...p.hand.acts, ...p.hand.mods]) {
        if (c.id == id && (c.isAction || c.t == CardType.x2)) {
          _showFlash(c,
              title: c.t == CardType.x2 ? 'DOUBLE!' : null,
              line: c.t == CardType.x2 ? '${p.name} doubles their numbers.' : '${p.name} drew it',
              kind: c.t.name);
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
              Widget overlay = const SizedBox.shrink(key: ValueKey('none'));
              if (playing && d != null && d.type == DType.target && d.card != null) {
                overlay = SizedBox.expand(key: ValueKey('pick${d.card!.id}'), child: _reveal(s, d.card!, d));
              } else if (_flash != null) {
                overlay = SizedBox.expand(
                  key: ValueKey('flash${_flash!.id}'),
                  child: IgnorePointer(child: _reveal(s, _flash!, null)),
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
                    duration: const Duration(milliseconds: 260),
                    reverseDuration: const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: overlay,
                  ),
                ),
              ]);
            },
          )),
        ),
      ),
    );
  }

  // ---------------- big action card ----------------

  static const _revealBg = {
    'freeze': Color(0xEB06304F),
    'x2': Color(0xEB4A1200),
    'neg': Color(0xEB3A0838),
    'flip3': Color(0xEB1E0F52),
    'sc': Color(0xEB06381F),
    'saved': Color(0xEB06381F),
    'bust': Color(0xEB5A0714),
    'give': Color(0xEB06381F),
    'seven': Color(0xEB4A3300),
    'shield': Color(0xEB1F2A3D),
    'minus': Color(0xEB101018),
    'steal': Color(0xEB4A1E00),
  };

  Widget _reveal(GameState s, GameCard card, Decision? d) {
    final w = MediaQuery.of(context).size.width;
    final cw = (w * 0.42).clamp(130.0, 210.0).toDouble();
    final chooser = d == null ? null : s.players[d.player];
    final mine = d != null && ctl.canControl(d.player);
    final kind = d == null ? _flashKind : card.t.name;
    final title = d == null ? (_flashTitle ?? card.label) : card.label;
    final isDup = kind == 'saved' || kind == 'bust';
    String line;
    if (d == null) {
      line = _flashLine;
    } else if (mine) {
      line = '${chooser!.name}, pick a player';
    } else {
      line = '${chooser!.name} is choosing…';
    }
    final second = d == null ? _flashCard2 : null;
    return Stack(children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 0.95,
              colors: [
                (_revealBg[kind] ?? const Color(0xEB14060A)).withValues(alpha: 0.72),
                _revealBg[kind] ?? const Color(0xEB14060A),
                const Color(0xF5000000),
              ],
              stops: const [0, 0.55, 1],
            ),
          ),
        ),
      ),
      if (kind == 'freeze') const Positioned.fill(child: Particles(color: Colors.white)),
      if (kind == 'x2') const Positioned.fill(child: Particles(color: Color(0xFFFF8A1F), up: true)),
      Positioned.fill(
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  _FlipIn(
                    key: ValueKey(card.id),
                    width: cw,
                    child: CardView(card, width: cw, duplicate: isDup),
                  ),
                  if (second != null) ...[
                    const SizedBox(width: 16),
                    _FlipIn(
                      key: ValueKey(second.id),
                      width: cw * 0.78,
                      child: CardView(second, width: cw * 0.78),
                    ),
                  ],
                ]),
                const SizedBox(height: 20),
                Text(title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: kind == 'bust' ? Colors.white : C.saffron,
                        fontSize: isDup || kind == 'x2' ? 42 : 34,
                        fontWeight: FontWeight.w900,
                        height: 1.1)),
                const SizedBox(height: 8),
                Text(line,
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                if (d != null && _kindHelp[d.kind] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(_kindHelp[d.kind]!,
                        textAlign: TextAlign.center, style: const TextStyle(color: C.inkSoft, fontSize: 14)),
                  ),
                if (d != null && mine) ...[
                  const SizedBox(height: 16),
                  for (final k in d.candidates)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: playerColor(k),
                          foregroundColor: C.stockInk,
                          minimumSize: const Size(double.infinity, 56),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        ),
                        onPressed: () => ctl.act(d.player, 'target', target: k),
                        child: Row(children: [
                          Expanded(
                            child: Text(
                              s.players[k].name + (k == d.player ? ' (you)' : ''),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                            ),
                          ),
                          Text('${valueOf(s, k)} now · ${s.players[k].total} total',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                        ]),
                      ),
                    ),
                ],
              ]),
            ),
          ),
        ),
      ),
    ]);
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
        const Spacer(),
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
          final w = box.maxWidth, h = box.maxHeight;
          final portrait = w < h;
          final n = s.players.length;
          final bottom = _mySeat(s) ?? 0;
          final spots = seatSpots(n, bottom, portrait);
          final deckW = (min(w, h) * 0.11).clamp(34.0, 58.0).toDouble();
          final deck = Offset(w * 0.5, h * (portrait ? 0.5 : 0.46));
          return Stack(clipBehavior: Clip.none, children: [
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
            for (var i = 0; i < n; i++) _placeSeat(s, i, Size(w, h), spots[i], portrait, i == bottom, deck),
          ]);
        }),
      ),
      _ticker(s),
    ]);
  }

  Widget _placeSeat(GameState s, int i, Size t, Offset spot, bool portrait, bool big, Offset deck) {
    final box = seatSize(t, s.players.length, portrait, big);
    final left = (spot.dx * t.width - box.width / 2).clamp(0.0, max(0.0, t.width - box.width)).toDouble();
    final top = (spot.dy * t.height - box.height / 2).clamp(0.0, max(0.0, t.height - box.height)).toDouble();
    final handCentre = Offset(left + box.width / 2, top + box.height * 0.62);
    return Positioned(
      left: left,
      top: top,
      width: box.width,
      height: box.height,
      child: RepaintBoundary(child: _seat(s, i, box, deck - handCentre, big)),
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
    final secs = ctl.secondsLeft;
    Widget content;
    if (s.phase == 'roundEnd' || s.phase == 'gameOver') {
      content = _results(s);
    } else {
      content = _actions(s);
    }
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xF50E0306),
        border: Border(top: BorderSide(color: C.line)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (secs != null && s.pending != null && (s.phase == 'deal' || s.phase == 'play'))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Icon(Icons.timer_outlined, size: 16, color: secs <= 5 ? C.coral : C.inkSoft),
              const SizedBox(width: 4),
              Text('${secs}s',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, fontFeatures: figures, color: secs <= 5 ? C.coral : C.inkSoft)),
            ]),
          ),
        content,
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
    if (d == null) return const SizedBox(height: 48);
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
      ]);
    }
    final name = TextSpan(text: p.name, style: const TextStyle(color: C.saffron, fontWeight: FontWeight.w600));
    switch (d.type) {
      case DType.draw:
        return Row(children: [
          Expanded(child: Text.rich(TextSpan(children: [name, const TextSpan(text: ', your first card is mandatory.')]))),
          HitButton(onPressed: () => ctl.act(d.player, 'draw')),
        ]);
      case DType.turn:
        final h = p.hand;
        final risk = h.sc > 0
            ? 'You hold a Second Chance, so a duplicate won\'t bust you.'
            : 'Chance of a duplicate on your next draw: about ${(dupChance(s, d.player) * 100).round()}%';
        final text = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text.rich(TextSpan(children: [
            name,
            TextSpan(text: ', you have ${scoreOf(h).value} this round. Hit or stay?'),
          ])),
          const SizedBox(height: 4),
          Text(risk, style: const TextStyle(color: C.inkSoft, fontSize: 13)),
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
        return Text.rich(TextSpan(children: [name, TextSpan(text: ', pick a player for your ${d.card?.label ?? 'card'}.')]));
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
