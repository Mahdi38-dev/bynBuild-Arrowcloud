import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'engine.dart';
import 'store.dart';

enum Mode { level, daily, endless, oneHeart, dark, timed }

const modeNames = {
  Mode.level: 'المرحلة',
  Mode.daily: 'اللغز اليومي',
  Mode.endless: 'بلا نهاية',
  Mode.oneHeart: 'قلب واحد',
  Mode.dark: 'الظلام',
  Mode.timed: 'سباق الوقت',
};

const worldNames = ['البداية', 'العالم المتجمد', 'مدينة النيون', 'البعد المظلم', 'اللانهاية'];
const worldColors = [Color(0xff0c1230), Color(0xff08243a), Color(0xff1d0b36), Color(0xff120a1c), Color(0xff1c1608)];
const hintPrice = 25, revivePrice = 40;

const _tips = {
  1: 'اضغط السهم الذي طريقه خالٍ حتى حافة اللوحة',
  2: 'السهم المحجوب يكلفك قلباً.. ابدأ بمن على الأطراف',
  6: 'الأسهم الذهبية مقفلة: أخرج سهم المفتاح الأخضر أولاً',
  11: 'السهم الجليدي يذوب بعد خروج السهم الذي يحمل رقمه',
  14: 'السهم المتفجر يحطم الصخور الملاصقة له عند خروجه',
  21: 'البوابة تنقل السهم إلى توأمها فيكمل بنفس الاتجاه',
};

class _Fx {
  _Fx(this.t0, this.life);
  final double t0, life;
}

class _Move extends _Fx {
  _Move(this.arrow, this.path, double t0, double life, this.dist) : super(t0, life);
  final Arrow arrow;
  final List<int> path; // مسار الخروج (فارغ للارتداد)
  final double dist; // مسافة الارتداد
}

class _Particle extends _Fx {
  _Particle(this.pos, this.vel, this.color, this.size, double t0, double life) : super(t0, life);
  final Offset pos, vel; // بوحدة الخلية
  final Color color;
  final double size;
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.mode, this.level = 1});
  final Mode mode;
  final int level;

  @override
  State<GameScreen> createState() => _GameState();
}

class _GameState extends State<GameScreen> with SingleTickerProviderStateMixin {
  final _clock = Stopwatch()..start();
  final _tick = ValueNotifier(0);
  final _rand = Random();
  late final Ticker _ticker;
  final _day = DateTime.now();

  late Mode mode = widget.mode;
  late int level = widget.level;
  late Board board;
  final _moves = <_Move>[];
  final _parts = <_Particle>[];
  var hearts = 3, mistakes = 0, combo = 0, seconds = 0, gained = 0, revived = false;
  int? hintId;
  bool? won;
  bool showResult = false;
  Offset light = Offset.zero;
  double shakeAt = -10;
  Timer? _timer, _end;

  double get now => _clock.elapsedMicroseconds / 1e6;
  bool get boss => mode == Mode.level && level % 10 == 0;
  int get world => mode == Mode.level ? (level - 1) ~/ 10 : mode.index - 1;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) {
      final t = now;
      _moves.removeWhere((m) => t - m.t0 > m.life);
      _parts.removeWhere((p) => t - p.t0 > p.life);
      _tick.value++;
      if (_moves.isEmpty && _parts.isEmpty && hintId == null && t - shakeAt > .4) _ticker.stop();
    });
    _start();
  }

  void _animate() {
    if (!_ticker.isActive) _ticker.start();
    _tick.value++;
  }

  Spec _spec() {
    switch (mode) {
      case Mode.level:
        return levelSpec(level);
      case Mode.daily:
        return freeSpec(8 + _day.weekday * 2, dayKey(_day));
      case Mode.endless:
        return freeSpec(store.n('skill'), 500000 + store.n('endless') * 101 + store.n('skill'));
      default:
        final s = store.n('c${mode.index}');
        return freeSpec(3 + s * 2, 900000 * mode.index + s);
    }
  }

  void _start() {
    _timer?.cancel();
    _end?.cancel();
    board = generate(_spec());
    _moves.clear();
    _parts.clear();
    hearts = mode == Mode.oneHeart ? 1 : 3;
    mistakes = combo = gained = 0;
    revived = false;
    hintId = null;
    won = null;
    showResult = false;
    light = Offset(board.w / 2, board.h / 2);
    if (mode == Mode.timed) {
      seconds = 15 + board.arrows.length * 3;
      _runTimer();
    }
    _animate();
  }

  void _runTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final life = WidgetsBinding.instance.lifecycleState;
      if (won != null || (life != null && life != AppLifecycleState.resumed)) return;
      setState(() => seconds--);
      if (seconds <= 0) _finish(false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _end?.cancel();
    _ticker.dispose();
    _tick.dispose();
    super.dispose();
  }

  Offset _center(int c) => Offset(c % board.w + .5, c ~/ board.w + .5);

  void _burst(Offset at, Color color, int count, double speed) {
    for (var i = 0; i < count; i++) {
      final a = _rand.nextDouble() * 2 * pi, v = speed * (.3 + _rand.nextDouble());
      _parts.add(_Particle(at, Offset(cos(a), sin(a)) * v, color, .06 + _rand.nextDouble() * .1, now,
          .5 + _rand.nextDouble() * .6));
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(milliseconds: 1600)));
  }

  void _tap(Offset p) {
    if (won != null) return;
    if (mode == Mode.dark) {
      final seen = (p - light).distance < 2;
      light = p;
      _animate();
      if (!seen) return;
    }
    Arrow? target;
    var best = .55;
    for (final a in board.arrows) {
      if (a.gone) continue;
      for (var i = 0; i + 1 < a.cells.length; i++) {
        final s = _center(a.cells[i]), e = _center(a.cells[i + 1]), v = e - s;
        final k = (((p - s).dx * v.dx + (p - s).dy * v.dy) / v.distanceSquared).clamp(0.0, 1.0);
        final d = (p - (s + v * k)).distance;
        if (d < best) {
          best = d;
          target = a;
        }
      }
    }
    if (target != null) _play(target);
  }

  void _play(Arrow a) {
    final why = board.why(a);
    if (why == Block.locked || why == Block.frozen) {
      combo = 0;
      _moves.add(_Move(a, const [], now, .3, .15));
      Sfx.play('lock');
      Sfx.buzz();
      _toast(why == Block.locked ? 'مقفل! أخرج سهم المفتاح أولاً' : 'متجمد! أخرج السهم الذي يحمل رقمه أولاً');
    } else if (why == Block.path) {
      combo = 0;
      mistakes++;
      hearts--;
      shakeAt = now;
      _moves.add(_Move(a, const [], now, .4, min(board.hit(a)! + .3, 2)));
      Sfx.play('bad');
      Sfx.buzz(true);
      if (hearts <= 0) _finish(false);
    } else {
      final ray = board.ray(a.head, a.dir)!;
      final path = [...a.cells, ...ray];
      _moves.add(_Move(a, path, now, .35 + path.length * .025, 0));
      final broken = board.remove(a);
      if (hintId == a.id) hintId = null;
      combo++;
      gained += 1 + combo ~/ 5;
      store.inc('arrows');
      store.set('combo', max(store.n('combo'), combo));
      _burst(_center(path.last), Color(effects[store.n('effect')].color), 14, 3);
      for (final r in broken) {
        _burst(_center(r), Colors.orangeAccent, 22, 4);
      }
      Sfx.play(broken.isEmpty ? 'pop${min(combo - 1, 7)}' : 'boom');
      Sfx.buzz(broken.isNotEmpty);
      if (board.left == 0) _finish(true);
    }
    _animate();
    setState(() {});
  }

  void _finish(bool win) {
    if (won != null) return;
    won = win;
    hintId = null;
    _timer?.cancel();
    var fresh = <String>[];
    if (win) {
      final perfect = mistakes == 0;
      // لا مكافأة حل مكررة
      final replay = (mode == Mode.level && store.starsOf(level) > 0) ||
          (mode == Mode.daily && store.n('lastDaily') >= dayKey(_day));
      gained += replay ? 0 : 10;
      if (perfect) {
        gained += replay ? 0 : 15;
        store.inc('perfect');
      }
      if (boss && !replay) gained += 30;
      switch (mode) {
        case Mode.level:
          store.stars['$level'] = max(store.starsOf(level), max(1, 3 - mistakes));
        case Mode.daily:
          store.winDaily(_day);
        case Mode.endless:
          store.inc('endless');
          store.inc('skill', perfect ? 2 : 1);
        default:
          store.inc('c${mode.index}');
      }
      store.inc('coins', gained);
      fresh = store.checkAchievements();
      for (var i = 0; i < 6; i++) {
        _burst(Offset(_rand.nextDouble() * board.w, _rand.nextDouble() * board.h),
            HSVColor.fromAHSV(1, i * 60.0, .7, 1).toColor(), 30, 5);
      }
      Sfx.play('win');
      Sfx.buzz(true);
    } else {
      if (mode == Mode.endless) store.set('skill', max(0, store.n('skill') - 2));
      gained = 0;
    }
    store.save();
    _end = Timer(Duration(milliseconds: win ? 1200 : 500), () {
      if (!mounted) return;
      setState(() => showResult = true);
      if (fresh.isNotEmpty) _toast('🏆 إنجاز جديد: ${fresh.join('، ')} (+${fresh.length * 50})');
    });
    _animate();
    setState(() {});
  }

  void _hint() {
    if (won != null || hintId != null) return;
    if (store.hints > 0) {
      store.set('hints', store.hints - 1);
    } else if (store.coins >= hintPrice) {
      store.inc('coins', -hintPrice);
    } else {
      _toast('تحتاج $hintPrice عملة لشراء تلميح');
      return;
    }
    store.save();
    setState(() => hintId = board.hint()?.id);
    if (hintId != null) light = _center(board.arrows[hintId!].head);
    _animate();
  }

  void _revive() {
    if (store.coins < revivePrice) return;
    store.inc('coins', -revivePrice);
    store.save();
    _end?.cancel();
    setState(() {
      revived = true;
      won = null;
      showResult = false;
      hearts = max(hearts, 1);
      if (mode == Mode.timed) {
        seconds = max(seconds, 30);
        _runTimer();
      }
    });
  }

  void _next() {
    setState(() {
      if (mode == Mode.level && level < 50) {
        level++;
      } else if (mode == Mode.level) {
        mode = Mode.endless;
      }
      _start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (mode) {
      Mode.level => '${boss ? '👑 الزعيم' : 'المرحلة'} $level',
      Mode.endless => 'بلا نهاية #${store.n('endless') + (won == true ? 0 : 1)}',
      Mode.daily => modeNames[mode]!,
      _ => '${modeNames[mode]} ${store.n('c${mode.index}') + (won == true ? 0 : 1)}',
    };
    final tip = mode == Mode.level ? _tips[level] : null;
    return Scaffold(
      backgroundColor: worldColors[world],
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(title),
        actions: [IconButton(tooltip: 'إعادة', onPressed: () => setState(_start), icon: const Icon(Icons.refresh))],
      ),
      body: SafeArea(
        child: Stack(children: [
          Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Row(children: [
                  for (var i = 0; i < (mode == Mode.oneHeart ? 1 : 3); i++)
                    Icon(i < hearts ? Icons.favorite : Icons.favorite_border, color: Colors.pinkAccent),
                ]),
                if (mode == Mode.timed)
                  Text('⏱ ${max(0, seconds)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                AnimatedScale(
                  scale: combo > 1 ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Text('كومبو ×$combo',
                      style: const TextStyle(color: Colors.amber, fontSize: 18, fontWeight: FontWeight.w900)),
                ),
                Text('متبقٍ ${board.left}'),
              ]),
            ),
            if (tip != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(tip, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              ),
            Expanded(child: LayoutBuilder(builder: (context, c) {
              final cell = min((c.maxWidth - 20) / board.w, (c.maxHeight - 20) / board.h);
              Offset unit(Offset o) => o / cell;
              return InteractiveViewer(
                key: ObjectKey(board),
                maxScale: 3,
                panEnabled: mode != Mode.dark,
                scaleEnabled: mode != Mode.dark,
                child: Center(
                  child: GestureDetector(
                    onTapUp: (d) => _tap(unit(d.localPosition)),
                    onPanUpdate: mode == Mode.dark
                        ? (d) {
                            light = unit(d.localPosition);
                            _animate();
                          }
                        : null,
                    child: CustomPaint(
                      size: Size(cell * board.w, cell * board.h),
                      painter: _Painter(this, cell),
                    ),
                  ),
                ),
              );
            })),
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton.tonalIcon(
                onPressed: won == null ? _hint : null,
                icon: const Icon(Icons.lightbulb),
                label: Text(store.hints > 0 ? 'تلميح (${store.hints})' : 'تلميح — $hintPrice 🪙'),
              ),
            ),
          ]),
          if (showResult) _result(),
        ]),
      ),
    );
  }

  Widget _result() {
    final win = won == true;
    return ColoredBox(
      color: Colors.black54,
      child: Center(
        child: SingleChildScrollView(
          child: Card(
            margin: const EdgeInsets.all(32),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(win ? (mistakes == 0 ? '✨ Perfect Clear' : 'أحسنت!') : 'انتهت المحاولة',
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                const SizedBox(height: 12),
                if (win) ...[
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < 3; i++)
                      Icon(i < max(1, 3 - mistakes) ? Icons.star : Icons.star_border, size: 48, color: Colors.amber),
                  ]),
                  Text('+$gained 🪙', style: const TextStyle(fontSize: 20)),
                ],
                const SizedBox(height: 20),
                if (win && mode != Mode.daily)
                  FilledButton(onPressed: _next, child: const Text('التالي'))
                else if (!win) ...[
                  FilledButton(onPressed: () => setState(_start), child: const Text('حاول مجدداً')),
                  if (!revived && store.coins >= revivePrice)
                    TextButton(onPressed: _revive, child: const Text('قلب إضافي — $revivePrice 🪙')),
                ],
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter(this.g, this.cell) : super(repaint: g._tick);
  final _GameState g;
  final double cell;

  Color _color(Arrow a) => switch (a.kind) {
        Kind.normal => Color(skins[store.n('skin')].color),
        Kind.key => const Color(0xff52e05a),
        Kind.gold => const Color(0xffffc53d),
        Kind.ice => a.link >= 0 && !g.board.arrows[a.link].gone ? const Color(0xffc4f1ff) : const Color(0xff7fb6ff),
        Kind.bomb => const Color(0xffff5a52),
        Kind.warp => const Color(0xffb77bff),
      };

  void _icon(Canvas c, IconData i, Offset at, double size, [Color color = Colors.white]) {
    final t = TextPainter(
      text: TextSpan(
          text: String.fromCharCode(i.codePoint),
          style: TextStyle(fontSize: size, fontFamily: i.fontFamily, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(c, at - Offset(t.width / 2, t.height / 2));
    t.dispose();
  }

  /// يرسم جزءاً بطول جسم السهم من مساره، مزاحاً بمقدار [from] خلية.
  void _arrow(Canvas c, Arrow a, List<int> path, double from, Color color, [double alpha = 1]) {
    final pts = <Offset>[for (final i in path) g._center(i)];
    final d = Offset(dirX[a.dir].toDouble(), dirY[a.dir].toDouble());
    for (var i = 0; i < a.cells.length + 4; i++) {
      pts.add(pts.last + d);
    }
    final to = from + a.cells.length - 1;
    final line = Path();
    Offset? end;
    var dir = d, at = 0.0;
    for (var i = 0; i + 1 < pts.length && at < to; i++) {
      final jump = i + 1 < path.length && g.board.portals[path[i]] == path[i + 1] && i + 1 >= a.cells.length;
      if (jump) continue;
      final s = max(from - at, 0.0), e = min(to - at, 1.0);
      if (e > s) {
        final v = pts[i + 1] - pts[i];
        final p = (pts[i] + v * s) * cell, q = (pts[i] + v * e) * cell;
        if (end == null || (end - p).distance > 1) line.moveTo(p.dx, p.dy);
        line.lineTo(q.dx, q.dy);
        end = q;
        dir = v;
      }
      at += 1;
    }
    if (end == null) return;

    final side = Offset(-dir.dy, dir.dx);
    final tip = end + dir * cell * .4,
        l = end - dir * cell * .04 + side * cell * .32,
        r = end - dir * cell * .04 - side * cell * .32;
    final head = Path()..addPolygon([tip, l, r], true);

    void layer(Color col, double width, Offset shift, {bool withHead = true}) {
      final paint = Paint()
        ..color = col.withValues(alpha: col.a * alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      c.drawPath(line.shift(shift), paint);
      if (!withHead) return;
      final h = head.shift(shift);
      c.drawPath(h, paint..strokeWidth = cell * .08);
      c.drawPath(h, paint..style = PaintingStyle.fill);
    }

    layer(Colors.black45, cell * .32, Offset(0, cell * .13));
    layer(Color.lerp(color, Colors.black, .5)!, cell * .29, Offset(0, cell * .06));
    layer(color, cell * .29, Offset.zero);
    layer(Colors.white38, cell * .07, Offset(0, -cell * .06), withHead: false);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final b = g.board, t = g.now, rect = Offset.zero & size;
    final shake = t - g.shakeAt;
    canvas.save();
    if (shake < .35) canvas.translate(sin(shake * 60) * 6 * (1 - shake / .35), 0);

    final panel = RRect.fromRectAndRadius(rect.inflate(6), const Radius.circular(18));
    canvas.drawRRect(panel, Paint()..color = const Color(0x66000000));
    canvas.drawRRect(
        panel,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white12);
    canvas.clipRRect(panel);
    for (var i = 0; i < b.w * b.h; i++) {
      canvas.drawCircle(g._center(i) * cell, cell * .045, Paint()..color = Colors.white12);
    }

    var pair = 0;
    for (final e in b.portals.entries.where((e) => e.key < e.value)) {
      final col = pair++ == 0 ? const Color(0xffd36bff) : const Color(0xff3affd4);
      for (final p in [e.key, e.value]) {
        final o = g._center(p) * cell;
        canvas.drawCircle(o, cell * .36, Paint()..color = col.withValues(alpha: .25));
        for (var k = 0; k < 3; k++) {
          canvas.drawArc(
              Rect.fromCircle(center: o, radius: cell * (.4 - k * .1)),
              k * 2.1,
              4,
              false,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = cell * .05
                ..color = col);
        }
      }
    }

    for (final r in b.rocks) {
      final o = g._center(r) * cell;
      final box = RRect.fromRectAndRadius(
          Rect.fromCircle(center: o, radius: cell * .4), Radius.circular(cell * .18));
      canvas.drawRRect(box.shift(Offset(0, cell * .08)), Paint()..color = const Color(0xff2b2f3d));
      canvas.drawRRect(box, Paint()..color = const Color(0xff6c7389));
      _icon(canvas, Icons.texture, o, cell * .55, Colors.black38);
    }

    var link = 0;
    final badges = <(Arrow, int, IconData)>[];
    for (final a in b.arrows) {
      if (a.link >= 0) {
        link++;
        if (!a.gone && !b.arrows[a.link].gone) {
          badges.add((a, link, Icons.ac_unit));
          badges.add((b.arrows[a.link], link, Icons.water_drop));
        }
      }
    }

    for (final a in b.arrows) {
      if (a.gone) continue;
      final bump = g._moves.where((m) => m.arrow == a && m.path.isEmpty).lastOrNull;
      var shift = 0.0;
      var color = _color(a);
      if (bump != null) {
        final k = ((t - bump.t0) / bump.life).clamp(0.0, 1.0);
        shift = sin(k * pi) * bump.dist;
        color = Color.lerp(color, Colors.red, sin(k * pi))!;
      }
      final path = shift > 0 ? [...a.cells, ...b.ray(a.head, a.dir)!] : a.cells;
      _arrow(canvas, a, path, shift, color);
      final tail = g._center(a.cells.first) * cell;
      final icon = switch (a.kind) {
        Kind.key => Icons.vpn_key,
        Kind.gold => b.keyPresent ? Icons.lock : Icons.lock_open,
        Kind.bomb => Icons.local_fire_department,
        _ => null,
      };
      if (icon != null) {
        canvas.drawCircle(tail, cell * .27, Paint()..color = const Color(0xdd10142a));
        _icon(canvas, icon, tail, cell * .38, _color(a));
      }
    }

    final used = <int, int>{};
    bool hasIcon(Arrow a) => a.kind == Kind.key || a.kind == Kind.gold || a.kind == Kind.bomb;
    for (final (a, n, icon) in badges) {
      if (a.gone) continue;
      final slot = used[a.id] = (used[a.id] ?? (hasIcon(a) ? 0 : -1)) + 1;
      final o = g._center(a.cells[slot % a.cells.length]) * cell;
      canvas.drawCircle(o, cell * .28, Paint()..color = const Color(0xee0b3450));
      _icon(canvas, icon, o - Offset(cell * .09, 0), cell * .27, const Color(0xffbdefff));
      final text = TextPainter(
        text: TextSpan(text: '$n', style: TextStyle(color: Colors.white, fontSize: cell * .27, fontWeight: FontWeight.w900)),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, o + Offset(cell * .05, -text.height / 2));
      text.dispose();
    }

    for (final m in g._moves.where((m) => m.path.isNotEmpty)) {
      final k = ((t - m.t0) / m.life).clamp(0.0, 1.0);
      _arrow(canvas, m.arrow, m.path, k * k * m.path.length + k * .5, _color(m.arrow), 1 - k * k * k);
    }

    if (g.mode == Mode.dark && g.won == null) {
      final area = Rect.fromCircle(center: g.light * cell, radius: cell * 2.6);
      canvas.drawRect(
          rect.inflate(8),
          Paint()
            ..shader = const RadialGradient(
              colors: [Colors.transparent, Colors.transparent, Color(0xfc03040a)],
              stops: [0, .6, 1],
            ).createShader(area));
    }

    if (g.hintId != null) {
      final a = b.arrows[g.hintId!];
      final pulse = (sin(t * 6) + 1) / 2;
      _arrow(canvas, a, a.cells, 0, Color.lerp(_color(a), Colors.white, pulse)!);
      canvas.drawCircle(
          g._center(a.head) * cell,
          cell * (.55 + pulse * .2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = Colors.white.withValues(alpha: .8));
    }
    canvas.restore();

    final effect = store.n('effect');
    for (final p in g._parts) {
      final age = t - p.t0, k = (age / p.life).clamp(0.0, 1.0);
      final o = (p.pos + p.vel * age * (1 - k * .5) + Offset(0, (effect == 2 ? -1.5 : 2) * age * age)) * cell;
      final paint = Paint()..color = p.color.withValues(alpha: 1 - k);
      final r = p.size * cell;
      if (effect == 1) {
        final star = Path()
          ..addPolygon([
            for (var i = 0; i < 8; i++) o + Offset(cos(i * pi / 4), sin(i * pi / 4)) * (i.isEven ? r * 1.8 : r * .6)
          ], true);
        canvas.drawPath(star, paint);
      } else if (effect == 2) {
        canvas.drawCircle(o, r * 1.3, paint..style = PaintingStyle.stroke);
      } else {
        canvas.drawCircle(o, r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}
