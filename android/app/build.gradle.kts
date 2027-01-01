plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

val pinnedNdkVersion: String =
    providers.gradleProperty("android.ndk.version").getOrElse("28.2.13676358")

android {
    namespace = "com.anas.tutor.arabic_ai_tutor"
    compileSdk = 37
    // Pinned (see android/gradle.properties) instead of `flutter.ndkVersion`:
    // a floating version turns every CI run into an unguarded ~700 MB NDK
    // download inside the configuration phase, and one truncated zip fails
    // assembleRelease before any Dart code is compiled.
    ndkVersion = pinnedNdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    signingConfigs {
        // Stable personal keystore so every APK upgrade installs over the
        // previous build instead of failing with "App not installed".
        create("personal") {
            storeFile = file("personal-release.jks")
            storePassword = "personal123456"
            keyAlias = "personal_key"
            keyPassword = "personal123456"
        }
    }

    defaultConfig {
        applicationId = "com.anas.tutor.arabic_ai_tutor"
        minSdk = 24
        targetSdk = 37
        // Monotonic per-build code: Android only accepts an update when the
        // new versionCode is strictly greater than the installed one.
        versionCode = (System.currentTimeMillis() / 60000).toInt()
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            signingConfig = signingConfigs.getByName("personal")
        }
        release {
            signingConfig = signingConfigs.getByName("personal")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21)
    }
}

flutter {
    source = "../.."
}
