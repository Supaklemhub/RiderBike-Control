// RiderBike Control — paroles du titre en cours, depuis LRCLIB (base libre et communautaire, sans clé).
// Seuls le titre et l'artiste partent ; les paroles ne sont ni enregistrées ni redistribuées.
// Licence GPL v3.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Ligne de paroles ; [ms] est nul quand les paroles ne sont pas synchronisées.
class LyricLine {
  const LyricLine(this.ms, this.text);
  final int? ms;
  final String text;
}

class Lyrics {
  const Lyrics(this.lines, {this.synced = false, this.instrumental = false});
  final List<LyricLine> lines;
  final bool synced;
  final bool instrumental;
}

/// Retire ce que les lecteurs ajoutent au titre et qui fait manquer la recherche.
String cleanTitle(String title) => title
    .replaceAll(RegExp(r'\s*[\(\[](feat|ft|with|avec)\b[^\)\]]*[\)\]]', caseSensitive: false), '')
    .replaceAll(RegExp(r'\s+-\s+.*\b(remaster(ed)?|radio edit|single version|mono|stereo|live|version)\b.*$', caseSensitive: false), '')
    .trim();

/// Premier artiste d'une liste « A, B ».
String mainArtist(String artist) => artist.split(RegExp(r'\s*[,;]\s*')).first.trim();

/// Paroles synchronisées « [mm:ss.cc] texte », plusieurs horodatages possibles par ligne.
List<LyricLine> parseLrc(String lrc) {
  final stamp = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
  final out = <LyricLine>[];
  for (final raw in const LineSplitter().convert(lrc)) {
    final times = <int>[];
    var rest = raw.trimLeft();
    for (var m = stamp.matchAsPrefix(rest); m != null; m = stamp.matchAsPrefix(rest)) {
      final frac = (m[3] ?? '0').padRight(3, '0');
      times.add(int.parse(m[1]!) * 60000 + int.parse(m[2]!) * 1000 + int.parse(frac));
      rest = rest.substring(m.end);
    }
    for (final t in times) {
      out.add(LyricLine(t, rest.trim()));
    }
  }
  out.sort((a, b) => a.ms!.compareTo(b.ms!));
  return out;
}

/// Ligne chantée à [positionMs] ; -1 avant la première.
int currentLine(List<LyricLine> lines, int positionMs) {
  var i = -1;
  while (i + 1 < lines.length && (lines[i + 1].ms ?? 1 << 40) <= positionMs) {
    i++;
  }
  return i;
}

/// Meilleur résultat d'une recherche : durée proche du titre joué, synchronisé de préférence.
Lyrics? pickLyrics(List<dynamic> results, int durationMs) {
  final wanted = durationMs / 1000;
  Map<String, dynamic>? best;
  var bestScore = double.infinity;
  for (final r in results.whereType<Map<String, dynamic>>()) {
    final synced = (r['syncedLyrics'] as String? ?? '').isNotEmpty;
    final plain = (r['plainLyrics'] as String? ?? '').isNotEmpty;
    if (!synced && !plain && r['instrumental'] != true) continue;
    final gap = wanted > 0 ? (((r['duration'] as num?)?.toDouble() ?? 0) - wanted).abs() : 0.0;
    final score = (gap > 4 ? 1000 : 0) + (synced ? 0 : 100) + gap;
    if (score < bestScore) {
      best = r;
      bestScore = score;
    }
  }
  if (best == null) return null;
  // Durée trop différente (autre version) : le texte reste bon, pas le minutage.
  final off = bestScore >= 1000;
  final synced = best['syncedLyrics'] as String? ?? '';
  if (synced.isNotEmpty && !off) return Lyrics(parseLrc(synced), synced: true);
  final plain = best['plainLyrics'] as String? ?? '';
  if (plain.isNotEmpty) return Lyrics([for (final l in const LineSplitter().convert(plain)) LyricLine(null, l)]);
  if (synced.isNotEmpty) return Lyrics([for (final l in parseLrc(synced)) LyricLine(null, l.text)]);
  return const Lyrics([], instrumental: true);
}

enum LyricsState { idle, loading, found, missing, failed }

class LyricsFinder extends ChangeNotifier {
  LyricsFinder({this.log});
  final void Function(String)? log;

  LyricsState state = LyricsState.idle;
  Lyrics? lyrics;
  String _key = '';
  DateTime? _failedAt;
  final _cache = <String, Lyrics?>{};

  /// À appeler tant que les paroles sont à l'écran : cherche quand le titre change.
  Future<void> load(String title, String artist, int durationMs) async {
    final key = '$title|$artist';
    final retry = state == LyricsState.failed && DateTime.now().difference(_failedAt!) > const Duration(seconds: 20);
    if (title.isEmpty || (key == _key && !retry)) return;
    _key = key;
    if (_cache.containsKey(key)) return _show(_cache[key]);
    state = LyricsState.loading;
    lyrics = null;
    notifyListeners();
    try {
      final found = pickLyrics(await _search(cleanTitle(title), mainArtist(artist)), durationMs);
      _cache[key] = found;
      if (key == _key) _show(found);
    } catch (e) {
      log?.call('Paroles : $e');
      if (key != _key) return;
      _failedAt = DateTime.now();
      state = LyricsState.failed;
      notifyListeners();
    }
  }

  void _show(Lyrics? l) {
    lyrics = l;
    state = l == null ? LyricsState.missing : LyricsState.found;
    notifyListeners();
  }

  Future<List<dynamic>> _search(String title, String artist) async {
    final url = Uri.https('lrclib.net', '/api/search', {'track_name': title, 'artist_name': artist});
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'RiderBikeControl';
    try {
      final req = await c.getUrl(url);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      return jsonDecode(await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 20))) as List<dynamic>;
    } finally {
      c.close(force: true);
    }
  }
}
