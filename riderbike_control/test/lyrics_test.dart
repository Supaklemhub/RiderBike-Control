import 'package:flutter_test/flutter_test.dart';
import 'package:riderbike_control/core/lyrics.dart';

void main() {
  test('titre et artiste nettoyés', () {
    expect(cleanTitle('Chanson (feat. Autre) - Remastered 2011'), 'Chanson');
    expect(cleanTitle('Rouge - Noir'), 'Rouge - Noir');
    expect(mainArtist('Un, Deux'), 'Un');
  });

  test('paroles minutées : ordre, horodatages multiples, ligne courante', () {
    final l = parseLrc('[ar:x]\n[00:10.50] b\n[00:01.00][00:20.00] a\n');
    expect([for (final x in l) x.ms], [1000, 10500, 20000]);
    expect([for (final x in l) x.text], ['a', 'b', 'a']);
    expect(currentLine(l, 0), -1);
    expect(currentLine(l, 10500), 1);
    expect(currentLine(l, 99000), 2);
  });

  test('choix : bonne durée et minutage ; autre version sans minutage', () {
    final results = [
      {'duration': 300.0, 'syncedLyrics': '[00:01.00] longue', 'plainLyrics': 'longue'},
      {'duration': 181.0, 'syncedLyrics': '[00:01.00] juste', 'plainLyrics': 'juste'},
      {'duration': 180.0, 'plainLyrics': 'texte'},
    ];
    final good = pickLyrics(results, 180000)!;
    expect(good.synced, true);
    expect(good.lines.single.text, 'juste');
    expect(pickLyrics([results.first], 180000)!.synced, false);
    expect(pickLyrics([{'instrumental': true, 'duration': 180}], 180000)!.instrumental, true);
    expect(pickLyrics([], 180000), isNull);
  });
}
