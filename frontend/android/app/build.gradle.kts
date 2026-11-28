import java.util.Properties
import java.io.FileInputStream
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties (never committed). Until
// Cloud Hawk HRMS has its own upload keystore, release builds fall back to
// the debug key so they still build and install — those APKs can't go to
// the Play Store.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
val releaseStoreFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
val hasReleaseKey = releaseStoreFile?.exists() == true

android {
    namespace = "com.cloudhawk.hrms"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.cloudhawk.hrms"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = releaseStoreFile
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "Cloud Hawk HRMS: no release keystore in android/key.properties — " +
                        "signing the release build with the debug key."
                )
                signingConfigs.getByName("debug")
            }
        }
    }
}

// ML Kit's face detector through Google Play services instead of bundled in
// the app: drops its native library (~8 MB per CPU type) and models (~4 MB)
// from every APK. Same API; Play services fetches the model once per phone
// (see com.google.mlkit.vision.DEPENDENCIES in AndroidManifest.xml).
configurations.all {
    resolutionStrategy.dependencySubstitution {
        substitute(module("com.google.mlkit:face-detection"))
            .using(module("com.google.android.gms:play-services-mlkit-face-detection:17.1.0"))
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Google Play in-app updates: MainActivity reads the download progress
    // (same version the in_app_update plugin uses).
    implementation("com.google.android.play:app-update:2.1.0")
}