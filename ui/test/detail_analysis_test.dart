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
}
