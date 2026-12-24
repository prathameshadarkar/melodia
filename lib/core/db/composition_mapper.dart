import 'package:drift/drift.dart';

import '../models/composition.dart';
import '../music/instrument.dart';
import '../music/note.dart';
import 'database.dart';

Composition compositionFromRow(CompositionRow r) => Composition(
  id: r.id,
  title: r.title,
  description: r.description,
  genre: r.genre,
  bpm: r.bpm,
  beatsPerBar: r.beatsPerBar,
  beatUnit: r.beatUnit,
  instrument: Instrument.byId(r.instrument),
  keyRoot: r.keyRoot,
  scale: r.scale,
  notes: decodeNotes(r.notesJson),
  status: CompositionStatus.byName(r.status),
  collectionId: r.collectionId,
  coverEmoji: r.coverEmoji,
  playCount: r.playCount,
  likeCount: r.likeCount,
  createdAt: r.createdAt,
  updatedAt: r.updatedAt,
);

CompositionsCompanion compositionToRow(Composition c) => CompositionsCompanion(
  id: Value(c.id),
  title: Value(c.title),
  description: Value(c.description),
  genre: Value(c.genre),
  bpm: Value(c.bpm),
  beatsPerBar: Value(c.beatsPerBar),
  beatUnit: Value(c.beatUnit),
  instrument: Value(c.instrument.id),
  keyRoot: Value(c.keyRoot),
  scale: Value(c.scale),
  notesJson: Value(encodeNotes(c.notes)),
  noteCount: Value(c.notes.length),
  lengthBeats: Value(c.lengthBeats),
  status: Value(c.status.name),
  collectionId: Value(c.collectionId),
  coverEmoji: Value(c.coverEmoji),
  playCount: Value(c.playCount),
  likeCount: Value(c.likeCount),
  createdAt: Value(c.createdAt),
  updatedAt: Value(c.updatedAt),
);
