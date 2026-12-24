import '../../../core/music/melody_notation.dart';
import '../../../core/music/note.dart';

/// A built-in tune for practice mode. Every one is a traditional or
/// classical melody in the public domain.
class BuiltInMelody {
  const BuiltInMelody({
    required this.id,
    required this.title,
    required this.credit,
    required this.level,
    required this.bpm,
    required this.beatsPerBar,
    required this.source,
  });

  final String id;
  final String title;

  /// Composer or origin, shown under the title.
  final String credit;

  /// 1 easy, 2 medium, 3 harder.
  final int level;
  final int bpm;
  final int beatsPerBar;
  final String source;

  List<Note> get notes => melody(source);

  String get levelLabel => const ['Easy', 'Medium', 'Harder'][level - 1];

  static BuiltInMelody? byId(String? id) {
    for (final m in kBuiltInMelodies) {
      if (m.id == id) return m;
    }
    return null;
  }
}

const List<BuiltInMelody> kBuiltInMelodies = [
  BuiltInMelody(
    id: 'mary',
    title: 'Mary Had a Little Lamb',
    credit: 'Traditional',
    level: 1,
    bpm: 100,
    beatsPerBar: 4,
    source:
        'E4:1 D4:1 C4:1 D4:1 | E4:1 E4:1 E4:2 | D4:1 D4:1 D4:2 | E4:1 G4:1 G4:2 | '
        'E4:1 D4:1 C4:1 D4:1 | E4:1 E4:1 E4:1 E4:1 | D4:1 D4:1 E4:1 D4:1 | C4:4',
  ),
  BuiltInMelody(
    id: 'twinkle',
    title: 'Twinkle, Twinkle, Little Star',
    credit: 'Traditional French melody',
    level: 1,
    bpm: 100,
    beatsPerBar: 4,
    source:
        'C4:1 C4:1 G4:1 G4:1 | A4:1 A4:1 G4:2 | F4:1 F4:1 E4:1 E4:1 | D4:1 D4:1 C4:2 | '
        'G4:1 G4:1 F4:1 F4:1 | E4:1 E4:1 D4:2 | G4:1 G4:1 F4:1 F4:1 | E4:1 E4:1 D4:2 | '
        'C4:1 C4:1 G4:1 G4:1 | A4:1 A4:1 G4:2 | F4:1 F4:1 E4:1 E4:1 | D4:1 D4:1 C4:2',
  ),
  BuiltInMelody(
    id: 'clair',
    title: 'Au clair de la lune',
    credit: 'Traditional French',
    level: 1,
    bpm: 96,
    beatsPerBar: 4,
    source:
        'C4:1 C4:1 C4:1 D4:1 | E4:2 D4:2 | C4:1 E4:1 D4:1 D4:1 | C4:4 | '
        'C4:1 C4:1 C4:1 D4:1 | E4:2 D4:2 | C4:1 E4:1 D4:1 D4:1 | C4:4',
  ),
  BuiltInMelody(
    id: 'ode',
    title: 'Ode to Joy',
    credit: 'Ludwig van Beethoven, 1824',
    level: 1,
    bpm: 108,
    beatsPerBar: 4,
    source:
        'E4:1 E4:1 F4:1 G4:1 | G4:1 F4:1 E4:1 D4:1 | C4:1 C4:1 D4:1 E4:1 | E4:1.5 D4:.5 D4:2 | '
        'E4:1 E4:1 F4:1 G4:1 | G4:1 F4:1 E4:1 D4:1 | C4:1 C4:1 D4:1 E4:1 | D4:1.5 C4:.5 C4:2',
  ),
  BuiltInMelody(
    id: 'jacques',
    title: 'Frère Jacques',
    credit: 'Traditional French',
    level: 2,
    bpm: 112,
    beatsPerBar: 4,
    source:
        'C4:1 D4:1 E4:1 C4:1 | C4:1 D4:1 E4:1 C4:1 | E4:1 F4:1 G4:2 | E4:1 F4:1 G4:2 | '
        'G4:.5 A4:.5 G4:.5 F4:.5 E4:1 C4:1 | G4:.5 A4:.5 G4:.5 F4:.5 E4:1 C4:1 | '
        'C4:1 G3:1 C4:2 | C4:1 G3:1 C4:2',
  ),
  BuiltInMelody(
    id: 'grace',
    title: 'Amazing Grace',
    credit: 'Traditional hymn tune "New Britain"',
    level: 2,
    bpm: 84,
    beatsPerBar: 3,
    source:
        'r:2 D4:1 | G4:2 B4:.5 G4:.5 | B4:2 A4:1 | G4:2 E4:1 | D4:2 D4:1 | '
        'G4:2 B4:.5 G4:.5 | B4:2 A4:1 | D5:3 | D5:2 B4:1 | '
        'D5:1.5 B4:.5 D5:.5 B4:.5 | G4:2 D4:1 | E4:1.5 G4:.5 G4:.5 E4:.5 | D4:2 D4:1 | '
        'G4:2 B4:.5 G4:.5 | B4:2 A4:1 | G4:3',
  ),
  BuiltInMelody(
    id: 'minuet',
    title: 'Minuet in G',
    credit: 'Christian Petzold, from the Anna Magdalena notebook',
    level: 2,
    bpm: 112,
    beatsPerBar: 3,
    source:
        'D5:1 G4:.5 A4:.5 B4:.5 C5:.5 | D5:1 G4:1 G4:1 | E5:1 C5:.5 D5:.5 E5:.5 Fs5:.5 | '
        'G5:1 G4:1 G4:1 | C5:1 D5:.5 C5:.5 B4:.5 A4:.5 | B4:1 C5:.5 B4:.5 A4:.5 G4:.5 | '
        'Fs4:1 G4:.5 A4:.5 B4:.5 G4:.5 | A4:3',
  ),
  BuiltInMelody(
    id: 'greensleeves',
    title: 'Greensleeves',
    credit: 'Traditional English',
    level: 3,
    bpm: 108,
    beatsPerBar: 3,
    source:
        'r:2 A4:1 | C5:2 D5:1 | E5:1.5 F5:.5 E5:1 | D5:2 B4:1 | G4:1.5 A4:.5 B4:1 | '
        'C5:2 A4:1 | A4:1.5 Gs4:.5 A4:1 | B4:2 Gs4:1 | E4:2 A4:1 | '
        'C5:2 D5:1 | E5:1.5 F5:.5 E5:1 | D5:2 B4:1 | G4:1.5 A4:.5 B4:1 | '
        'C5:1.5 B4:.5 A4:1 | Gs4:1.5 Fs4:.5 Gs4:1 | A4:3',
  ),
  BuiltInMelody(
    id: 'elise',
    title: 'Für Elise (opening)',
    credit: 'Ludwig van Beethoven, 1810',
    level: 3,
    bpm: 132,
    beatsPerBar: 3,
    source:
        'r:2 E5:.5 Ds5:.5 | E5:.5 Ds5:.5 E5:.5 B4:.5 D5:.5 C5:.5 | A4:1 r:.5 C4:.5 E4:.5 A4:.5 | '
        'B4:1 r:.5 E4:.5 Gs4:.5 B4:.5 | C5:1 r:.5 E4:.5 E5:.5 Ds5:.5 | '
        'E5:.5 Ds5:.5 E5:.5 B4:.5 D5:.5 C5:.5 | A4:1 r:.5 C4:.5 E4:.5 A4:.5 | '
        'B4:1 r:.5 E4:.5 C5:.5 B4:.5 | A4:3',
  ),
];
