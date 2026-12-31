plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.anas.tutor.arabic_ai_tutor"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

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
