import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/models/organism.dart';
import 'package:geneweb/models/taxonomy.dart';

Organism organism(String name, [Map<String, String> taxonomy = const {}]) =>
    Organism(
      id: name,
      name: name,
      sequencesFilename: '$name.fasta',
      metadataFilename: '$name.json',
      takeFirstTranscriptOnly: true,
      public: true,
      groups: const [],
      taxonomy: taxonomy,
    );

void main() {
  final arabidopsis = organism('Arabidopsis thaliana (TAIR12)', {
    'kingdom': 'Plantae',
    'phylum': 'Streptophyta',
    'class': 'Magnoliopsida',
  });
  final maize = organism('Zea mays', {
    'kingdom': 'Plantae',
    'phylum': 'Streptophyta',
    'class': 'Liliopsida',
  });
  final chara = organism('Chara braunii', {
    'kingdom': 'Plantae',
    'phylum': 'Charophyta',
  });
  final noData = organism('Unknown thing');
  final all = [arabidopsis, maize, chara, noData];

  test('genus falls back to the first word of the name', () {
    expect(organismTaxon(arabidopsis, 'genus'), equals('Arabidopsis'));
    expect(organismTaxon(noData, 'genus'), equals('Unknown'));
    expect(organismTaxon(noData, 'kingdom'), isNull);
  });

  test('a stored genus wins over the name', () {
    final o = organism('Zea mays subsp. mays', {'genus': 'Zea'});
    expect(organismTaxon(o, 'genus'), equals('Zea'));
  });

  test('matchesTaxonomy requires every selected rank', () {
    expect(matchesTaxonomy(maize, {}), isTrue);
    expect(matchesTaxonomy(maize, {'kingdom': 'Plantae'}), isTrue);
    expect(
        matchesTaxonomy(maize, {'kingdom': 'Plantae', 'class': 'Magnoliopsida'}),
        isFalse);
    expect(matchesTaxonomy(noData, {'kingdom': 'Plantae'}), isFalse);
  });

  test('options are narrowed by the other selected ranks', () {
    expect(taxonOptions(all, 'phylum', {}),
        equals(['Charophyta', 'Streptophyta']));
    expect(taxonOptions(all, 'class', {'phylum': 'Streptophyta'}),
        equals(['Liliopsida', 'Magnoliopsida']));
    // the rank's own selection must not hide its siblings
    expect(taxonOptions(all, 'phylum', {'phylum': 'Charophyta'}),
        equals(['Charophyta', 'Streptophyta']));
    expect(taxonOptions(all, 'class', {'phylum': 'Charophyta'}), isEmpty);
  });

  test('knows whether there is anything to filter by', () {
    expect(hasTaxonomyData(all), isTrue);
    expect(hasTaxonomyData([noData]), isFalse);
    expect(taxonomyRanksWithData([arabidopsis, chara]),
        equals(['kingdom', 'phylum', 'class', 'genus']));
  });

  test('fromJson reads the optional taxonomy and ignores blanks', () {
    final json = {
      'id': 'x',
      'name': 'Zea mays',
      'description': 'ATG',
      'sequencesFilename': 'a',
      'metadataFilename': 'b',
      'takeFirstTranscriptOnly': true,
      'public': true,
      'groups': [],
      'taxonomy': {'kingdom': 'Plantae', 'phylum': '  ', 'class': null},
    };
    expect(Organism.fromJson(json).taxonomy, equals({'kingdom': 'Plantae'}));
    json.remove('taxonomy');
    expect(Organism.fromJson(json).taxonomy, isEmpty);
  });
}
