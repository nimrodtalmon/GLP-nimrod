plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.eshapiro.grassapp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // The Grassroots App's id, the bundle id of its iOS build (ios/Runner.xcodeproj, GLP_BUNDLE_ID).
        applicationId = "com.eshapiro.grassapp"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    // The networking layer's platform plugins, compiled from networking/android
    // where they are kept, as the iOS build compiles
    // networking/ios/Runner/PlatformAttestationPlugin.swift: attestation, the
    // place geofences and the transport's foreground service.  The layer's demo
    // activity, in its own package, is compiled too and not used: the manifest
    // names this app's own, com.eshapiro.grassapp.MainActivity.
    sourceSets["main"].java.srcDir("../../../networking/android/app/src/main/kotlin")

    // Every build, whoever makes it, is signed with the one debug key of this directory (its password, android, is
    // every debug key's): a new build then installs over the last with the person's key and friends kept, where a
    // machine's own debug key would have the phone refuse it.  It is public, so it vouches for no one: a release is
    // to have a key of its own.
    signingConfigs {
        getByName("debug") {
            storeFile = file("debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {
        release {
            // The test build: the debug key above.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // Geofencing for the place predicates (spec §System Predicates):
    // GeofencingClient, its PendingIntent, and the fused location provider a
    // registration's centre comes from. Play Services is where Android's
    // geofencing lives; there is no platform API for it outside it.
    implementation("com.google.android.gms:play-services-location:21.3.0")

    // androidx.core, for the runtime permission check the plugin makes before
    // it asks the platform for anything.
    implementation("androidx.core:core-ktx:1.13.1")
}
