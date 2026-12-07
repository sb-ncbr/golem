/// Options for the analysis
class AnalysisOptions {
  /// When positions are mapped relative to a marker (ATG/TSS), the interval
  /// may not reach further than this many bp from the marker. Sequences
  /// upstream of ATG have different lengths per gene (5'UTR), so a wider
  /// interval would silently compare different sets of genes.
  static const int maxMarkerDistance = 1000;

  /// The minimum value of the distribution
  final int min;

  /// The maximum value of the distribution
  final int max;

  /// The size of the buckets in the distribution
  final int bucketSize;

  /// The marker to align the distribution to (usually ATG or TSS)
  final String? alignMarker;

  const AnalysisOptions(
      {this.min = 0, this.max = 10000, this.bucketSize = 30, this.alignMarker});
}
