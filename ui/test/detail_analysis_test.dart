import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/analysis/detail_analysis.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/models/motif.dart';

Gene gene(String id) =>
    Gene.fromFastaWithComments(['>$id', ';MARKERS {"atg": 1}', 'ATG${'C' * 200}']);

final motif = Motif(name: 'm', definitions: ['CC']);

AnalysisResult at(Gene g, num position) => AnalysisResult(
      gene: g,
      motif: motif,
      rawPosition: position,
      position: position,
      match: 'CC',
      matchedSequence: 'CC',
    );

void main() {
  final a = gene('a'), b = gene('b');

  group('motifsPerGeneHistogram', () {
    test('counts genes by number of motifs and sums up to all genes', () {
      // a: 3 motifs, b: 1 motif, c + 2 more genes without a motif
      final results = [at(a, 10), at(a, 20), at(a, 30), at(b, 5)];
      final h = motifsPerGeneHistogram(results, 5, maxBin: 4);
      expect(h.labels, equals(['0', '1', '2', '3', '4+']));
      expect(h.counts, equals([3, 1, 0, 1, 0]));
      expect(h.total, equals(5));
    });

    test('last bin is open ended', () {
      final results = [for (var i = 0; i < 12; i++) at(a, i * 10)];
      final h = motifsPerGeneHistogram(results, 1, maxBin: 4);
      expect(h.counts, equals([0, 0, 0, 0, 1]));
    });
  });

  group('motifDistances', () {
    test('measures neighbours within a gene only', () {
      final results = [at(a, 100), at(a, 40), at(a, 70), at(b, 500)];
      final d = motifDistances(results, binSize: 10, maxDistance: 100);
      // a: 40 -> 70 -> 100 gives two distances of 30; b has a single motif
      expect(d.pairs, equals(2));
      expect(d.median, equals(30));
      expect(d.histogram.counts[3], equals(2));
      expect(d.histogram.total, equals(2));
    });

    test('far distances end up in the last bin; bins are capped', () {
      final results = [at(a, 0), at(a, 5000)];
      final d = motifDistances(results,
          binSize: 1, maxDistance: 1000, maxBins: 50);
      expect(d.histogram.counts.length, lessThan(51));
      expect(d.histogram.counts.last, equals(1));
      expect(d.histogram.labels.last.startsWith('≥'), isTrue);
    });

    test('no pairs, no median', () {
      final d = motifDistances([at(a, 1), at(b, 2)], binSize: 10, maxDistance: 100);
      expect(d.pairs, equals(0));
      expect(d.median, isNull);
      expect(d.histogram.isEmpty, isTrue);
    });
  });

  group('detectPeaks', () {
    // gently wobbling background around 0.4 %
    List<double> background(int n) =>
        [for (var i = 0; i < n; i++) 0.4 + (i % 3 - 1) * 0.03];

    test('finds a clear peak and its half-maximum width', () {
      final values = background(60);
      const shape = [0.3, 0.9, 1.6, 2.4, 1.6, 0.9, 0.3];
      for (var i = 0; i < shape.length; i++) {
        values[27 + i] += shape[i];
      }
      final peaks = detectPeaks(values);
      expect(peaks, hasLength(1));
      final peak = peaks.single;
      expect(peak.apexIndex, equals(30));
      expect(peak.startIndex, lessThan(30));
      expect(peak.endIndex, greaterThan(30));
      expect(peak.height, greaterThan(1.5));
      expect(peak.baseline, closeTo(0.4, 0.06));
      expect(peak.prominence, greaterThan(1.5));
      expect(peak.foldOverBaseline!, greaterThan(3));
      expect(peak.score, greaterThan(4));
    });

    test('finds a sharp spike on a profile that steps from high to low', () {
      // shaped like the TATA-box curve around the TSS: ~7 % upstream,
      // ~3 % downstream and a narrow spike of 15 % at the step
      final values = [
        for (var i = 0; i < 70; i++)
          i < 32 ? 7.0 + (i % 3) * 0.1 : 3.0 + (i % 3) * 0.1
      ];
      values[31] = 10.6;
      values[32] = 14.8;
      values[33] = 7.8;
      final peaks = detectPeaks(values);
      expect(peaks, hasLength(1));
      expect(peaks.single.apexIndex, equals(32));
      expect(peaks.single.height, closeTo(14.8, 1e-9));
      expect(peaks.single.prominence, greaterThan(6));
    });

    test('finds a broad hump that decays slowly', () {
      // shaped like the GCC-box curve: flat 0.3, jump at ATG, slow decay
      final values = [
        for (var i = 0; i < 67; i++)
          i < 33 ? 0.3 : (i < 36 ? 1.8 + (i - 33) * 0.15 : 2.1 * (1 - (i - 35) / 40))
      ];
      final peaks = detectPeaks(values);
      expect(peaks, hasLength(1));
      expect(peaks.single.apexIndex, inInclusiveRange(33, 36));
      expect(peaks.single.startIndex, lessThanOrEqualTo(34));
      expect(peaks.single.endIndex, greaterThan(40));
    });

    test('ripples beside a dominant peak are not listed', () {
      final values = [for (var i = 0; i < 80; i++) 1.0 + (i % 2) * 0.05];
      values[40] = 12;
      values[41] = 6;
      values[20] = 2.2; // a bump, far below the dominant peak
      final peaks = detectPeaks(values);
      expect(peaks.map((p) => p.apexIndex).toList(), equals([40]));
    });

    test('flat noise has no peaks', () {
      expect(detectPeaks(background(60)), isEmpty);
      expect(detectPeaks(List.filled(40, 1.0)), isEmpty);
    });

    test('finds two separate peaks, left to right', () {
      final values = background(80);
      values[15] += 3;
      values[16] += 1.5;
      values[60] += 2.5;
      values[59] += 1.2;
      final peaks = detectPeaks(values);
      expect(peaks.map((p) => p.apexIndex).toList(), equals([15, 60]));
    });

    test('too short input is ignored', () {
      expect(detectPeaks([1, 2]), isEmpty);
    });
  });

  group('analyseDetails (slices, progress)', () {
    final random = Random(3);
    final genes = [for (var i = 0; i < 40; i++) gene('g$i')];
    // unsorted positions, several genes, some genes with a single match
    final results = [
      for (var i = 0; i < 6000; i++) at(genes[random.nextInt(40)], random.nextInt(800)),
    ];
    const curve = [0.4, 0.5, 0.4, 0.45, 9.0, 3.0, 0.5, 0.4, 0.45, 0.4];

    Future<DetailAnalysis?> run({
      int slice = 0,
      void Function(double, String)? onProgress,
      bool Function()? cancel,
    }) =>
        analyseDetails(
          results: results,
          totalGenes: 50,
          curve: curve,
          binSize: 25,
          maxDistance: 800,
          sliceMillis: slice,
          onProgress: onProgress,
          isCancelled: cancel,
        );

    test('gives the same numbers as the plain functions', () async {
      final details = (await run())!;
      final perGene = motifsPerGeneHistogram(results, 50);
      final distances = motifDistances(results, binSize: 25, maxDistance: 800);
      expect(details.motifsPerGene.counts, equals(perGene.counts));
      expect(details.motifsPerGene.labels, equals(perGene.labels));
      expect(details.distances.histogram.counts, equals(distances.histogram.counts));
      expect(details.distances.histogram.labels, equals(distances.histogram.labels));
      expect(details.distances.pairs, equals(distances.pairs));
      expect(details.distances.median, equals(distances.median));
      expect(details.peaks.map((p) => p.apexIndex).toList(),
          equals(detectPeaks(curve).map((p) => p.apexIndex).toList()));
      expect(details.peaks.single.apexIndex, equals(4));
    });

    test('the median found by counting equals the median of the sorted list', () {
      final byGene = <String, List<int>>{};
      for (final r in results) {
        byGene.putIfAbsent(r.gene.geneId, () => []).add(r.position.toInt());
      }
      final all = <int>[];
      for (final positions in byGene.values) {
        positions.sort();
        for (var i = 1; i < positions.length; i++) {
          all.add(positions[i] - positions[i - 1]);
        }
      }
      all.sort();
      final mid = all.length ~/ 2;
      final expected = all.length.isOdd
          ? all[mid].toDouble()
          : (all[mid - 1] + all[mid]) / 2;
      final actual = motifDistances(results, binSize: 25, maxDistance: 800);
      expect(actual.pairs, equals(all.length));
      expect(actual.median, equals(expected));
    });

    test('progress never goes back, starts at 0 and ends at 1', () async {
      final seen = <double>[];
      final steps = <String>{};
      await run(onProgress: (p, step) {
        seen.add(p);
        steps.add(step);
      });
      expect(seen.first, equals(0));
      expect(seen.last, equals(1));
      for (var i = 1; i < seen.length; i++) {
        expect(seen[i] >= seen[i - 1], isTrue, reason: 'at $i: $seen');
      }
      expect(seen.every((p) => p >= 0 && p <= 1), isTrue);
      expect(steps, contains('Grouping the matches by gene'));
      expect(steps, contains('Measuring distances between motifs'));
      expect(steps, contains('Done'));
    });

    test('gives the event loop a turn - the page stays responsive', () async {
      var otherWorkRan = false;
      Timer.run(() => otherWorkRan = true); // would be starved by a blocking loop
      var ranBeforeFinish = false;
      await run(onProgress: (p, step) {
        if (p > 0.3 && otherWorkRan) ranBeforeFinish = true;
      });
      expect(ranBeforeFinish, isTrue);
    });

    test('can be cancelled', () async {
      var calls = 0;
      final details = await run(cancel: () => ++calls > 2);
      expect(details, isNull);
    });

    test('no matches: empty histograms, no distances, no crash', () async {
      final details = (await analyseDetails(
        results: const [],
        totalGenes: 7,
        curve: const [0, 0, 0, 0],
        binSize: 10,
        maxDistance: 40,
      ))!;
      expect(details.motifsPerGene.counts.first, equals(7));
      expect(details.distances.pairs, equals(0));
      expect(details.distances.median, isNull);
      expect(details.peaks, isEmpty);
    });

    test('a slice that is long enough does everything in one go', () async {
      var reports = 0;
      await run(slice: 100000, onProgress: (p, s) => reports++);
      // only the first and the last two reports, no intermediate yields
      expect(reports, lessThan(6));
    });
  });
}
