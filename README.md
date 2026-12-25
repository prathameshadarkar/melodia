# Melodia

A piano studio for your phone: compose, practise and keep your melodies. Built with Flutter for Android and iOS. Everything runs on the device; there is no server and no account.

## What it does

| Area | Screens |
| --- | --- |
| Create | **Composer studio** (multi-touch scrolling piano, record with count-in, play, undo and redo), **Piano-roll editor** (tap to add, drag to move or resize, pinch to zoom, box select, copy and paste, transpose, quantize), **Instruments and sound** (piano, electric piano, synth pad, volume, reverb) |
| Library | **Library** (drafts, published, collections; filter, sort, swipe actions, MIDI file import), **Composition page** (seekable player, details, key, duplicate), **Sheet music** (any piece written out on a staff, lit note by note as it plays; tap a bar to play from there), **Export and share** (MIDI, WAV, share links), **Voice memos**, **Search**, **Comments** |
| Practice | **Practice mode** (falling notes with an accuracy score, for your pieces and nine public-domain melodies), **Ear training** (intervals and notes, with streaks), **Chords and scales**, **Metronome and tempo** (tap tempo, time signatures, accent on beat 1) |
| You | **Onboarding**, **Explore** (sample posts, labelled as demo content), **Profile**, **Stats and streaks**, **Settings** (Light, Dark and Midnight themes, latency calibration, defaults, practice reminders, JSON backup) |

Publishing, likes, comments and profiles are stored on the device. The Explore feed is sample content that ships with the app.

## How it is built

- **State:** Riverpod. **Navigation:** go_router. **Database:** drift (SQLite).
- **Audio:** flutter_soloud (the SoLoud C++ mixer). Samples are decoded up front, the device opens in its low-latency profile, and playback is scheduled on the audio clock.
- **Sounds:** all three instruments are synthesized. `tool/gen_samples.py` generates one MP3 per semitone from C2 to C7 for each instrument (183 files) and checks every file for pitch, level and clipping. Sharps are spelled `Cs4.mp3`, because `#` is a URI fragment and breaks asset lookups.
- **Fonts:** Inter and DM Serif Display for text and Bravura for music notation, all bundled under the SIL Open Font License. The release build has no INTERNET permission.
- **Sheet music:** `core/music/score.dart` turns a list of notes into bars, note values, ties, rests and accidentals; `features/score` lays those out in staff spaces and draws them with Bravura's SMuFL glyphs. A piece with no key set gets the key signature that leaves the fewest notes needing a sign. Each bar is also given to screen readers in words, as a button that plays from there.

```
lib/
  main.dart, app.dart
  core/
    audio/      engine interface, SoLoud engine, transport
    music/      notes, sequencer, take recorder, quantize, MIDI writer and reader,
                WAV renderer, synth, scales and chords, score spelling
    db/         drift tables, legacy import
    data/       repositories
    theme/, router/, settings/, widgets/
  features/<name>/   one folder per screen
tool/           sample generator, integration-test runner
test/           unit and widget tests
integration_test/
```

The code in `core/music` is plain Dart with no Flutter or plugin dependencies, so timing, quantize, MIDI and WAV are tested without a device.

### Data from the original app

The first version of Melodia kept compositions as JSON in SharedPreferences. On first launch the new app copies them into the database (`lib/core/db/legacy_migration.dart`). The import runs once, never overwrites an existing composition, and leaves the old data in place. The application id is still `com.example.melodia`, so installing over the old app keeps its data. Change the id before publishing to a store.

## Run it

```sh
flutter pub get
flutter run                      # on a connected phone
```

Regenerate the samples (needs Python with numpy, and ffmpeg):

```sh
python3 tool/gen_samples.py
python3 tool/gen_samples.py --verify
```

`lib/core/music/synth.dart` renders the same three instruments in Dart for WAV export. If you change a recipe in the generator, change it there too.

Redraw the app icon in every Android and iOS size (needs Pillow):

```sh
python3 tool/gen_icons.py
```

Regenerate the database code after changing `lib/core/db/database.dart`:

```sh
dart run build_runner build
```

## Test it

```sh
flutter analyze
flutter test                     # unit and widget tests
tool/integration_test.sh <device-id>   # on an Android phone or emulator
```

**Use the script for the integration test, never `flutter test integration_test` or `flutter drive` directly.** When a device test ends, Flutter stops the app and by default uninstalls it, and it would pick the real app, deleting your saved melodies. The script builds the test as a separate app (`com.example.melodia.itest`), checks the built APK really has that id, runs with `--no-uninstall`, and afterwards removes only the test app by name.

## Build a release

Android:

```sh
flutter build apk --release      # build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle          # for Google Play
```

The release build is signed with the debug key so it installs out of the box. Add your own signing config in `android/app/build.gradle.kts` before publishing.

iOS (needs a Mac with Xcode and CocoaPods):

```sh
flutter build ios --release      # then archive from Xcode
```

Running on a real iPhone needs a signing team set in Xcode (Runner target, Signing and Capabilities). A free Apple ID works for your own device.

## Known limits

- **Tested on Android only.** On a Galaxy S10 (Android 12): installing over the old app, the data import, the composer, the note editor and export. On an emulator (API 37): the integration test, the release build, voice memos, backup, reminders, landscape, MIDI file import and sheet music.
- **iOS has not been built or run.** The project is configured for it (deployment target 15, microphone text, notification delegate, share-link scheme, Podfile), but the machine it was written on had no Xcode.
- Share links use the `melodia://` scheme, so they open only on a phone that has Melodia installed, and some messengers don't make them tappable.
- Sheet music is read-only and written to the nearest sixteenth note, with one voice on each staff. Triplets are rounded, and a piece with notes of different lengths sounding together in one hand is not written out; the page says so instead of showing a wrong score.
- WAV export is rendered without reverb.
- Voice memo audio is not included in JSON backups.
