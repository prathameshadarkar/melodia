import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../audio/transport.dart';
import '../music/note.dart';

/// Follows the transport while one item plays and publishes, every frame,
/// where the playhead is and which pitches are sounding. Screens use it to
/// light piano keys and move progress bars.
///
/// Create it in `initState` with the State as [vsync] and dispose it in
/// `dispose`.
class PlaybackTracker {
  PlaybackTracker({required this.transport, required TickerProvider vsync, required this.playId}) {
    _ticker = vsync.createTicker(_onTick);
    transport.addListener(_sync);
    _sync();
  }

  final Transport transport;
  final String playId;
  late final Ticker _ticker;

  /// Position in beats while playing (negative during a count-in), else null.
  final ValueNotifier<double?> position = ValueNotifier(null);

  /// Pitches sounding at the playhead.
  final ValueNotifier<Set<int>> sounding = ValueNotifier(const {});

  bool get isPlaying => transport.isPlayingId(playId);

  void _sync() {
    if (isPlaying) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      if (_ticker.isActive) _ticker.stop();
      position.value = null;
      if (sounding.value.isNotEmpty) sounding.value = const {};
    }
  }

  void _onTick(Duration _) {
    if (!isPlaying) return;
    final beat = transport.positionBeats;
    position.value = beat;
    final now = pitchesAt(transport.notes, beat);
    if (!setEquals(now, sounding.value)) sounding.value = now;
  }

  void dispose() {
    transport.removeListener(_sync);
    _ticker.dispose();
    position.dispose();
    sounding.dispose();
  }
}

/// Pitches of the notes that contain [beat]. [notes] must be sorted by start.
Set<int> pitchesAt(List<Note> notes, double beat) {
  final out = <int>{};
  for (final n in notes) {
    if (n.start > beat) break;
    if (beat < n.end) out.add(n.pitch);
  }
  return out;
}
