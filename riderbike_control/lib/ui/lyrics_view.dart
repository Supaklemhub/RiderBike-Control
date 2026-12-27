// RiderBike Control — paroles à la place de la carte ; la ligne chantée est mise en avant.
// Licence GPL v3.

import 'package:flutter/material.dart';

import '../core/lyrics.dart';
import '../core/media.dart';
import 'glass.dart';

class LyricsView extends StatefulWidget {
  const LyricsView(this.media, this.finder, {super.key, required this.onClose});
  final MediaInfo media;
  final LyricsFinder finder;
  final VoidCallback onClose;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _current = GlobalKey();
  final _scroll = ScrollController();
  int _line = -1;
  String _title = '';

  @override
  void initState() {
    super.initState();
    widget.media.addListener(_tick);
    widget.finder.addListener(_tick);
    _tick();
  }

  @override
  void dispose() {
    widget.media.removeListener(_tick);
    widget.finder.removeListener(_tick);
    _scroll.dispose();
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    final m = widget.media;
    widget.finder.load(m.title, m.artist, m.durationMs);
    if (m.title != _title) {
      _title = m.title;
      _line = -1;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    final l = widget.finder.lyrics;
    final line = l != null && l.synced ? currentLine(l.lines, m.positionMs) : -1;
    final moved = line != _line;
    _line = line;
    setState(() {});
    if (moved) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _current.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(ctx, alignment: 0.4, duration: const Duration(milliseconds: 350));
        }
      });
    }
  }

  Widget _message(String text) => Center(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Glass.text2, fontSize: 15)));

  Widget _body() {
    if (!widget.media.active) return _message('Rien en lecture.');
    final f = widget.finder;
    final l = f.lyrics;
    switch (f.state) {
      case LyricsState.idle:
      case LyricsState.loading:
        return _message('Recherche des paroles…');
      case LyricsState.failed:
        return _message('Paroles indisponibles : vérifiez la connexion.');
      case LyricsState.missing:
        return _message('Pas de paroles trouvées pour ce titre.');
      case LyricsState.found:
        if (l!.instrumental) return _message('Titre instrumental.');
        return SingleChildScrollView(
          controller: _scroll,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < l.lines.length; i++)
              Padding(
                key: i == _line ? _current : null,
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text(
                  l.lines[i].text.isEmpty ? '♪' : l.lines[i].text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: i == _line ? 22 : 18,
                    height: 1.2,
                    fontWeight: i == _line ? FontWeight.w800 : FontWeight.w500,
                    color: !l.synced || i == _line ? Colors.white : Colors.white38,
                  ),
                ),
              ),
          ]),
        );
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onClose,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            widget.media.active ? '${widget.media.title} — ${widget.media.artist}' : 'Paroles',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Glass.text2),
          ),
          const SizedBox(height: 6),
          Expanded(child: _body()),
          const Text('Paroles : LRCLIB · toucher pour revenir', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: Colors.white38)),
        ]),
      );
}
