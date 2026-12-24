# 🎹 Melodia — Music Creation & Sharing App

A cross-platform Flutter application for composing, recording, and sharing piano melodies.

## Resume-Ready Project Narrative

**Project:** Melodia — Music Creation Tool  
**Stack:** Flutter (Dart) · Provider · audioplayers · SharedPreferences · share_plus  
**Platforms:** Android & iOS  
**Timeline:** Jan 2021 – May 2021 *(or your preferred framing)*

---

## Features Built

### 🎼 Composer Studio (Core UX)
- Interactive 2-octave piano keyboard with real-time visual feedback
- One-tap recording mode — tap keys and they're sequenced automatically
- BPM tempo control with slider + preset quick-select
- Undo last note / clear all — safe destructive action patterns
- Publish to community with one tap

### 📊 Melody Roll Visualizer
- Custom `CustomPainter`-based piano roll view
- Real-time playhead animation during playback
- Color-coded note blocks per pitch class

### 📚 Library (Home Screen)
- Draft vs. Published tab structure
- Composition cards with play count, note count, duration metadata
- Delete with confirmation dialog
- FAB for creating new compositions

### 🌐 Explore (Social Feed)
- Community feed with post cards
- Like / comment interactions (with local state)
- Genre filter chips + search
- Play community compositions inline

### 👤 Profile
- Personal stats: total compositions, published count, total notes
- Genre breakdown bar chart
- Settings surface

---

## Architecture

```
lib/
├── main.dart                  # App entry, MultiProvider setup
├── models/
│   └── models.dart            # NoteEvent, Composition, FeedPost + seed data
├── providers/
│   └── composition_provider.dart  # CompositionProvider + PlaybackProvider
├── screens/
│   ├── home_screen.dart       # Library (drafts/published)
│   ├── composer_screen.dart   # Studio (piano + melody roll + controls)
│   ├── explore_screen.dart    # Community feed
│   └── profile_screen.dart    # User profile + stats
├── widgets/
│   ├── piano_keyboard.dart    # Interactive piano keyboard widget
│   ├── melody_roll.dart       # CustomPainter melody visualizer
│   └── composition_card.dart  # Cards for library + feed
└── utils/
    ├── theme.dart             # Design system (colors, typography, constants)
    └── audio_engine.dart      # Audio playback singleton
```

**State management:** Provider (ChangeNotifier)  
**Persistence:** SharedPreferences (JSON-serialized compositions)  
**Audio:** audioplayers package — plays .mp3 note samples from assets/sounds/  

---

## Setup Instructions

### Prerequisites
- Flutter SDK ≥ 3.0.0 ([install guide](https://docs.flutter.dev/get-started/install))
- Dart ≥ 3.0.0
- Android Studio or Xcode for device/emulator testing

### Getting Started

```bash
# Clone / place project folder
cd melodia

# Install dependencies
flutter pub get

# Add piano note samples (see Note Samples section below)
# Then run:
flutter run
```

### Note Samples
The audio engine loads samples from `assets/sounds/` as `NoteFullName.mp3`.  
Example filenames: `C3.mp3`, `C#3.mp3`, `D3.mp3` ... `B5.mp3`

**Free sources for piano samples:**
- https://freepats.zenvoid.org/Piano/
- https://samplefocus.com (search "piano C4")
- Salamander Grand Piano (open-source, high quality)

If samples are absent, the app runs silently (no crashes) — useful for UI development.

---

## Resume Bullet Points (PM-focused)

Pick 2-3 of these depending on your resume space:

> **Shipped a cross-platform music creation app** in Flutter (Android & iOS) featuring an interactive piano keyboard, real-time melody roll visualizer, and a community sharing feed, applying user-centered design principles across 4 core screens.

> **Designed a real-time sequencer UX** with record/playback state machine, BPM tempo control, and custom `CustomPainter` piano-roll visualization — balancing creative flexibility with a beginner-friendly interface.

> **Architected state management** using Provider pattern with persistent local storage (SharedPreferences), enabling seamless composition save/resume across sessions.

> **Built a social sharing flow** — compose → publish → community explore — mirroring product patterns from platforms like SoundCloud, with like/comment interactions and genre-based discovery filters.

---

## Product Design Decisions (for interviews)

**Why Flutter?**  
Single codebase shipping to Android + iOS with near-native performance. Ideal for a solo project with limited timeline.

**Why Provider over Bloc/Riverpod?**  
Right-sized for this project scope — avoids boilerplate while keeping business logic cleanly separated from UI.

**Recording UX decision:**  
Chose tap-to-record (notes sequenced relative to beat timer) over MIDI-style continuous recording — more forgiving for casual users, still produces structured output.

**Social feed seeded with dummy data:**  
Demonstrates the full product loop (create → publish → discover) without requiring a backend — a common prototyping pattern in early product validation.
