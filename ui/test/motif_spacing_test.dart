import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/analysis/motif_spacing.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/models/motif.dart';

/// `ATG` + [length] C: the ATG is the first nucleotide (marker 1), so the
/// positions of the matches are the same relative to the ATG and absolute.
Gene gene(String id, {int length = 500}) => Gene.fromFastaWithComments([
  '>$id',
  ';MARKERS {"atg": 1}',
  'ATG${'C' * length}',
]);

final motif = Motif(name: 'm', definitions: ['CC']);

AnalysisResult at(Gene g, num position) => AnalysisResult(
  gene: g,
  motif: motif,
  rawPosition: position,
  position: position,
  match: 'CC',
  matchedSequence: 'CC',
);

SpacingSeries series(String key, List<AnalysisResult> results) =>
    SpacingSeries(key: key, label: key.toUpperCase(), results: results);

/// A against B (and A against A), interval <0; 500>, the gene is 503 long
Future<SpacingAnalysis> analyse(
  SpacingSeries a,
  List<SpacingSeries> targets, {
  int window = 100,
  int min = 0,
  int max = 500,
  String? alignMarker,
  int sliceMillis = 12,
  void Function(double, String)? onProgress,
  bool Function()? cancel,
}) async => (await analyseSpacing(
  reference: a,
  targets: targets,
  min: min,
  max: max,
  alignMarker: alignMarker,
  window: window,
  sliceMillis: sliceMillis,
  onProgress: onProgress,
  isCancelled: cancel,
))!;

void main() {
  final g1 = gene('g1'), g2 = gene('g2'), g3 = gene('g3');

  group('sameGeneSet', () {
    test('ignores the order, notices a different gene', () {
      final x = gene('x'), y = gene('y'), z = gene('z');
      expect(sameGeneSet([x, y], [y, x]), isTrue);
      expect(sameGeneSet([x, y], [x, z]), isFalse);
      expect(sameGeneSet([x, y], [x]), isFalse);
      expect(sameGeneSet(const [], const []), isTrue);
    });
  });

  group('analyseSpacing: pairs', () {
    // g1: A at 100 and 200, B at 90, 130, 260
    // g2: A at 50, B at 50 and 400
    // g3: only B - no reference match, takes no part
    final a = series('a', [at(g1, 200), at(g1, 100), at(g2, 50)]);
    final b = series('b', [
      at(g1, 260), at(g1, 90), at(g1, 130), //
      at(g2, 400), at(g2, 50), at(g3, 77),
    ]);

    test(
      'counts the signed distance from the reference to the target',
      () async {
        final spacing = await analyse(a, [b]);
        final p = spacing.profiles.single;
        expect(p.window, equals(100));
        int at100(int d) => p.counts[d + 100];
        // A=100: B 90 (-10), 130 (+30); A=200: B 130 (-70), 260 (+60);
        // A=50: B 50 (0). 260 is 160 from A=100 and 400 is 350 from A=50.
        expect(at100(-10), equals(1));
        expect(at100(30), equals(1));
        expect(at100(-70), equals(1));
        expect(at100(60), equals(1));
        expect(at100(0), equals(1));
        expect(p.pairs, equals(5));
        expect(spacing.referenceHits, equals(3));
        expect(p.isSelf, isFalse);
      },
    );

    test(
      'remembers how far the nearest target match of every reference is',
      () async {
        final p = (await analyse(a, [b])).profiles.single;
        // nearest: 10 (A=100), 60 (A=200), 0 (A=50)
        expect(p.nearest[10], equals(1));
        expect(p.nearest[60], equals(1));
        expect(p.nearest[0], equals(1));
        expect(p.referenceHitsWithin(0), equals(1));
        expect(p.referenceHitsWithin(10), equals(2));
        expect(p.referenceHitsWithin(59), equals(2));
        expect(p.referenceHitsWithin(100), equals(3));
        expect(
          p.referenceHitsWithin(5000),
          equals(3),
        ); // never more than the window
      },
    );

    test('does not look further than the window', () async {
      final near = (await analyse(a, [b], window: 40)).profiles.single;
      expect(near.window, equals(40));
      expect(near.pairs, equals(3)); // -10, +30 and 0
      final far = (await analyse(a, [b], window: 400)).profiles.single;
      // all five, and also: A=100 -> 260 (+160), A=200 -> 90 (-110) and
      // A=50 -> 400 (+350)
      expect(far.pairs, equals(8));
    });

    test('the window is never wider than the analysed interval', () async {
      final p = (await analyse(a, [b], window: 5000, max: 300)).profiles.single;
      expect(p.window, equals(300));
    });

    test('one profile per target, in the given order', () async {
      final c = series('c', [at(g1, 105)]);
      final spacing = await analyse(a, [c, b]);
      expect(spacing.profiles.map((p) => p.key).toList(), equals(['c', 'b']));
      expect(
        spacing.profiles.first.pairs,
        equals(2),
      ); // 100 -> 105 (+5), 200 -> 105 (-95)
      expect(spacing.profile('b')!.pairs, equals(5));
      expect(spacing.profile('nope'), isNull);
      expect(spacing.referenceKey, equals('a'));
      expect(spacing.referenceLabel, equals('A'));
    });
  });

  group('analyseSpacing: the reference motif as its own target', () {
    test(
      'a match is not paired with itself; the profile is symmetric',
      () async {
        final a = series('a', [at(g1, 100), at(g1, 110), at(g1, 130)]);
        final p = (await analyse(a, [a])).profiles.single;
        expect(p.isSelf, isTrue);
        for (final d in [-30, -20, -10, 10, 20, 30]) {
          expect(p.counts[d + 100], equals(1), reason: 'distance $d');
        }
        expect(p.counts[100], equals(0));
        expect(p.pairs, equals(6));
      },
    );

    test('two matches on the very same spot are not a pair either', () async {
      final a = series('a', [at(g1, 100), at(g1, 100)]);
      final p = (await analyse(a, [a])).profiles.single;
      expect(p.pairs, equals(0));
      expect(p.referenceHitsWithin(100), equals(0));
    });

    test('the reference does not have to be among the targets', () async {
      final a = series('a', [at(g1, 100)]);
      final b = series('b', [at(g1, 120)]);
      final spacing = await analyse(a, [b]);
      expect(spacing.profiles, hasLength(1));
      expect(spacing.profiles.single.isSelf, isFalse);
    });
  });

  group('analyseSpacing: expected pairs', () {
    // genes of 201 positions, interval <0; 200>
    final short1 = gene('s1', length: 198), short2 = gene('s2', length: 198);

    Future<SpacingAnalysis> run(SpacingSeries a, List<SpacingSeries> t) =>
        analyse(a, t, window: 1000, max: 200);

    double total(SpacingProfile p) => p.expected.fold(0.0, (x, y) => x + y);

    test(
      'matches of B spread evenly: as many as there are matches of B per A',
      () async {
        // one A, two B: wherever A is, on average 2 B are somewhere around
        final a = series('a', [at(short1, 100)]);
        final b = series('b', [at(short1, 10), at(short1, 190)]);
        final p = (await run(a, [b])).profiles.single;
        expect(p.window, equals(200));
        expect(total(p), closeTo(2, 1e-9));
        // flat: the same chance at every distance the interval allows
        expect(p.expected[200 - 100], closeTo(2 / 201, 1e-12));
        expect(p.expected[200 + 100], closeTo(2 / 201, 1e-12));
        expect(p.expected[200], closeTo(2 / 201, 1e-12));
      },
    );

    test(
      'no expectation beyond the end of the analysed part of the gene',
      () async {
        final a = series('a', [at(short1, 190)]);
        final b = series('b', [at(short1, 10), at(short1, 50)]);
        final p = (await run(a, [b])).profiles.single;
        // from 190 only the distances -190 .. +10 can be reached
        expect(p.expected[200 + 10], greaterThan(0));
        expect(p.expected[200 + 11], equals(0));
        expect(p.expected[200 - 190], greaterThan(0));
        expect(total(p), closeTo(2 * 201 / 201, 1e-9));
      },
    );

    test('genes with more matches of B expect more pairs', () async {
      final a = series('a', [at(short1, 100), at(short2, 100)]);
      final b = series('b', [
        at(short1, 20), // 1 B in the first gene
        at(short2, 20), at(short2, 30), at(short2, 40), // 3 in the second
      ]);
      final p = (await run(a, [b])).profiles.single;
      expect(total(p), closeTo(1 + 3, 1e-9));
    });

    test('within one motif a match expects the others, not itself', () async {
      final a = series('a', [at(short1, 10), at(short1, 100), at(short1, 190)]);
      final p = (await run(a, [a])).profiles.single;
      expect(p.expected[200], equals(0));
      // every match expects the other two
      expect(total(p), closeTo(3 * 2, 1e-9));
    });

    test(
      'a target without matches in the gene expects nothing there',
      () async {
        final a = series('a', [at(short1, 100), at(short2, 100)]);
        final b = series('b', [at(short1, 20)]);
        final p = (await run(a, [b])).profiles.single;
        expect(total(p), closeTo(1, 1e-9));
      },
    );

    test('positions are counted from the marker', () async {
      // the ATG is the 101st nucleotide: the interval <-100; 100> is
      // nucleotides 0 .. 200 of the sequence
      final shifted = Gene.fromFastaWithComments([
        '>m',
        ';MARKERS {"atg": 101}',
        '${'C' * 100}ATG${'C' * 98}',
      ]);
      final a = series('a', [at(shifted, 100)]);
      final b = series('b', [at(shifted, 10), at(shifted, 150)]);
      final p = (await analyse(
        a,
        [b],
        window: 1000,
        min: -100,
        max: 100,
        alignMarker: 'atg',
      )).profiles.single;
      expect(total(p), closeTo(2, 1e-9));
    });
  });

  group('analyseSpacing: odd input', () {
    test('no matches of the reference: nothing to measure, no crash', () async {
      final b = series('b', [at(g1, 10)]);
      final spacing = await analyse(series('a', const []), [b]);
      final p = spacing.profiles.single;
      expect(spacing.referenceHits, equals(0));
      expect(p.pairs, equals(0));
      final curve = p.curve(binSize: 10);
      expect(curve.density(0), equals(0));
      expect(curve.strongestPeak(), isNull);
    });

    test('a reference whose genes have no match of the target', () async {
      final spacing = await analyse(series('a', [at(g1, 10)]), [
        series('b', [at(g2, 10)]),
      ]);
      expect(spacing.profiles.single.pairs, equals(0));
      expect(spacing.profiles.single.referenceHitsWithin(100), equals(0));
    });
  });

  group('SpacingProfile.curve', () {
    final a = series('a', [at(g1, 200), at(g1, 100), at(g2, 50)]);
    final b = series('b', [
      at(g1, 260), at(g1, 90), at(g1, 130), //
      at(g2, 400), at(g2, 50), at(g3, 77),
    ]);
    late SpacingProfile profile;

    // the profile of the group above (-10, +30, -70, +60 and 0), built once
    Future<SpacingProfile> build() async =>
        profile = (await analyse(a, [b])).profiles.single;

    test('signed bins run from -window to +window around zero', () async {
      final c = (await build()).curve(binSize: 10);
      expect(c.length, equals(20));
      expect(c.centers.first, equals(-95.5));
      expect(c.centers.last, equals(94.5));
      expect(c.binSize, equals(10));
      expect(c.slots.every((s) => s == 10), isTrue);
      // bin k covers -100 + 10k .. -91 + 10k
      expect(c.observed[3], equals(1)); // -70
      expect(c.observed[9], equals(1)); // -10  (-10 .. -1)
      expect(c.observed[10], equals(1)); //   0  ( 0 ..  9)
      expect(c.observed[13], equals(1)); // +30
      expect(c.observed[16], equals(1)); // +60
      expect(c.pairs, equals(5));
    });

    test('with 1 bp bins every distance has its own bin', () async {
      final c = (await build()).curve(binSize: 1);
      expect(c.length, equals(200));
      expect(c.centers[0], equals(-100));
      expect(c.observed[-10 + 100], equals(1));
      expect(c.observed[30 + 100], equals(1));
    });

    test('absolute bins fold both sides onto each other', () async {
      final c = (await build()).curve(binSize: 10, absolute: true);
      expect(c.length, equals(10));
      expect(c.centers.first, equals(4.5));
      // |d| 0..9: the match at 0; |d| 10..19: -10; 30..39: +30; 60..69: +60 and -70 is 70..79
      expect(c.observed[0], equals(1));
      expect(c.observed[1], equals(1));
      expect(c.observed[3], equals(1));
      expect(c.observed[6], equals(1));
      expect(c.observed[7], equals(1));
      expect(c.pairs, equals(5));
      // the distance 0 has no other side: 1 + 9 * 2 positions in the first bin
      expect(c.slots.first, equals(19));
      expect(c.slots[1], equals(20));
    });

    test('density is matches per reference match and 100 bp', () async {
      final c = (await build()).curve(binSize: 10);
      // bin 13: 1 pair, 3 reference matches, 10 distances
      expect(c.density(13), closeTo(1 / (3 * 10) * 100, 1e-9));
      // the same bin seen with 5 bp bins holds half the pairs and half the width
      final fine = profile.curve(binSize: 5);
      expect(fine.observed[26] + fine.observed[27], equals(1));
      final both = fine.density(26) + fine.density(27);
      expect(both / 2, closeTo(c.density(13), 1e-9));
    });

    test('the sizes are made to fit', () async {
      final p = await build();
      // the bin is never larger than the window
      expect(p.curve(binSize: 500, window: 40).binSize, equals(40));
      // the plot covers a whole number of bins: 95 -> 90
      final c = p.curve(binSize: 10, window: 95);
      expect(c.centers.first, equals(-85.5));
      expect(c.length, equals(18));
      // never wider than what was measured
      expect(p.curve(binSize: 10, window: 100000).length, equals(20));
      // nonsense does not crash
      expect(p.curve(binSize: 0, window: 0).length, equals(2));
    });

    test(
      'enrichment is observed / expected, empty where none is expected',
      () async {
        final c = (await build()).curve(binSize: 10);
        for (var i = 0; i < c.length; i++) {
          final e = c.enrichment(i);
          if (c.expected[i] > 1e-12) {
            expect(e, closeTo(c.observed[i] / c.expected[i], 1e-9));
          } else {
            expect(e, isNull);
          }
        }
      },
    );
  });

  group('SpacingCurve.strongestPeak', () {
    // 300 genes, A in the middle; B is scattered at random and, in every
    // other gene, 21 bp behind A
    final random = Random(11);
    final genes = [for (var i = 0; i < 300; i++) gene('p$i', length: 600)];

    SpacingSeries scattered(String key, {int? behind}) {
      final results = <AnalysisResult>[];
      for (var i = 0; i < genes.length; i++) {
        for (var k = 0; k < 6; k++) {
          results.add(at(genes[i], 20 + random.nextInt(560)));
        }
        if (behind != null && i.isEven) results.add(at(genes[i], 300 + behind));
      }
      return series(key, results);
    }

    final a = series('a', [for (final g in genes) at(g, 300)]);

    test('finds a preferred spacing', () async {
      final spacing = await analyse(
        a,
        [scattered('b', behind: 21)],
        window: 100,
        max: 600,
      );
      final peak = spacing.profiles.single.curve(binSize: 1).strongestPeak();
      expect(peak, isNotNull);
      expect(peak!.distance, equals(21));
      expect(peak.enrichment, greaterThan(3));
      expect(peak.observed, greaterThanOrEqualTo(150));
    });

    test(
      'finds it when the bins are wider, and when the sides are folded',
      () async {
        final spacing = await analyse(
          a,
          [scattered('b', behind: 21)],
          window: 100,
          max: 600,
        );
        final profile = spacing.profiles.single;
        final wide = profile.curve(binSize: 5).strongestPeak()!;
        expect(wide.distance, inInclusiveRange(20, 24)); // bin 20 .. 24
        final folded = profile
            .curve(binSize: 1, absolute: true)
            .strongestPeak()!;
        expect(folded.distance, equals(21));
      },
    );

    test(
      'matches that are simply scattered have no preferred spacing',
      () async {
        final spacing = await analyse(
          a,
          [scattered('b')],
          window: 100,
          max: 600,
        );
        final curve = spacing.profiles.single.curve(binSize: 10);
        expect(curve.strongestPeak(), isNull);
      },
    );

    test('a peak of a handful of pairs is not trusted', () async {
      final few = series('b', [at(genes[0], 321), at(genes[1], 321)]);
      final spacing = await analyse(a, [few], window: 100, max: 600);
      expect(spacing.profiles.single.curve(binSize: 1).strongestPeak(), isNull);
    });

    test('in a symmetric profile the positive side is reported', () async {
      final spacing = await analyse(
        series('a', [for (final g in genes) at(g, 300)]),
        [
          series('b', [
            for (final g in genes) ...[at(g, 321), at(g, 279)],
          ]),
        ],
        window: 100,
        max: 600,
      );
      final peak = spacing.profiles.single.curve(binSize: 1).strongestPeak()!;
      expect(peak.distance, equals(21));
    });
  });

  group('buildSpacingHeatmap', () {
    // A at 100 in every gene; B 5, 30 and 12 bp behind it, and in g1 also 8 bp
    // before it. g4 has an A but no B at all.
    final g4 = gene('g4');
    final a = series('a', [
      for (final g in [g1, g2, g3, g4]) at(g, 100),
    ]);
    final b = series('b', [
      at(g1, 105), at(g1, 92), //
      at(g2, 130),
      at(g3, 112),
    ]);

    Future<SpacingHeatmap> heat(
      List<String> keys, {
      int binSize = 10,
      int? window,
      int maxRows = 200,
    }) async {
      final spacing = await analyse(a, [b, a], window: 100);
      return (await buildSpacingHeatmap(
        spacing,
        keys: keys,
        binSize: binSize,
        window: window,
        maxRows: maxRows,
      ))!;
    }

    test(
      'one row per reference match that has a target nearby, closest first',
      () async {
        final h = await heat(['b']);
        expect(h.referenceHits, equals(4));
        expect(h.shownHits, equals(3)); // g4 has no B
        expect(h.rows, equals(3));
        expect(h.bins, equals(20));
        expect(h.sortedBy, equals('B'));
        expect(h.labels, equals(['B']));
        // nearest B: g1 5 bp, g3 12 bp, g2 30 bp
        // row 0 = g1: B at +5 (bin 10: 0..9) and -8 (bin 9: -10..-1)
        double cell(int row, int bin) => h.values.single[row * h.bins + bin];
        expect(cell(0, 10), equals(1));
        expect(cell(0, 9), equals(1));
        // row 1 = g3: +12 (bin 11)
        expect(cell(1, 11), equals(1));
        expect(cell(1, 10), equals(0));
        // row 2 = g2: +30 (bin 13)
        expect(cell(2, 13), equals(1));
        expect(h.maxOf(0), equals(1));
      },
    );

    test('the rows are the same in every panel', () async {
      final h = await heat(['b', 'a']);
      expect(h.labels, equals(['B', 'A']));
      // the panel of A: no match of A near the reference except... itself,
      // which is not counted
      expect(h.values[1].every((v) => v == 0), isTrue);
      expect(h.maxOf(1), equals(0));
      // sorted by the other panel's motif
      final reverse = await heat(['a', 'b']);
      expect(reverse.sortedBy, equals('A'));
      expect(reverse.shownHits, equals(0)); // nothing of A beside A
    });

    test('rows beyond the maximum are merged and averaged', () async {
      final h = await heat(['b'], maxRows: 2);
      expect(h.rows, equals(2));
      expect(h.shownHits, equals(3));
      // sorted rows: g1, g3, g2 -> display row 0 = g1 + g3, row 1 = g2
      final cells = h.values.single;
      expect(cells[0 * h.bins + 9], closeTo(0.5, 1e-6)); // g1: -8
      expect(cells[0 * h.bins + 10], closeTo(0.5, 1e-6)); // g1: +5
      expect(cells[0 * h.bins + 11], closeTo(0.5, 1e-6)); // g3: +12
      expect(cells[1 * h.bins + 13], equals(1)); // g2: +30
      expect(cells[1 * h.bins + 10], equals(0));
    });

    test('a narrower window leaves out the far matches', () async {
      final h = await heat(['b'], window: 20);
      expect(h.reach, equals(20));
      expect(h.bins, equals(4));
      expect(h.shownHits, equals(2)); // g2 (+30) is out of the window
    });

    test('nothing to show', () async {
      final none = await heat([]);
      expect(none.rows, equals(0));
      final spacing = await analyse(a, [b]);
      final empty = (await buildSpacingHeatmap(
        await analyse(series('x', [at(g1, 100)]), [
          series('y', [at(g2, 1)]),
        ]),
        keys: ['y'],
        binSize: 10,
      ))!;
      expect(empty.rows, equals(0));
      expect(empty.shownHits, equals(0));
      expect(empty.values.single, isEmpty);
      expect(spacing.profiles, hasLength(1));
    });

    test('can be cancelled', () async {
      final spacing = await analyse(a, [b]);
      var calls = 0;
      final h = await buildSpacingHeatmap(
        spacing,
        keys: ['b'],
        binSize: 10,
        sliceMillis: 0,
        isCancelled: () => ++calls > 0,
      );
      expect(h, isNull);
    });
  });

  group('analyseSpacing (slices, progress)', () {
    final random = Random(5);
    final genes = [for (var i = 0; i < 40; i++) gene('h$i')];
    final a = series('a', [
      for (var i = 0; i < 4000; i++)
        at(genes[random.nextInt(40)], random.nextInt(450)),
    ]);
    final b = series('b', [
      for (var i = 0; i < 4000; i++)
        at(genes[random.nextInt(40)], random.nextInt(450)),
    ]);

    test('slicing does not change the numbers', () async {
      final sliced = await analyse(a, [b, a], sliceMillis: 0);
      final plain = await analyse(a, [b, a], sliceMillis: 100000);
      for (var t = 0; t < 2; t++) {
        expect(sliced.profiles[t].counts, equals(plain.profiles[t].counts));
        expect(sliced.profiles[t].expected, equals(plain.profiles[t].expected));
        expect(sliced.profiles[t].nearest, equals(plain.profiles[t].nearest));
      }
    });

    test('gives the same pairs as a plain double loop', () async {
      final spacing = await analyse(a, [b, a], window: 60, sliceMillis: 100000);
      List<List<int>> byGene(SpacingSeries s) {
        final map = <String, List<int>>{};
        for (final r in s.results) {
          map.putIfAbsent(r.gene.geneId, () => []).add(r.position.toInt());
        }
        return [for (final g in genes) map[g.geneId] ?? <int>[]];
      }

      final as = byGene(a), bs = byGene(b);
      for (final (index, other) in [(0, bs), (1, as)]) {
        var pairs = 0;
        for (var g = 0; g < genes.length; g++) {
          for (var i = 0; i < as[g].length; i++) {
            for (var j = 0; j < other[g].length; j++) {
              final self = index == 1;
              if (self && i == j) continue;
              final d = other[g][j] - as[g][i];
              if (self && d == 0) continue;
              if (d.abs() <= 60) pairs++;
            }
          }
        }
        expect(
          spacing.profiles[index].pairs,
          equals(pairs),
          reason: 'target $index',
        );
      }
    });

    test('progress never goes back, starts at 0 and ends at 1', () async {
      final seen = <double>[];
      final steps = <String>{};
      await analyse(
        a,
        [b],
        sliceMillis: 0,
        onProgress: (p, step) {
          seen.add(p);
          steps.add(step);
        },
      );
      expect(seen.first, equals(0));
      expect(seen.last, equals(1));
      for (var i = 1; i < seen.length; i++) {
        expect(seen[i] >= seen[i - 1], isTrue, reason: 'at $i: $seen');
      }
      expect(steps, contains('Grouping the matches by gene'));
      expect(steps, contains('Measuring distances between motifs'));
    });

    test('gives the event loop a turn - the page stays responsive', () async {
      var otherWorkRan = false;
      Timer.run(() => otherWorkRan = true);
      var ranBeforeFinish = false;
      await analyse(
        a,
        [b],
        sliceMillis: 0,
        onProgress: (p, step) {
          if (p > 0.1 && otherWorkRan) ranBeforeFinish = true;
        },
      );
      expect(ranBeforeFinish, isTrue);
    });

    test('can be cancelled', () async {
      var calls = 0;
      final result = await analyseSpacing(
        reference: a,
        targets: [b],
        min: 0,
        max: 500,
        sliceMillis: 0,
        isCancelled: () => ++calls > 2,
      );
      expect(result, isNull);
    });
  });
}
