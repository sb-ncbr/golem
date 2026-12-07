import 'package:geneweb/models/organism.dart';

/// Text shown for an organism in the search field: the name, followed by the
/// description in brackets.
String organismLabel(Organism o) =>
    (o.description ?? '').isEmpty ? o.name : '${o.name} (${o.description})';

/// How well [organism] fits the typed [query]:
///
/// * `0` - the name starts with the query (or the query is empty),
/// * `1` - a word of the name or of the description starts with it
///   ("thal" finds *Arabidopsis thaliana*, "TAIR12" finds the organism whose
///   description says so),
/// * `null` - no match.
///
/// Case does not matter.
int? organismSearchRank(Organism organism, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return 0;
  if (organism.name.toLowerCase().startsWith(q)) return 0;
  final words = '${organism.name} ${organism.description ?? ''}'
      .toLowerCase()
      .split(RegExp(r'[\s,()_]+'));
  return words.any((word) => word.startsWith(q)) ? 1 : null;
}

/// The organisms that match [query]: names that start with it first, then the
/// other matches; the order of [organisms] is kept within each group.
List<Organism> searchOrganisms(List<Organism> organisms, String query) {
  final ranked = [
    for (final organism in organisms)
      if (organismSearchRank(organism, query) case final rank?) (organism, rank),
  ];
  return [
    for (final rank in [0, 1])
      for (final (organism, r) in ranked)
        if (r == rank) organism,
  ];
}
