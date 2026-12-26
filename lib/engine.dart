import 'dart:math';

enum Kind { normal, key, gold, ice, bomb, warp }

enum Block { none, path, locked, frozen }

const dirX = [0, 1, 0, -1];
const dirY = [-1, 0, 1, 0];

class Arrow {
  Arrow(this.id, this.cells, this.dir);
  final int id;
  final List<int> cells; // من الذيل إلى الرأس
  final int dir;
  Kind kind = Kind.normal;
  int link = -1; // السهم الذي يجب أن يخرج ليذوب الجليد
  bool gone = false;
  int get head => cells.last;
}

class Board {
  Board(this.w, this.h) : occ = List.filled(w * h, -1);
  final int w, h;
  final List<int> occ;
  final List<Arrow> arrows = [];
  final Set<int> rocks = {};
  final Map<int, int> portals = {};

  int get left => arrows.where((a) => !a.gone).length;

  int step(int c, int d) {
    final x = c % w + dirX[d], y = c ~/ w + dirY[d];
    return x < 0 || y < 0 || x >= w || y >= h ? -1 : y * w + x;
  }

  /// خلايا طريق الخروج (عبر البوابات)، أو null إذا دار في حلقة.
  List<int>? ray(int head, int d) {
    final out = <int>[];
    var c = head, hops = 0;
    while (true) {
      c = step(c, d);
      if (c < 0) return out;
      out.add(c);
      final q = portals[c];
      if (q != null) {
        if (++hops > 3) return null;
        out.add(q);
        c = q;
      }
    }
  }

  void add(Arrow a) {
    arrows.add(a);
    for (final c in a.cells) {
      occ[c] = a.id;
    }
  }

  /// موضع أول عائق في طريق السهم.
  int? hit(Arrow a) {
    final r = ray(a.head, a.dir)!;
    for (var i = 0; i < r.length; i++) {
      if (occ[r[i]] >= 0 || rocks.contains(r[i])) return i;
    }
    return null;
  }

  bool get keyPresent => arrows.any((a) => a.kind == Kind.key && !a.gone);

  Block why(Arrow a) {
    if (a.kind == Kind.gold && keyPresent) return Block.locked;
    if (a.link >= 0 && !arrows[a.link].gone) return Block.frozen;
    return hit(a) == null ? Block.none : Block.path;
  }

  bool near(int a, int b) => (a % w - b % w).abs() <= 1 && (a ~/ w - b ~/ w).abs() <= 1;

  /// يزيل السهم ويعيد الصخور التي فجّرها.
  List<int> remove(Arrow a) {
    a.gone = true;
    for (final c in a.cells) {
      occ[c] = -1;
    }
    if (a.kind != Kind.bomb) return const [];
    final broken = rocks.where((r) => a.cells.any((c) => near(c, r))).toList();
    rocks.removeAll(broken);
    return broken;
  }

  /// أفضل سهم متاح: الذي يفتح الطريق لأكبر عدد من غيره.
  Arrow? hint() {
    Arrow? best;
    var score = -1;
    for (final a in arrows) {
      if (a.gone || why(a) != Block.none) continue;
      var s = a.kind == Kind.key || a.kind == Kind.bomb ? 100 : 0;
      for (final o in arrows) {
        if (!o.gone && o.id != a.id && ray(o.head, o.dir)!.any(a.cells.contains)) s++;
      }
      if (s > score) {
        best = a;
        score = s;
      }
    }
    return best;
  }
}

class Spec {
  const Spec({
    required this.seed,
    required this.w,
    required this.h,
    this.maxLen = 3,
    this.density = .7,
    this.gold = 0,
    this.ice = 0,
    this.bombs = 0,
    this.portals = 0,
  });
  final int seed, w, h, maxLen, gold, ice, bombs, portals;
  final double density;
}

/// توليد بالترتيب العكسي: كل سهم يوضع وطريقه خالٍ مما قبله،
/// لذا فإخراج الأسهم بعكس ترتيب وضعها يحل اللغز دائماً.
Board generate(Spec s) {
  Board? fallback;
  for (var t = 0; t < 40; t++) {
    final b = _build(s, Random(s.seed * 41 + t));
    fallback ??= b;
    bool has(Kind k) => b.arrows.any((a) => a.kind == k);
    if ((s.portals == 0 || has(Kind.warp)) &&
        (s.bombs == 0 || b.rocks.isNotEmpty) &&
        (s.gold == 0 || has(Kind.gold)) &&
        (s.ice == 0 || has(Kind.ice))) {
      return b;
    }
  }
  return fallback!;
}

Board _build(Spec s, Random r) {
  final b = Board(s.w, s.h);
  for (var p = 0, t = 0; p < s.portals && t < 200; t++) {
    int pick() => (1 + r.nextInt(s.h - 2)) * s.w + 1 + r.nextInt(s.w - 2);
    final x = pick(), y = pick();
    if (b.near(x, y) || b.portals.keys.any((o) => b.near(o, x) || b.near(o, y))) continue;
    b.portals[x] = y;
    b.portals[y] = x;
    p++;
  }

  final rays = <Set<int>>[];
  final target = ((s.w * s.h - b.portals.length) * s.density).round();
  var filled = 0, fails = 0;
  while (filled < target && fails < 60) {
    final free = [
      for (var c = 0; c < s.w * s.h; c++)
        if (b.occ[c] < 0 && !b.portals.containsKey(c)) c
    ];
    if (free.length < 2) break;
    List<int>? best, bestRay;
    var bestDir = 0, bestScore = -1.0;
    for (var k = 0, found = 0; k < 150 && found < 14; k++) {
      final head = free[r.nextInt(free.length)], d = r.nextInt(4);
      final ray = b.ray(head, d);
      if (ray == null || ray.any((c) => b.occ[c] >= 0)) continue;
      final path = ray.toSet()..add(head);
      bool ok(int c) => c >= 0 && b.occ[c] < 0 && !b.portals.containsKey(c) && !path.contains(c);
      final neck = b.step(head, (d + 2) % 4);
      if (!ok(neck)) continue;
      final cells = [neck, head];
      var grow = (d + 2) % 4;
      final len = 2 + r.nextInt(s.maxLen);
      while (cells.length < len) {
        final opts = [grow, (grow + 1) % 4, (grow + 3) % 4];
        if (r.nextDouble() > .55) opts.shuffle(r);
        var moved = false;
        for (final o in opts) {
          final n = b.step(cells.first, o);
          if (ok(n) && !cells.contains(n)) {
            cells.insert(0, n);
            grow = o;
            moved = true;
            break;
          }
        }
        if (!moved) break;
      }
      found++;
      // نفضّل الأسهم التي تسد طرق غيرها (سلاسل أعمق) وتمر عبر البوابات
      var score = cells.length * 1.5 + r.nextDouble() * 4;
      score += rays.where((x) => cells.any(x.contains)).length * 3;
      if (ray.any(b.portals.containsKey)) score += 12;
      if (score > bestScore) {
        bestScore = score;
        best = cells;
        bestRay = ray;
        bestDir = d;
      }
    }
    if (best == null) {
      fails++;
      continue;
    }
    b.add(Arrow(b.arrows.length, best, bestDir));
    rays.add(bestRay!.toSet());
    filled += best.length;
  }

  final n = b.arrows.length;
  if (s.gold > 0 && n >= 5) {
    final key = (n * .45).floor() + r.nextInt((n * .35).floor() + 1);
    b.arrows[key].kind = Kind.key;
    final pool = b.arrows.sublist(0, key)..shuffle(r);
    for (final a in pool.take(s.gold)) {
      a.kind = Kind.gold;
    }
  }

  for (var i = 0; i < s.bombs; i++) {
    Arrow? bomb;
    var spots = <int>[];
    for (final a in b.arrows.where((a) => a.kind == Kind.normal)) {
      final list = <int>[];
      for (var c = 0; c < s.w * s.h; c++) {
        if (b.occ[c] >= 0 || b.portals.containsKey(c) || b.rocks.contains(c)) continue;
        if (!a.cells.any((x) => b.near(x, c))) continue;
        // كل من يمر بالصخرة يجب أن يخرج بعد القنبلة
        final users = [for (var j = 0; j < n; j++) if (rays[j].contains(c)) j];
        if (users.isNotEmpty && users.every((j) => j < a.id)) list.add(c);
      }
      if (list.length > spots.length) {
        spots = list;
        bomb = a;
      }
    }
    if (bomb == null) break;
    bomb.kind = Kind.bomb;
    spots.shuffle(r);
    b.rocks.addAll(spots.take(3));
  }

  if (s.ice > 0 && n >= 3) {
    final pool = b.arrows.sublist(0, n - 1).where((a) => a.kind == Kind.normal).toList()..shuffle(r);
    for (final a in pool.take(s.ice)) {
      a.kind = Kind.ice;
      a.link = a.id + 1 + r.nextInt(n - a.id - 1);
    }
  }

  for (final a in b.arrows) {
    if (a.kind == Kind.normal && rays[a.id].any(b.portals.containsKey)) a.kind = Kind.warp;
  }
  return b;
}

/// المراحل الخمسون: خمسة عوالم في كل منها عشر مراحل، والعاشرة زعيم.
Spec levelSpec(int n) {
  final world = (n - 1) ~/ 10, l = (n - 1) % 10, boss = l == 9;
  var w = world == 0 ? 4 + l ~/ 3 : 6 + world ~/ 2 + l ~/ 4;
  if (boss) w++;
  w = min(w, 11);
  return Spec(
    seed: 7919 * n,
    w: w,
    h: (w * 1.35).round(),
    maxLen: 3 + min(3, (w - 4) ~/ 2),
    density: min(.88, .56 + .025 * l + .04 * world),
    gold: world == 0 ? (l >= 5 ? 2 : 0) : (world >= 3 ? 3 : 0) + (boss ? 2 : 0),
    ice: [0, 2 + l ~/ 2, boss ? 3 : 0, 3 + l ~/ 3, 4 + l ~/ 3][world],
    bombs: [0, l >= 3 ? 1 : 0, boss ? 1 : 0, 2, 2][world],
    portals: [0, 0, l >= 5 ? 2 : 1, boss ? 2 : 1, 2][world],
  );
}

/// صعوبة متدرجة للأوضاع المتجددة (d من 0 فأعلى).
Spec freeSpec(int d, int seed) {
  final w = min(11, 5 + d ~/ 3);
  return Spec(
    seed: seed,
    w: w,
    h: (w * 1.35).round(),
    maxLen: 3 + min(3, d ~/ 5),
    density: min(.88, .6 + d * .012),
    gold: d >= 4 ? 2 + d ~/ 10 : 0,
    ice: d >= 6 ? 1 + d ~/ 5 : 0,
    bombs: d >= 9 ? 1 + d ~/ 18 : 0,
    portals: d >= 12 && w >= 7 ? 1 + d ~/ 24 : 0,
  );
}
