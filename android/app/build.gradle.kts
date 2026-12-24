plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// `flutter test integration_test` uninstalls the app when it finishes, which
// would delete the real app's data. Builds whose entry point is an
// integration test therefore install as a separate app,
// com.example.melodia.itest, and only that one is ever removed.
val flutterTarget = (project.findProperty("target") as String?) ?: ""
val isIntegrationTestBuild = flutterTarget.replace('\\', '/').contains("integration_test/")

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
        if (isIntegrationTestBuild) {
            applicationIdSuffix = ".itest"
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
