import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'game.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff4d7cff), brightness: Brightness.dark),
          scaffoldBackgroundColor: const Color(0xff070a18),
        ),
        home: const Home(),
      );
}

void _open(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

class _Page extends StatelessWidget {
  const _Page(this.title, this.builder);
  final String title;
  final List<Widget> Function(BuildContext) builder;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            ListenableBuilder(
              listenable: store,
              builder: (_, __) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('🪙 ${store.coins}', style: const TextStyle(fontSize: 18)),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListenableBuilder(
                listenable: store,
                builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: builder(context)),
              ),
            ),
          ),
        ),
      );
}

Widget _tile(IconData icon, String title, String sub, Color color, VoidCallback? onTap) => Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(backgroundColor: color.withValues(alpha: .18), child: Icon(icon, color: color)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(sub),
        onTap: onTap,
      ),
    );

class Home extends StatelessWidget {
  const Home({super.key});

  void _toggle(String key, bool on) {
    store.set(key, on ? 0 : 1);
    store.save();
  }

  @override
  Widget build(BuildContext context) => _Page('', (context) {
        final next = store.nextLevel;
        final done = store.n('lastDaily') == dayKey(DateTime.now());
        return [
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [Color(0xff4de1ff), Color(0xffb77bff)]).createShader(r),
            child: const Text('ARROWVERSE',
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 2)),
          ),
          const Text('عالم من ألغاز الأسهم', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
          const SizedBox(height: 24),
          FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.all(20)),
            onPressed: () => _open(context, GameScreen(mode: Mode.level, level: next)),
            icon: const Icon(Icons.play_arrow),
            label: Text('العب — المرحلة $next', style: const TextStyle(fontSize: 20)),
          ),
          const SizedBox(height: 16),
          _tile(Icons.public, 'العوالم', '${store.stars.length} / 50 مرحلة', Colors.cyanAccent,
              () => _open(context, const Levels())),
          _tile(Icons.today, 'اللغز اليومي', done ? 'تم حل لغز اليوم ✓ — سلسلة ${store.streak}' : 'مكافأة 50 🪙 — سلسلة ${store.streak}',
              Colors.orangeAccent, () => _open(context, const GameScreen(mode: Mode.daily))),
          _tile(Icons.all_inclusive, 'بلا نهاية', 'تتكيف مع مستواك — حللت ${store.n('endless')}', Colors.purpleAccent,
              () => _open(context, const GameScreen(mode: Mode.endless))),
          _tile(Icons.bolt, 'التحديات', 'قلب واحد • الظلام • سباق الوقت', Colors.redAccent,
              () => _open(context, const Challenges())),
          _tile(Icons.palette, 'المظاهر', 'أشكال الأسهم ومؤثراتها', Colors.pinkAccent,
              () => _open(context, const Shop())),
          _tile(Icons.emoji_events, 'الإنجازات', '${achievements.where(store.unlocked).length} / ${achievements.length}',
              Colors.amber, () => _open(context, const Achievements())),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
                tooltip: 'الصوت',
                onPressed: () => _toggle('sound', store.sound),
                icon: Icon(store.sound ? Icons.volume_up : Icons.volume_off)),
            IconButton(
                tooltip: 'الاهتزاز',
                onPressed: () => _toggle('haptics', store.haptics),
                icon: Icon(store.haptics ? Icons.vibration : Icons.phone_android)),
          ]),
        ];
      });
}

class Levels extends StatelessWidget {
  const Levels({super.key});

  @override
  Widget build(BuildContext context) => _Page('العوالم', (context) => [
        for (var w = 0; w < 5; w++)
          Card(
            color: worldColors[w],
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Text(worldNames[w], style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: 5,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: [for (var i = w * 10 + 1; i <= w * 10 + 10; i++) _level(context, i)],
                ),
              ]),
            ),
          ),
      ]);

  Widget _level(BuildContext context, int i) {
    final open = i == 1 || store.starsOf(i - 1) > 0;
    final stars = store.starsOf(i);
    return FilledButton.tonal(
      style: FilledButton.styleFrom(
          padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      onPressed: open ? () => _open(context, GameScreen(mode: Mode.level, level: i)) : null,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(!open ? '🔒' : (i % 10 == 0 ? '👑' : '$i'), style: const TextStyle(fontSize: 18)),
          if (stars > 0) Text('★' * stars, style: const TextStyle(color: Colors.amber, fontSize: 11)),
        ]),
      ),
    );
  }
}

class Challenges extends StatelessWidget {
  const Challenges({super.key});

  @override
  Widget build(BuildContext context) => _Page('التحديات', (context) {
        Widget item(Mode m, IconData i, String d, Color c) => _tile(i, modeNames[m]!,
            '$d\nالمستوى ${store.n('c${m.index}') + 1}', c, () => _open(context, GameScreen(mode: m)));
        return [
          item(Mode.oneHeart, Icons.favorite, 'خطأ واحد ينهي المحاولة', Colors.pinkAccent),
          item(Mode.dark, Icons.flashlight_on, 'اسحب لتحريك الضوء، واضغط داخله', Colors.indigoAccent),
          item(Mode.timed, Icons.timer, 'أفرغ اللوحة قبل انتهاء الوقت', Colors.orangeAccent),
        ];
      });
}

class Shop extends StatelessWidget {
  const Shop({super.key});

  @override
  Widget build(BuildContext context) => _Page('المظاهر', (context) {
        List<Widget> group(String title, String type, List<Skin> items, IconData icon) => [
              Padding(padding: const EdgeInsets.all(8), child: Text(title, style: const TextStyle(fontSize: 18))),
              for (var i = 0; i < items.length; i++)
                _tile(
                  icon,
                  items[i].name,
                  store.n(type) == i ? 'مستخدم ✓' : (store.owns(type, i) ? 'اضغط للاستخدام' : '${items[i].price} 🪙'),
                  Color(items[i].color),
                  () {
                    if (!store.choose(type, i, items[i].price)) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(const SnackBar(content: Text('عملاتك لا تكفي بعد')));
                    }
                  },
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
  Widget build(BuildContext context) => _Page('الإنجازات', (context) => [
        for (final a in achievements)
          _tile(
            store.unlocked(a) ? Icons.emoji_events : Icons.lock_outline,
            a.name,
            '${a.desc} — ${a.value(store).clamp(0, a.goal)}/${a.goal}',
            store.unlocked(a) ? Colors.amber : Colors.blueGrey,
            null,
          ),
      ]);
}
