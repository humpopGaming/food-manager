import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // Firebase config is per flavor, both gitignored (maintainer-supplied), both registered
    // under the SAME package (see "flavorDimensions" below for why there is no applicationId
    // split):
    //   src/dev/google-services.json  -> food-manager-dev,  package com.humpopgaming.foodmanager
    //   src/prod/google-services.json -> food-manager-prod, package com.humpopgaming.foodmanager
    // CI writes them from the GOOGLE_SERVICES_JSON_DEV_BASE64 / GOOGLE_SERVICES_JSON_BASE64 secrets.
    // There is deliberately no android/app/google-services.json: it would be the fallback for
    // any flavor missing its own file, silently sending dev traffic to prod. A build without
    // the matching file fails, so contributors/CI without Firebase configured cannot build.
    id("com.google.gms.google-services")
}

// Populated from android/key.properties (gitignored — see that file's own setup instructions).
// Absent for contributors/CI without the release keystore, in which case release builds fall
// back to debug signing below, same as the previous unconditional default.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.humpopgaming.foodmanager"
    // onnxruntime's transitive androidx dependencies require compileSdk >= 34.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.humpopgaming.foodmanager"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Keep rules R8 needs for reflection-created classes (see the file's header).
            proguardFiles("proguard-rules.pro")
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                // No key.properties present — fall back to debug signing so
                // `flutter run --release` still works without the keystore.
                signingConfigs.getByName("debug")
            }
        }
    }

    // dev and prod share ONE applicationId/Play listing (changed 2026-10-03): Play's closed-
    // testing requirement for a new developer account (testers opted in continuously for 14
    // days before production access) is tracked per package, so a separate `.dev` package
    // could never contribute to it — see git history on this file for the incident. The two
    // flavors still differ in app name, Firebase project and baked-in API_BASE_URL; they just
    // no longer differ in applicationId. Cost: dev and prod can no longer be installed side by
    // side on one device — installing one replaces the other (same upload-signing key, so no
    // uninstall needed first).
    flavorDimensions += "env"
    productFlavors {
        create("dev") {
            dimension = "env"
            manifestPlaceholders["appLabel"] = "Food Manager DEV"
        }
        create("prod") {
            dimension = "env"
            manifestPlaceholders["appLabel"] = "Food Manager"
        }
    }
}

// prod is release-only: a debug or profile build can never carry prod Firebase config.
androidComponents {
    beforeVariants { variant ->
        if (variant.productFlavors.any { it.second == "prod" } && variant.buildType != "release") {
            variant.enable = false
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
