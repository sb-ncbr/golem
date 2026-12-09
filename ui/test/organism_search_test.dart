import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/models/organism.dart';
import 'package:geneweb/models/organism_search.dart';

Organism organism(String name, [String? description]) => Organism(
      id: '$name|$description',
      name: name,
      description: description,
      sequencesFilename: 'a',
      metadataFilename: 'b',
      takeFirstTranscriptOnly: true,
      public: true,
      groups: const [],
    );

void main() {
  final thaliana = organism('Arabidopsis thaliana', 'ATG, TSS');
  final tair = organism('Arabidopsis thaliana (TAIR12)', 'ATG');
  final lyrata = organism('Arabidopsis lyrata', 'TSS, ATG, all splicing variants');
  final rice = organism('Oryza sativa', 'ATG');
  final teosinte = organism('Zea mays', 'Small RNA dataset');
  final all = [thaliana, tair, lyrata, rice, teosinte];

  group('organismLabel', () {
    test('name, with the description in brackets when there is one', () {
      expect(organismLabel(thaliana), equals('Arabidopsis thaliana (ATG, TSS)'));
      expect(organismLabel(organism('Zea mays')), equals('Zea mays'));
      expect(organismLabel(organism('Zea mays', '')), equals('Zea mays'));
    });
  });

  group('organismSearchRank', () {
    test('an empty query matches everything', () {
      expect(organismSearchRank(rice, ''), equals(0));
      expect(organismSearchRank(rice, '   '), equals(0));
    });

    test('name starting with the text ranks first, case does not matter', () {
      expect(organismSearchRank(thaliana, 'arab'), equals(0));
      expect(organismSearchRank(thaliana, 'ARABIDOPSIS T'), equals(0));
    });

    test('a later word of the name matches ("thal" finds thaliana)', () {
      expect(organismSearchRank(thaliana, 'thal'), equals(1));
    });

    test('words of the description match too', () {
      expect(organismSearchRank(tair, 'tair12'), equals(1));
      expect(organismSearchRank(teosinte, 'rna'), equals(1));
      expect(organismSearchRank(rice, 'tss'), isNull);
      expect(organismSearchRank(thaliana, 'tss'), equals(1));
    });

    test('a part from the middle of a word does not match', () {
      expect(organismSearchRank(thaliana, 'idopsis'), isNull);
      expect(organismSearchRank(thaliana, 'xyz'), isNull);
    });
  });

  group('searchOrganisms', () {
    test('empty query keeps all organisms in the original order', () {
      expect(searchOrganisms(all, ''), equals(all));
    });

    test('name matches come before word matches, order kept within', () {
      // "ar": the three Arabidopsis start with it; nothing else matches
      expect(searchOrganisms(all, 'ar'), equals([thaliana, tair, lyrata]));
      // "atg": no name starts with it - description words only
      expect(searchOrganisms(all, 'atg'), equals(all.where((o) => o != teosinte).toList()));
    });

    test('a name match is listed before an earlier word match', () {
      // "ory" would be a word match nowhere else; "a" - names first
      final aName = organism('Amborella trichopoda', 'ATG');
      final list = [rice, aName]; // rice matches "a" only through "ATG"
      expect(searchOrganisms(list, 'a'), equals([aName, rice]));
    });

    test('no match gives an empty list', () {
      expect(searchOrganisms(all, 'nothing like this'), isEmpty);
    });
  });
}
