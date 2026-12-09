import 'package:geneweb/models/organism.dart';

/// Taxonomic ranks that can be used to filter organisms (highest first).
const List<String> taxonomyRanks = [
  'kingdom',
  'phylum',
  'class',
  'order',
  'family',
  'genus',
];

/// Human readable label of the [rank].
String taxonomyRankLabel(String rank) =>
    rank.isEmpty ? rank : '${rank[0].toUpperCase()}${rank.substring(1)}';

/// The taxon the [organism] belongs to at the given [rank].
///
/// Uses the taxonomy stored with the organism; the genus falls back to the
/// first word of the organism name ("Arabidopsis thaliana" -> "Arabidopsis"),
/// so the genus filter works even before anyone fills in the taxonomy.
String? organismTaxon(Organism organism, String rank) {
  final stored = organism.taxonomy[rank]?.trim();
  if (stored != null && stored.isNotEmpty) return stored;
  if (rank == 'genus') {
    final first = organism.name.trim().split(RegExp(r'\s+')).first;
    return first.isEmpty ? null : first;
  }
  return null;
}

/// Whether the [organism] satisfies every rank selected in [filter]
/// (rank -> taxon, empty = no filtering).
bool matchesTaxonomy(Organism organism, Map<String, String> filter) {
  for (final entry in filter.entries) {
    if (organismTaxon(organism, entry.key) != entry.value) return false;
  }
  return true;
}

/// Taxa offered for [rank], given what is already selected at the *other*
/// ranks - so choosing a phylum narrows the classes, genera, ... on offer.
List<String> taxonOptions(
    Iterable<Organism> organisms, String rank, Map<String, String> filter) {
  final others = Map<String, String>.of(filter)..remove(rank);
  final taxa = <String>{
    for (final organism in organisms)
      if (matchesTaxonomy(organism, others))
        if (organismTaxon(organism, rank) case final taxon?) taxon,
  };
  return taxa.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// Whether any organism has taxonomy filled in (the filter UI is hidden
/// otherwise, since only the derived genus would be left).
bool hasTaxonomyData(Iterable<Organism> organisms) =>
    organisms.any((o) => o.taxonomy.values.any((v) => v.trim().isNotEmpty));

/// Ranks for which at least one organism has a value.
List<String> taxonomyRanksWithData(Iterable<Organism> organisms) => [
      for (final rank in taxonomyRanks)
        if (organisms.any((o) => organismTaxon(o, rank) != null)) rank,
    ];
