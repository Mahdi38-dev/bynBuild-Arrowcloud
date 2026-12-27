import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'engine.dart';
import 'fx.dart';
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

const hintPrice = 25, revivePrice = 40;

const _tips = {
  1: 'اضغط السهم الذي طريقه خالٍ حتى حافة اللوحة',
  2: 'السهم المحجوب يكلفك قلباً.. ابدأ بمن على الأطراف',
  6: 'الأسهم الذهبية مقفلة: أخرج سهم المفتاح الأخضر أولاً',
  11: 'الرقم في دائرة بيضاء متجمد، ويذوب بخروج السهم ذي الرقم الأزرق المماثل',
  14: 'السهم المتفجر يحطم الكويكبات الملاصقة له عند خروجه',
  21: 'الثقب الأسود ينقل السهم إلى توأمه فيكمل بنفس الاتجاه',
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

class _Ring extends _Fx {
  _Ring(this.pos, this.color, this.radius, double t0, double life) : super(t0, life);
  final Offset pos;
  final Color color;
  final double radius;
}

class _Float extends _Fx {
  _Float(this.pos, this.text, this.color, double t0) : super(t0, .9);
  final Offset pos;
  final String text;
  final Color color;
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
  final _fx = <_Fx>[];
  var hearts = 3, mistakes = 0, combo = 0, seconds = 0, gained = 0, revived = false;
  int? hintId;
  bool? won;
  bool showResult = false;
  Offset light = Offset.zero;
  double shakeAt = -10, startAt = 0;
  Timer? _timer, _end;

  double get now => _clock.elapsedMicroseconds / 1e6;
  bool get boss => mode == Mode.level && level % 10 == 0;
  int get world => mode == Mode.level ? (level - 1) ~/ 10 : mode.index - 1;

  @override
  void initState() {
    super.initState();
    _start();
    _ticker = createTicker((_) {
      final t = now;
      _fx.removeWhere((f) => t - f.t0 > f.life);
      _tick.value++;
    })
      ..start();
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
    _fx.clear();
    hearts = mode == Mode.oneHeart ? 1 : 3;
    mistakes = combo = gained = 0;
    revived = false;
    hintId = null;
    won = null;
    showResult = false;
    startAt = now;
    light = Offset(board.w / 2, board.h / 2);
    if (mode == Mode.timed) {
      seconds = 20 + board.arrows.length * 3;
      _runTimer();
    }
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
      _fx.add(_Particle(at, Offset(cos(a), sin(a)) * v, color, .05 + _rand.nextDouble() * .12, now,
          .5 + _rand.nextDouble() * .7));
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(text, textAlign: TextAlign.center),
          duration: const Duration(milliseconds: 1600)));
  }

  void _tap(Offset p, double cell) {
    if (won != null) return;
    if (mode == Mode.dark) {
      final seen = (p - light).distance < 2.8;
      light = p;
      if (!seen) return;
    }
    Arrow? target;
    var best = max(.6, 18 / cell); // هامش لمس مريح حتى مع الخلايا الصغيرة
    for (final a in board.arrows) {
      if (a.gone) continue;
      for (var i = 0; i + 1 < a.cells.length; i++) {
        final s = _center(a.cells[i]), v = _center(a.cells[i + 1]) - s;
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
    final head = _center(a.head);
    if (why == Block.locked || why == Block.frozen) {
      combo = 0;
      _fx.add(_Move(a, const [], now, .3, .15));
      Sfx.play('lock');
      Sfx.buzz();
      _toast(why == Block.locked ? 'مقفل! أخرج سهم المفتاح أولاً' : 'متجمد! أخرج السهم الذي يحمل رقمه أولاً');
    } else if (why == Block.path) {
      combo = 0;
      mistakes++;
      hearts--;
      shakeAt = now;
      _fx.add(_Move(a, const [], now, .45, min(board.hit(a)! + .3, 2)));
      _fx.add(_Ring(head, Colors.redAccent, 1.6, now, .45));
      Sfx.play('bad');
      Sfx.buzz(true);
      if (hearts <= 0) _finish(false);
    } else {
      final path = [...a.cells, ...board.ray(a.head, a.dir)!];
      final color = colorOf(a);
      _fx.add(_Move(a, path, now, .4 + path.length * .022, 0));
      final broken = board.remove(a);
      if (hintId == a.id) hintId = null;
      combo++;
      gained += 1 + combo ~/ 5;
      store.inc('arrows');
      store.set('combo', max(store.n('combo'), combo));
      _fx.add(_Ring(head, color, 1.4, now, .5));
      for (final c in a.cells) {
        _burst(_center(c), color, 3, 1.4);
      }
      if (combo % 5 == 0) {
        final word = ['رائع!', 'مذهل!', 'خارق!', 'أسطوري!'][min(combo ~/ 5 - 1, 3)];
        _fx.add(_Float(head, '$word ×$combo', Colors.amber, now));
      }
      for (final r in broken) {
        _burst(_center(r), Colors.orangeAccent, 24, 4.5);
        _fx.add(_Ring(_center(r), Colors.orangeAccent, 2.4, now, .6));
      }
      Sfx.play(broken.isEmpty ? 'pop${min(combo - 1, 7)}' : 'boom');
      Sfx.buzz(broken.isNotEmpty);
      if (board.left == 0) _finish(true);
    }
    setState(() {});
  }

  Color colorOf(Arrow a) {
    final palette = skinPalettes[store.n('skin')];
    return switch (a.kind) {
      Kind.normal => palette[a.id % palette.length],
      Kind.key => const Color(0xff5cff5a),
      Kind.gold => const Color(0xffffc12e),
      Kind.ice => a.link >= 0 && !board.arrows[a.link].gone ? const Color(0xffdff8ff) : const Color(0xff8fc2ff),
      Kind.bomb => const Color(0xffff4d3d),
      Kind.warp => const Color(0xffb36bff),
    };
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
      final theme = worlds[world];
      final mid = Offset(board.w / 2, board.h / 2);
      for (var i = 0; i < 4; i++) {
        _fx.add(_Ring(mid, i.isEven ? theme.a : theme.b, board.h * .7, now + i * .18, 1.1));
      }
      for (var i = 0; i < 9; i++) {
        _burst(Offset(_rand.nextDouble() * board.w, _rand.nextDouble() * board.h),
            HSVColor.fromAHSV(1, i * 40.0, .65, 1).toColor(), 28, 6);
      }
      Sfx.play('win');
      Sfx.buzz(true);
    } else {
      if (mode == Mode.endless) store.set('skill', max(0, store.n('skill') - 2));
      gained = 0;
    }
    store.save();
    _end = Timer(Duration(milliseconds: win ? 1400 : 600), () {
      if (!mounted) return;
      setState(() => showResult = true);
      if (fresh.isNotEmpty) _toast('🏆 إنجاز جديد: ${fresh.join('، ')} (+${fresh.length * 50})');
    });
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
    final theme = worlds[world];
    final title = switch (mode) {
      Mode.level => '${boss ? '👑 الزعيم' : 'المرحلة'} $level',
      Mode.endless => 'بلا نهاية #${store.n('endless') + (won == true ? 0 : 1)}',
      Mode.daily => modeNames[mode]!,
      _ => '${modeNames[mode]} ${store.n('c${mode.index}') + (won == true ? 0 : 1)}',
    };
    final tip = mode == Mode.level ? _tips[level] : null;
    final total = board.arrows.length;
    return Shell(
      world: world,
      child: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Row(children: [
              RoundButton(Icons.arrow_back, 'رجوع', () => Navigator.pop(context)),
              Expanded(
                child: Column(children: [
                  Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                  Text(theme.name, style: TextStyle(color: theme.b, fontSize: 12, letterSpacing: 1)),
                ]),
              ),
              RoundButton(Icons.refresh, 'إعادة', () => setState(_start)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Glass(
              color: theme.a,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(children: [
                for (var i = 0; i < (mode == Mode.oneHeart ? 1 : 3); i++)
                  AnimatedScale(
                    scale: i < hearts ? 1 : .7,
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.elasticOut,
                    child: Icon(Icons.favorite,
                        size: 22,
                        color: i < hearts ? const Color(0xffff4d80) : Colors.white24,
                        shadows: i < hearts ? const [Shadow(color: Color(0xffff4d80), blurRadius: 12)] : null),
                  ),
                const SizedBox(width: 14),
                Expanded(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: total == 0 ? 0 : 1 - board.left / total),
                    duration: const Duration(milliseconds: 350),
                    builder: (_, v, __) => ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                          value: v, minHeight: 8, color: theme.b, backgroundColor: Colors.white12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (mode == Mode.timed)
                  Text('⏱ ${max(0, seconds)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17))
                else
                  Text('${total - board.left}/$total', style: const TextStyle(fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
          if (tip != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(tip, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            ),
          Expanded(child: LayoutBuilder(builder: (context, c) {
            final fit = min((c.maxWidth - 24) / board.w, (c.maxHeight - 20) / board.h);
            // سقف لحجم الخلية حتى لا تتضخم الأسهم في المراحل الصغيرة
            final cell = min(fit, max(40.0, MediaQuery.sizeOf(context).shortestSide / 10));
            Offset unit(Offset o) => o / cell;
            return InteractiveViewer(
              key: ObjectKey(board),
              maxScale: 4,
              panEnabled: mode != Mode.dark,
              scaleEnabled: mode != Mode.dark,
              child: Center(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _tap(unit(d.localPosition), cell),
                  onPanUpdate: mode == Mode.dark ? (d) => light = unit(d.localPosition) : null,
                  child: CustomPaint(size: Size(cell * board.w, cell * board.h), painter: _Painter(this, cell)),
                ),
              ),
            );
          })),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
            child: SizedBox(
              height: 56,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Tappable(
                  onTap: won == null ? _hint : null,
                  child: Glass(
                    color: Colors.amber,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.lightbulb, color: Colors.amber),
                      const SizedBox(width: 8),
                      Text(store.hints > 0 ? 'تلميح × ${store.hints}' : 'تلميح — $hintPrice',
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                    ]),
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, a) =>
                      ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child),
                  child: combo < 2
                      ? const SizedBox.shrink()
                      : Padding(
                          key: ValueKey(combo),
                          padding: const EdgeInsetsDirectional.only(start: 16),
                          child: Text('كومبو ×$combo',
                              style: const TextStyle(
                                  color: Colors.amber,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  shadows: [Shadow(color: Colors.orange, blurRadius: 16)])),
                        ),
                ),
              ]),
            ),
          ),
        ]),
        if (showResult) _result(theme),
      ]),
    );
  }

  Widget _result(WorldTheme theme) {
    final win = won == true;
    final stars = max(1, 3 - mistakes);
    return ColoredBox(
      color: const Color(0xb3000008),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.scale(scale: .6 + .4 * v, child: child),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Glass(
                color: win ? theme.b : Colors.redAccent,
                padding: const EdgeInsets.all(26),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(win ? (mistakes == 0 ? '✨ Perfect Clear' : 'أحسنت!') : 'انتهت المحاولة',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          shadows: [Shadow(color: win ? theme.b : Colors.red, blurRadius: 24)])),
                  const SizedBox(height: 16),
                  if (win) ...[
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < 3; i++)
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: const Duration(milliseconds: 1400),
                          curve: Interval(.2 + i * .2, .6 + i * .2, curve: Curves.easeOutBack),
                          builder: (_, v, __) => Transform.scale(
                            scale: v,
                            child: Icon(Icons.star_rounded,
                                size: i == 1 ? 76 : 58,
                                color: i < stars ? Colors.amber : Colors.white24,
                                shadows: i < stars ? const [Shadow(color: Colors.orange, blurRadius: 22)] : null),
                          ),
                        ),
                    ]),
                    TweenAnimationBuilder<int>(
                      tween: IntTween(begin: 0, end: gained),
                      duration: const Duration(milliseconds: 900),
                      builder: (_, v, __) => Text('+$v عملة',
                          style: const TextStyle(fontSize: 22, color: Colors.amber, fontWeight: FontWeight.w900)),
                    ),
                  ],
                  const SizedBox(height: 22),
                  if (win && mode != Mode.daily)
                    GlowButton(label: 'التالي', onTap: _next)
                  else if (!win) ...[
                    GlowButton(label: 'حاول مجدداً', onTap: () => setState(_start)),
                    if (!revived && store.coins >= revivePrice)
                      TextButton(onPressed: _revive, child: const Text('قلب إضافي — $revivePrice عملة')),
                  ],
                  const SizedBox(height: 8),
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
                ]),
              ),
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

  void _text(Canvas c, String s, Offset at, double size, Color color, {String? family, double glow = 0}) {
    final t = TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(
              fontSize: size,
              fontFamily: family,
              color: color,
              fontWeight: FontWeight.w900,
              shadows: glow > 0 ? [Shadow(color: color, blurRadius: glow)] : null)),
      textDirection: TextDirection.rtl,
    )..layout();
    t.paint(c, at - Offset(t.width / 2, t.height / 2));
    t.dispose();
  }

  void _icon(Canvas c, IconData i, Offset at, double size, Color color) =>
      _text(c, String.fromCharCode(i.codePoint), at, size, color, family: i.fontFamily);

  /// أجزاء المسار بين [from] و[to] (بوحدة الخلية) بإحداثيات الشاشة.
  List<List<Offset>> _runs(Arrow a, List<int> path, double from, double to) {
    final pts = <Offset>[for (final i in path) g._center(i)];
    final d = Offset(dirX[a.dir].toDouble(), dirY[a.dir].toDouble());
    for (var i = 0; i < a.cells.length + 4; i++) {
      pts.add(pts.last + d);
    }
    final runs = <List<Offset>>[];
    var at = 0.0;
    for (var i = 0; i + 1 < pts.length && at < to; i++) {
      // القفزة بين البوابتين لا تُرسم ولا تُحسب من الطول
      if (i + 1 >= a.cells.length && i + 1 < path.length && g.board.portals[path[i]] == path[i + 1]) continue;
      final s = max(from - at, 0.0), e = min(to - at, 1.0);
      if (e > s) {
        final v = pts[i + 1] - pts[i];
        final p = (pts[i] + v * s) * cell, q = (pts[i] + v * e) * cell;
        if (runs.isEmpty || (runs.last.last - p).distance > 1) runs.add([p]);
        runs.last.add(q);
      }
      at += 1;
    }
    return runs;
  }

  void _frame(Canvas canvas, Rect rect, double t) {
    final theme = worlds[g.world];
    final panel = RRect.fromRectAndRadius(rect.inflate(9), const Radius.circular(22));
    canvas.drawRRect(panel, Paint()..color = const Color(0x8003040e));
    final hurt = max(0.0, 1 - (t - g.shakeAt) / .5);
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = SweepGradient(
        colors: [theme.a, theme.a.withValues(alpha: .05), theme.b, theme.b.withValues(alpha: .05), theme.a],
        transform: GradientRotation(t * .9),
      ).createShader(rect);
    canvas.drawRRect(panel, border);
    canvas.drawRRect(
        panel,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..color = Color.lerp(theme.a, Colors.redAccent, hurt)!.withValues(alpha: .1 + .5 * hurt));
  }

  void _portals(Canvas canvas, double t) {
    var pair = 0;
    for (final e in g.board.portals.entries.where((e) => e.key < e.value)) {
      final col = pair++ == 0 ? const Color(0xffd36bff) : const Color(0xff3affd4);
      for (final p in [e.key, e.value]) {
        final o = g._center(p) * cell;
        canvas.drawCircle(o, cell * .62, Paint()..color = col.withValues(alpha: .14));
        canvas.drawCircle(o, cell * .34, Paint()..color = Colors.black);
        for (var k = 0; k < 3; k++) {
          canvas.drawArc(
              Rect.fromCircle(center: o, radius: cell * (.46 - k * .11)),
              t * (2 + k) + k * 2.1,
              3.6,
              false,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = cell * .07
                ..color = col.withValues(alpha: 1 - k * .25));
        }
      }
    }
  }

  void _rocks(Canvas canvas) {
    for (final r in g.board.rocks) {
      final o = g._center(r) * cell, rand = Random(r);
      final rock = Path()
        ..addPolygon([
          for (var i = 0; i < 9; i++) o + Offset(cos(i * pi / 4.5), sin(i * pi / 4.5)) * cell * (.33 + rand.nextDouble() * .15)
        ], true);
      canvas.drawCircle(o, cell * .55, Paint()..color = const Color(0x22ff9a4d));
      canvas.drawPath(
          rock,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(-.5, -.6),
              radius: .9,
              colors: [Color(0xffc3b6ad), Color(0xff6b5a55), Color(0xff241c22)],
            ).createShader(Rect.fromCircle(center: o, radius: cell * .48)));
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(o + Offset(rand.nextDouble() - .5, rand.nextDouble() - .5) * cell * .4,
            cell * (.04 + rand.nextDouble() * .05), Paint()..color = const Color(0x66000000));
      }
    }
  }

  void _badge(Canvas canvas, Offset o, Color fill, Color edge) {
    canvas.drawCircle(o, cell * .42, Paint()..color = edge.withValues(alpha: .25));
    canvas.drawCircle(o, cell * .32, Paint()..color = fill);
    canvas.drawCircle(
        o,
        cell * .32,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1.0, cell * .05)
          ..color = edge);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final b = g.board, t = g.now, rect = Offset.zero & size;
    final shake = t - g.shakeAt;
    canvas.save();
    if (shake < .35) canvas.translate(sin(shake * 60) * 7 * (1 - shake / .35), 0);
    _frame(canvas, rect, t);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect.inflate(9), const Radius.circular(22)));

    for (var i = 0; i < b.w * b.h; i++) {
      canvas.drawCircle(g._center(i) * cell, cell * .035, Paint()..color = const Color(0x2effffff));
    }
    _portals(canvas, t);
    _rocks(canvas);

    // ظهور متتابع للأسهم في بداية المرحلة
    final stagger = .9 / max(1, b.arrows.length);
    for (final a in b.arrows) {
      if (a.gone) continue;
      final reveal = Curves.easeOutCubic.transform(((t - g.startAt - a.id * stagger) / .5).clamp(0.0, 1.0));
      if (reveal == 0) continue;
      final bump = g._fx.whereType<_Move>().where((m) => m.arrow == a && m.path.isEmpty).lastOrNull;
      var shift = 0.0;
      var color = g.colorOf(a);
      if (a.kind == Kind.gold) color = Color.lerp(color, Colors.white, max(0, sin(t * 3 + a.id)) * .35)!;
      if (bump != null) {
        final k = ((t - bump.t0) / bump.life).clamp(0.0, 1.0);
        shift = sin(k * pi) * bump.dist;
        color = Color.lerp(color, Colors.red, sin(k * pi))!;
      }
      final path = shift > 0 ? [...a.cells, ...b.ray(a.head, a.dir)!] : a.cells;
      final cycle = (t * .45 + a.id * .137) % 2.2;
      drawBeam(canvas, _runs(a, path, shift, shift + (a.cells.length - 1) * reveal), color, cell,
          pulse: cycle < 1 ? cycle : null);
    }

    // علامات الأنواع الخاصة
    bool hasIcon(Arrow a) => a.kind != Kind.normal && a.kind != Kind.ice;
    for (final a in b.arrows) {
      if (a.gone || !hasIcon(a) || t - g.startAt < 1) continue;
      final icon = switch (a.kind) {
        Kind.key => Icons.vpn_key,
        Kind.gold => b.keyPresent ? Icons.lock : Icons.lock_open,
        Kind.bomb => Icons.local_fire_department,
        _ => Icons.cyclone,
      };
      final tail = g._center(a.cells.first) * cell, color = g.colorOf(a);
      _badge(canvas, tail, const Color(0xff0b0e22), color);
      _icon(canvas, icon, tail, cell * .44, color);
    }

    var link = 0;
    final used = <int, int>{};
    for (final a in b.arrows) {
      if (a.link < 0) continue;
      link++;
      final other = b.arrows[a.link];
      if (a.gone || other.gone || t - g.startAt < 1) continue;
      for (final (x, frozen) in [(a, true), (other, false)]) {
        final slot = used[x.id] = (used[x.id] ?? (hasIcon(x) ? 0 : -1)) + 1;
        final o = g._center(x.cells[slot % x.cells.length]) * cell;
        const blue = Color(0xff1466c8), ice = Color(0xffeafbff);
        _badge(canvas, o, frozen ? ice : blue, frozen ? blue : ice);
        _text(canvas, '$link', o, cell * .42, frozen ? blue : ice);
      }
    }

    // المذنبات الخارجة مع ذيل ضوئي
    for (final m in g._fx.whereType<_Move>().where((m) => m.path.isNotEmpty)) {
      final k = ((t - m.t0) / m.life).clamp(0.0, 1.0);
      final from = k * k * m.path.length + k * .5, len = m.arrow.cells.length - 1;
      final color = g.colorOf(m.arrow);
      for (final run in _runs(m.arrow, m.path, max(0, from - 3), from)) {
        for (var i = 1; i < run.length; i++) {
          canvas.drawLine(
              run[i - 1],
              run[i],
              Paint()
                ..strokeCap = StrokeCap.round
                ..strokeWidth = cell * .3
                ..color = color.withValues(alpha: .18 * (1 - k)));
        }
      }
      drawBeam(canvas, _runs(m.arrow, m.path, from, from + len), color, cell, alpha: 1 - k * k * k);
    }

    if (g.mode == Mode.dark && g.won == null) {
      final area = Rect.fromCircle(center: g.light * cell, radius: cell * 3.6);
      canvas.drawRect(
          rect.inflate(10),
          Paint()
            ..shader = const RadialGradient(
              colors: [Colors.transparent, Colors.transparent, Color(0xfc020208)],
              stops: [0, .62, 1],
            ).createShader(area));
    }

    if (g.hintId != null) {
      final a = b.arrows[g.hintId!];
      final pulse = (sin(t * 6) + 1) / 2;
      drawBeam(canvas, _runs(a, a.cells, 0, a.cells.length - 1.0), Color.lerp(g.colorOf(a), Colors.white, pulse)!, cell,
          pulse: (t * 1.2) % 1);
      for (var i = 0; i < 2; i++) {
        final k = (t * .9 + i * .5) % 1;
        canvas.drawCircle(
            g._center(a.head) * cell,
            cell * (.4 + k * 1.2),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
              ..color = Colors.white.withValues(alpha: 1 - k));
      }
    }
    canvas.restore();

    final effect = store.n('effect');
    for (final f in g._fx) {
      final age = t - f.t0;
      if (age < 0) continue;
      final k = (age / f.life).clamp(0.0, 1.0);
      if (f is _Ring) {
        canvas.drawCircle(
            f.pos * cell,
            f.radius * cell * Curves.easeOut.transform(k),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * .2 * (1 - k)
              ..color = f.color.withValues(alpha: (1 - k) * .8));
      } else if (f is _Float) {
        _text(canvas, f.text, f.pos * cell - Offset(0, 40 * k + 14), 22, f.color.withValues(alpha: 1 - k * k),
            glow: 12);
      } else if (f is _Particle) {
        final o = (f.pos + f.vel * age * (1 - k * .5) + Offset(0, (effect == 2 ? -1.5 : 2) * age * age)) * cell;
        final paint = Paint()
          ..blendMode = BlendMode.plus
          ..color = f.color.withValues(alpha: 1 - k);
        final r = f.size * cell;
        if (effect == 1) {
          canvas.drawPath(
              Path()
                ..addPolygon([
                  for (var i = 0; i < 8; i++) o + Offset(cos(i * pi / 4), sin(i * pi / 4)) * (i.isEven ? r * 2 : r * .5)
                ], true),
              paint);
        } else if (effect == 2) {
          canvas.drawCircle(o, r * 1.4, paint..style = PaintingStyle.stroke);
        } else {
          canvas.drawCircle(o, r * (1 - k * .5), paint);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}
