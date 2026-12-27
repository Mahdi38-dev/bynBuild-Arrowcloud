import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'fx.dart';
import 'game.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  await store.load();
  Sfx.init();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ARROWVERSE',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff6c4dff), brightness: Brightness.dark),
          scaffoldBackgroundColor: const Color(0xff02030c),
        ),
        home: const Home(),
      );
}

void _open(BuildContext context, Widget page) => Navigator.push(context, fadeRoute(page));

/// صفحة فرعية بعنوان وزر رجوع.
class _Page extends StatelessWidget {
  const _Page(this.title, this.builder, {this.world = 0});
  final String title;
  final int world;
  final List<Widget> Function(BuildContext) builder;

  @override
  Widget build(BuildContext context) => Shell(
        world: world,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(children: [
              _Header(title),
              Expanded(
                child: ListenableBuilder(
                  listenable: store,
                  builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: builder(context)),
                ),
              ),
            ]),
          ),
        ),
      );
}

class _Header extends StatelessWidget {
  const _Header(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        child: Row(children: [
          RoundButton(Icons.arrow_back, 'رجوع', () => Navigator.pop(context)),
          Expanded(
            child: Text(title,
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          ),
          const CoinChip(),
        ]),
      );
}

Widget _card(IconData icon, String title, String sub, Color color, VoidCallback? onTap, {Widget? extra}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Tappable(
        onTap: onTap,
        child: Glass(
          color: color,
          child: Row(children: [
            Orb(icon, color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                Text(sub, style: const TextStyle(color: Colors.white60)),
                if (extra != null) Padding(padding: const EdgeInsets.only(top: 8), child: extra),
              ]),
            ),
          ]),
        ),
      ),
    );

/// شعار متحرك: كوكب تدور حوله أسهم.
class _Hero extends StatefulWidget {
  const _Hero();

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(height: 210, width: double.infinity, child: CustomPaint(painter: _HeroPainter(_c))),
        AnimatedBuilder(
          animation: _c,
          builder: (_, child) => ShaderMask(
            shaderCallback: (r) => LinearGradient(
              colors: const [Color(0xff35e6ff), Colors.white, Color(0xffb36bff), Color(0xffff4fc8), Color(0xff35e6ff)],
              tileMode: TileMode.repeated,
              transform: GradientRotation(sin(_c.value * 2 * pi) * .6),
            ).createShader(r),
            child: child,
          ),
          child: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('ARROWVERSE',
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 6)),
          ),
        ),
        const Text('حرِّر المجرة.. سهماً بعد سهم', style: TextStyle(color: Colors.white70, letterSpacing: 1)),
      ]);
}

class _HeroPainter extends CustomPainter {
  _HeroPainter(this.t) : super(repaint: t);
  final Animation<double> t;

  @override
  void paint(Canvas canvas, Size s) {
    final o = s.center(Offset.zero), a = t.value * 2 * pi;
    const colors = [Color(0xff35e6ff), Color(0xffff4fc8), Color(0xffffc12e)];

    // أقواس مدارية مائلة، بعضها خلف الكوكب وبعضها أمامه
    void orbits(bool front) {
      for (var i = 0; i < 3; i++) {
        final angle = a * (i == 1 ? -1 : 1) + i * 2.1;
        final rx = 92.0 + i * 20, ry = 26.0 + i * 9, tilt = -.35 + i * .35;
        if ((sin(angle) > 0) != front) continue;
        final run = [
          for (var k = 0; k <= 18; k++) () {
            final q = angle - (i == 1 ? -1 : 1) * (18 - k) * .065;
            final x = cos(q) * rx, y = sin(q) * ry;
            return o + Offset(x * cos(tilt) - y * sin(tilt), x * sin(tilt) + y * cos(tilt));
          }()
        ];
        drawBeam(canvas, [run], colors[i], 30);
      }
    }

    orbits(false);
    final r = 58.0 + sin(a * 2) * 2;
    canvas.drawCircle(o, r * 1.6, Paint()..color = const Color(0x146c4dff));
    canvas.drawCircle(o, r * 1.3, Paint()..color = const Color(0x226c4dff));
    canvas.drawCircle(
        o,
        r,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-.45, -.5),
            radius: 1,
            colors: [Color(0xff9d8cff), Color(0xff3a22a8), Color(0xff0b0630)],
          ).createShader(Rect.fromCircle(center: o, radius: r)));
    Offset at(double x, double y) => o + Offset(x, y);
    drawBeam(canvas, [
      [at(-24, 30), at(-24, 2), at(8, 2), at(8, -20)]
    ], const Color(0xff6ff7ff), 44, pulse: (t.value * 4) % 1);
    drawBeam(canvas, [
      [at(-4, 24), at(20, 24)]
    ], const Color(0xffffc12e), 34);
    orbits(true);
  }

  @override
  bool shouldRepaint(_HeroPainter old) => false;
}

class Home extends StatelessWidget {
  const Home({super.key});

  void _toggle(String key, bool on) {
    store.set(key, on ? 0 : 1);
    store.save();
  }

  Widget _tile(BuildContext context, IconData icon, String title, String sub, Color color, Widget page) => Tappable(
        onTap: () => _open(context, page),
        child: Glass(
          color: color,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Orb(icon, color),
            const SizedBox(height: 8),
            FittedBox(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900))),
            FittedBox(child: Text(sub, style: const TextStyle(color: Colors.white60, fontSize: 12))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Shell(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListenableBuilder(
              listenable: store,
              builder: (context, _) {
                final next = store.nextLevel;
                final done = store.n('lastDaily') == dayKey(DateTime.now());
                final tiles = [
                  _tile(context, Icons.public, 'خريطة المجرة', '${store.stars.length} / 50', const Color(0xff35c8ff),
                      const Levels()),
                  _tile(context, Icons.today, 'اللغز اليومي', done ? 'تم ✓  سلسلة ${store.streak}' : 'مكافأة 50',
                      const Color(0xffff9a3d), const GameScreen(mode: Mode.daily)),
                  _tile(context, Icons.all_inclusive, 'بلا نهاية', 'حللت ${store.n('endless')}',
                      const Color(0xffa56bff), const GameScreen(mode: Mode.endless)),
                  _tile(context, Icons.bolt, 'التحديات', '3 قواعد خاصة', const Color(0xffff4d6d), const Challenges()),
                  _tile(context, Icons.palette, 'المظاهر', 'أسهم ومؤثرات', const Color(0xffff4fc8), const Shop()),
                  _tile(context, Icons.emoji_events, 'الإنجازات',
                      '${achievements.where(store.unlocked).length} / ${achievements.length}', const Color(0xffffc12e),
                      const Achievements()),
                ];
                return ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 20), children: [
                  Row(children: [
                    RoundButton(store.sound ? Icons.volume_up : Icons.volume_off, 'الصوت',
                        () => _toggle('sound', store.sound)),
                    const SizedBox(width: 10),
                    RoundButton(store.haptics ? Icons.vibration : Icons.phone_android, 'الاهتزاز',
                        () => _toggle('haptics', store.haptics)),
                    const Spacer(),
                    const CoinChip(),
                  ]),
                  const _Hero(),
                  const SizedBox(height: 22),
                  Center(
                    child: Pulse(
                      builder: (v) => GlowButton(
                        label: '▶  العب',
                        sub: 'المرحلة $next • ${worlds[(next - 1) ~/ 10].name}',
                        glow: v,
                        onTap: () => _open(context, GameScreen(mode: Mode.level, level: next)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  for (var i = 0; i < tiles.length; i += 3)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        for (var j = i; j < i + 3; j++) ...[
                          if (j > i) const SizedBox(width: 10),
                          Expanded(child: tiles[j]),
                        ],
                      ]),
                    ),
                ]);
              },
            ),
          ),
        ),
      );
}

const _headerHeight = 120.0, _rowHeight = 92.0;

/// خريطة المجرة: مسار متعرج من الكواكب.
class Levels extends StatefulWidget {
  const Levels({super.key});

  @override
  State<Levels> createState() => _LevelsState();
}

class _LevelsState extends State<Levels> {
  late final _scroll = ScrollController(
      initialScrollOffset: max(
          0,
          ((store.nextLevel - 1) ~/ 10 + 1) * _headerHeight + (store.nextLevel - 1) * _rowHeight - 260));

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static double _x(int i, double width) => width / 2 + sin(i * .95) * width * .3;

  @override
  Widget build(BuildContext context) => Shell(
        world: (store.nextLevel - 1) ~/ 10,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(children: [
              const _Header('خريطة المجرة'),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) => ListenableBuilder(
                    listenable: store,
                    builder: (context, _) => ListView.builder(
                      controller: _scroll,
                      itemCount: 55,
                      itemBuilder: (context, index) {
                        final w = index ~/ 11, j = index % 11;
                        return j == 0 ? _world(w) : _node(context, w * 10 + j, c.maxWidth);
                      },
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _world(int w) {
    final theme = worlds[w];
    var stars = 0;
    for (var i = w * 10 + 1; i <= w * 10 + 10; i++) {
      stars += store.starsOf(i);
    }
    return SizedBox(
      height: _headerHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Glass(
          color: theme.a,
          child: Row(children: [
            Orb(const [Icons.rocket_launch, Icons.ac_unit, Icons.location_city, Icons.dark_mode, Icons.all_inclusive][w],
                theme.a,
                size: 54),
            const SizedBox(width: 14),
            Expanded(
              child: Text(theme.name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            ),
            const Icon(Icons.star_rounded, color: Colors.amber),
            Text(' $stars/30', style: const TextStyle(fontWeight: FontWeight.w900)),
          ]),
        ),
      ),
    );
  }

  Widget _node(BuildContext context, int i, double width) {
    final theme = worlds[(i - 1) ~/ 10];
    final stars = store.starsOf(i);
    final open = i == 1 || store.starsOf(i - 1) > 0;
    final current = open && stars == 0;
    final boss = i % 10 == 0;
    final size = boss ? 70.0 : 56.0;
    final x = _x(i, width);

    Widget planet(double glow) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: const Alignment(-.4, -.5),
              colors: open
                  ? [Color.lerp(theme.b, Colors.white, .35)!, theme.a, Color.lerp(theme.a, Colors.black, .75)!]
                  : const [Color(0xff3b3f57), Color(0xff1b1d2e), Color(0xff0c0d18)],
            ),
            border: Border.all(color: boss ? Colors.amber : Colors.white.withValues(alpha: open ? .5 : .12), width: 2),
            boxShadow: open
                ? [BoxShadow(color: theme.a.withValues(alpha: .55), blurRadius: 14 + 20 * glow, spreadRadius: 5 * glow)]
                : null,
          ),
          child: !open
              ? const Icon(Icons.lock, size: 20, color: Colors.white38)
              : boss
                  ? const Icon(Icons.emoji_events, color: Colors.amber, size: 34)
                  : Text('$i', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Colors.white)),
        );

    return SizedBox(
      height: _rowHeight,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _TrailPainter(
                (_x(i - 1, width) + x) / 2, x, (_x(i + 1, width) + x) / 2, stars > 0 ? theme.b : Colors.white24),
          ),
        ),
        Positioned(
          left: x - size / 2,
          top: (_rowHeight - size) / 2,
          child: Tappable(
            onTap: open ? () => _open(context, GameScreen(mode: Mode.level, level: i)) : null,
            child: current ? Pulse(builder: planet) : planet(0),
          ),
        ),
        if (stars > 0)
          Positioned(
            left: x - 30,
            bottom: -2,
            width: 60,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var s = 0; s < 3; s++)
                Icon(Icons.star_rounded, size: 17, color: s < stars ? Colors.amber : Colors.white24),
            ]),
          ),
      ]),
    );
  }
}

class _TrailPainter extends CustomPainter {
  _TrailPainter(this.from, this.mid, this.to, this.color);
  final double from, mid, to;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final path = Path()
      ..moveTo(from, 0)
      ..quadraticBezierTo(mid, s.height * .2, mid, s.height / 2)
      ..quadraticBezierTo(mid, s.height * .8, to, s.height);
    for (final m in path.computeMetrics()) {
      for (var d = 4.0; d < m.length; d += 12) {
        final p = m.getTangentForOffset(d)!.position;
        canvas.drawCircle(p, 5, Paint()..color = color.withValues(alpha: color.a * .2));
        canvas.drawCircle(p, 2.2, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) => old.color != color || old.mid != mid;
}

class Challenges extends StatelessWidget {
  const Challenges({super.key});

  @override
  Widget build(BuildContext context) => _Page('التحديات', world: 3, (context) {
        Widget item(Mode m, IconData i, String d, Color c) => _card(i, modeNames[m]!,
            '$d\nالمستوى ${store.n('c${m.index}') + 1}', c, () => _open(context, GameScreen(mode: m)));
        return [
          item(Mode.oneHeart, Icons.favorite, 'خطأ واحد ينهي المحاولة', Colors.pinkAccent),
          item(Mode.dark, Icons.flashlight_on, 'اسحب لتحريك الضوء، واضغط داخله', Colors.indigoAccent),
          item(Mode.timed, Icons.timer, 'أفرغ اللوحة قبل انتهاء الوقت', Colors.orangeAccent),
        ];
      });
}

class _Preview extends CustomPainter {
  _Preview(this.palette);
  final List<Color> palette;

  @override
  void paint(Canvas canvas, Size s) {
    for (var i = 0; i < palette.length; i++) {
      final x = 14.0 + i * 62;
      drawBeam(canvas, [
        [Offset(x, 22), Offset(x, 8), Offset(x + 34, 8)]
      ], palette[i], 24);
    }
  }

  @override
  bool shouldRepaint(_Preview old) => old.palette != palette;
}

class Shop extends StatelessWidget {
  const Shop({super.key});

  @override
  Widget build(BuildContext context) => _Page('المظاهر', world: 2, (context) {
        List<Widget> group(String title, String type, List<Skin> items, IconData icon) => [
              Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
              for (var i = 0; i < items.length; i++)
                _card(
                  icon,
                  items[i].name,
                  store.n(type) == i ? 'مستخدم ✓' : (store.owns(type, i) ? 'اضغط للاستخدام' : '${items[i].price} عملة'),
                  Color(items[i].color),
                  () {
                    if (!store.choose(type, i, items[i].price)) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(const SnackBar(content: Text('عملاتك لا تكفي بعد')));
                    }
                  },
                  extra: type == 'skin'
                      ? CustomPaint(size: const Size(180, 28), painter: _Preview(skinPalettes[i]))
                      : null,
                ),
            ];
        return [
          ...group('الأسهم', 'skin', skins, Icons.navigation),
          ...group('مؤثر الخروج', 'effect', effects, Icons.auto_awesome),
        ];
      });
}

class Achievements extends StatelessWidget {
  const Achievements({super.key});

  @override
  Widget build(BuildContext context) => _Page('الإنجازات', world: 4, (context) => [
        for (final a in achievements)
          _card(
            store.unlocked(a) ? Icons.emoji_events : Icons.lock_outline,
            a.name,
            '${a.desc} — ${a.value(store).clamp(0, a.goal)}/${a.goal}',
            store.unlocked(a) ? Colors.amber : Colors.blueGrey,
            null,
            extra: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                  value: (a.value(store) / a.goal).clamp(0.0, 1.0), minHeight: 6, color: Colors.amber),
            ),
          ),
      ]);
}
