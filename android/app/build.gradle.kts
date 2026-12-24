plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Device integration tests must never touch the real app: Flutter stops and,
// by default, uninstalls the app a device test ran in, which would delete
// saved melodies. tool/integration_test.sh therefore sets the Gradle property
// melodiaAppIdSuffix (through ORG_GRADLE_PROJECT_melodiaAppIdSuffix), which
// makes the build install as a separate app, com.example.melodia.itest.
// Nothing else sets it, so ordinary builds are unaffected.
val appIdSuffix = (project.findProperty("melodiaAppIdSuffix") as String?)?.takeIf { it.isNotBlank() }

android {
    namespace = "com.example.melodia"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications needs core library desugaring.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Kept as com.example.melodia so installs upgrade the original app in
        // place and its saved compositions can be migrated. Change it (and
        // accept a fresh install) before publishing to a store.
        applicationId = "com.example.melodia"
        // Android 7.0. Every plugin in use supports it.
        minSdk = 24
        multiDexEnabled = true
        if (appIdSuffix != null) {
            applicationIdSuffix = appIdSuffix
        }
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Signed with the debug keys so `flutter run --release` and
            // `flutter build apk` work out of the box. Add a real signing
            // config before publishing.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
