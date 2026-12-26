import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Skin {
  const Skin(this.name, this.color, this.price);
  final String name;
  final int color, price;
}

const skins = [
  Skin('نيون سماوي', 0xff4de1ff, 0),
  Skin('زمرد', 0xff3ee6a0, 150),
  Skin('وردي ليزر', 0xffff6fb5, 300),
  Skin('لؤلؤ', 0xffe8ecff, 500),
];

const effects = [Skin('شرر', 0xffffb347, 0), Skin('نجوم', 0xfffff07a, 200), Skin('فقاعات', 0xff8fd8ff, 350)];

class Achievement {
  const Achievement(this.id, this.name, this.desc, this.goal, this.value);
  final String id, name, desc;
  final int goal;
  final int Function(Store) value;
}

final achievements = <Achievement>[
  Achievement('first', 'الخطوة الأولى', 'أنهِ أول مرحلة', 1, (s) => s.stars.length),
  Achievement('arrows', 'رامي السهام', 'أخرج 500 سهم', 500, (s) => s.n('arrows')),
  Achievement('combo10', 'سلسلة ذهبية', 'كومبو 10', 10, (s) => s.n('combo')),
  Achievement('combo25', 'لا يُوقف', 'كومبو 25', 25, (s) => s.n('combo')),
  Achievement('perfect', 'الكمال', '10 مراحل بلا أخطاء', 10, (s) => s.n('perfect')),
  for (var i = 0; i < 5; i++)
    Achievement('w$i', 'قاهر الزعيم ${i + 1}', 'أنهِ المرحلة ${(i + 1) * 10}', 1,
        (s) => s.starsOf((i + 1) * 10) > 0 ? 1 : 0),
  Achievement('daily', 'مواظب', 'اللغز اليومي 3 أيام متتالية', 3, (s) => s.n('bestStreak')),
  Achievement('endless', 'بلا نهاية', '10 ألغاز في الوضع اللانهائي', 10, (s) => s.n('endless')),
];

int dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

class Store extends ChangeNotifier {
  Map<String, dynamic> _d = {};
  SharedPreferences? _p;

  Future<void> load() async {
    try {
      _p = await SharedPreferences.getInstance();
      _d = jsonDecode(_p!.getString('save') ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      _d = {};
    }
  }

  void save() {
    _p?.setString('save', jsonEncode(_d));
    notifyListeners();
  }

  int n(String k, [int def = 0]) => _d[k] as int? ?? def;
  void set(String k, int v) => _d[k] = v;
  void inc(String k, [int by = 1]) => _d[k] = n(k) + by;

  Map<String, dynamic> get stars => _d.putIfAbsent('stars', () => <String, dynamic>{}) as Map<String, dynamic>;
  int starsOf(int level) => stars['$level'] as int? ?? 0;
  int get nextLevel {
    for (var i = 1; i <= 50; i++) {
      if (starsOf(i) == 0) return i;
    }
    return 50;
  }

  int get coins => n('coins');
  int get hints => n('hints', 3);
  int get streak {
    final now = DateTime.now();
    final last = n('lastDaily');
    return last == dayKey(now) || last == dayKey(DateTime(now.year, now.month, now.day - 1)) ? n('streak') : 0;
  }

  void winDaily(DateTime day) {
    final key = dayKey(day);
    if (n('lastDaily') >= key) return;
    final prev = dayKey(DateTime(day.year, day.month, day.day - 1));
    set('streak', n('lastDaily') == prev ? n('streak') + 1 : 1);
    set('bestStreak', max(n('bestStreak'), n('streak')));
    set('lastDaily', key);
    inc('coins', 50);
  }

  bool get sound => n('sound', 1) == 1;
  bool get haptics => n('haptics', 1) == 1;

  List<String> _list(String k) => (_d[k] as List?)?.cast<String>().toList() ?? [];
  bool owns(String type, int i) => i == 0 || _list('owned').contains('$type$i');

  /// يشتري إن لزم ثم يختار. يعيد false إذا لم تكفِ العملات.
  bool choose(String type, int i, int price) {
    if (!owns(type, i)) {
      if (coins < price) return false;
      inc('coins', -price);
      _d['owned'] = _list('owned')..add('$type$i');
    }
    set(type, i);
    save();
    return true;
  }

  bool unlocked(Achievement a) => _list('ach').contains(a.id);

  List<String> checkAchievements() {
    final done = _list('ach'), fresh = <String>[];
    for (final a in achievements) {
      if (!done.contains(a.id) && a.value(this) >= a.goal) {
        done.add(a.id);
        fresh.add(a.name);
        inc('coins', 50);
      }
    }
    _d['ach'] = done;
    return fresh;
  }
}

final store = Store();

/// أصوات مولَّدة برمجياً، بلا أي ملفات خارجية.
class Sfx {
  static final Map<String, String> _files = {};
  static final List<AudioPlayer> _pool = [];
  static var _next = 0;

  static Future<void> init() async {
    try {
      await AudioPlayer.global.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          audioFocus: AndroidAudioFocus.none,
          usageType: AndroidUsageType.game,
          contentType: AndroidContentType.sonification,
        ),
      ));
      final dir = Directory.systemTemp.path;
      final noise = Random(1);
      const scale = [0, 2, 4, 7, 9, 12, 14, 16];
      final all = <String, Uint8List>{
        for (var i = 0; i < scale.length; i++)
          'pop$i': _wav(.16, (t) {
            final f = 440 * pow(2, scale[i] / 12);
            return sin(2 * pi * f * (t + t * t * 1.5)) * exp(-22 * t);
          }),
        'bad': _wav(.22, (t) => (sin(2 * pi * 140 * t) > 0 ? .5 : -.5) * exp(-9 * t)),
        'lock': _wav(.09, (t) => sin(2 * pi * 950 * t) * exp(-45 * t)),
        'boom': _wav(.45, (t) => ((noise.nextDouble() * 2 - 1) * .6 + sin(2 * pi * 70 * t)) * .7 * exp(-8 * t)),
        'win': _wav(.9, (t) {
          const notes = [523.25, 659.25, 783.99, 1046.5];
          final i = min(3, (t / .13).floor());
          return sin(2 * pi * notes[i] * t) * exp(-4 * (t - i * .13));
        }),
      };
      for (final e in all.entries) {
        final f = File('$dir/sfx_${e.key}.wav');
        await f.writeAsBytes(e.value);
        _files[e.key] = f.path;
      }
      _pool.addAll(List.generate(5, (_) => AudioPlayer()));
    } catch (e) {
      debugPrint('sound unavailable: $e');
    }
  }

  static Future<void> play(String name) async {
    final path = _files[name];
    if (!store.sound || path == null || _pool.isEmpty) return;
    final p = _pool[_next++ % _pool.length];
    try {
      await p.stop();
      await p.play(DeviceFileSource(path), volume: .6);
    } catch (_) {}
  }

  static void buzz([bool heavy = false]) {
    if (!store.haptics) return;
    heavy ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
  }

  static Uint8List _wav(double secs, double Function(double) f) {
    const rate = 22050;
    final n = (secs * rate).round();
    final d = ByteData(44 + n * 2);
    void tag(int at, String s) {
      for (var i = 0; i < 4; i++) {
        d.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    tag(0, 'RIFF');
    d.setUint32(4, 36 + n * 2, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    d.setUint32(16, 16, Endian.little);
    d.setUint16(20, 1, Endian.little);
    d.setUint16(22, 1, Endian.little);
    d.setUint32(24, rate, Endian.little);
    d.setUint32(28, rate * 2, Endian.little);
    d.setUint16(32, 2, Endian.little);
    d.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    d.setUint32(40, n * 2, Endian.little);
    for (var i = 0; i < n; i++) {
      d.setInt16(44 + i * 2, (f(i / rate).clamp(-1.0, 1.0) * 26000).round(), Endian.little);
    }
    return d.buffer.asUint8List();
  }
}
