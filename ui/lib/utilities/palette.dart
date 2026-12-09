/// Qualitative palette (ARGB) used for series that have no natural color:
/// motifs when coloring by motif and motif variants plotted from the drill-down.
///
/// Plain ints so that it stays free of Flutter imports.
const List<int> kSeriesPalette = [
  0xFF1F77B4, // blue
  0xFFFF7F0E, // orange
  0xFF2CA02C, // green
  0xFFD62728, // red
  0xFF9467BD, // purple
  0xFF8C564B, // brown
  0xFFE377C2, // pink
  0xFF17BECF, // cyan
  0xFFBCBD22, // olive
  0xFF393B79, // indigo
];

/// Returns the palette color (ARGB) for the [index]-th item, cycling.
int paletteColor(int index) => kSeriesPalette[index % kSeriesPalette.length];
