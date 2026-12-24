/// The traditional Italian marking for a tempo, as printed at the top of a
/// score: 72 → "Adagio", 120 → "Allegro".
String tempoMarking(int bpm) {
  if (bpm < 50) return 'Largo';
  if (bpm < 60) return 'Lento';
  if (bpm < 76) return 'Adagio';
  if (bpm < 98) return 'Andante';
  if (bpm < 112) return 'Moderato';
  if (bpm < 132) return 'Allegretto';
  if (bpm < 168) return 'Allegro';
  if (bpm < 200) return 'Vivace';
  return 'Presto';
}
