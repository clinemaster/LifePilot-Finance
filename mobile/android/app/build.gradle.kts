import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Where the release key lives, when there is one.
//
// `key.properties` is not in the repository and never will be: it holds
// a password, and the keystore it points at is the one artefact an
// Android project cannot replace. Lose it and no future build can
// update an app signed with it; leak it and somebody else can sign as
// you. `key.properties.example` shows the four lines it needs.
//
// A clone without it still builds. The release variant falls back to
// the debug key, which installs on a phone and is refused by Play —
// which is the honest behaviour for a build nobody has given a
// signing identity to.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) {
        file.inputStream().use { load(it) }
    }
}
val hasReleaseKey = keyProperties.getProperty("storeFile") != null

android {
    namespace = "com.lifepilot.lifepilot_finance"
    // Pinned ahead of the Flutter default because permission_handler_android
    // compiles against 37, and Gradle refuses to build a project whose
    // compileSdk is lower than a dependency's. Compile SDKs are backward
    // compatible; minSdk and targetSdk are untouched, so this changes
    // which devices the app supports not at all.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17

        // flutter_local_notifications schedules with java.time, which is
        // API 26+. Desugaring back-ports it so the reminder a user set
        // fires on a phone running Android 7 as well as one running 14 —
        // and the launch market has plenty of both. Without this the
        // Android build does not assemble at all.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.lifepilot.lifepilot_finance"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                // No key configured: still buildable, still installable
                // by hand, and still refused by Play. Better than a
                // build that cannot be produced at all.
                signingConfigs.getByName("debug")
            }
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
    // The back-ported java.time the desugaring above switches on.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
