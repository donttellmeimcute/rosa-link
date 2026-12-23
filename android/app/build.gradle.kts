plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "radio.rosa.rosa_link"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.donttellmeimcute.rosalink"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseStore = System.getenv("ROSA_ANDROID_KEYSTORE")
    if (!releaseStore.isNullOrBlank()) {
        signingConfigs {
            create("rosa") {
                storeFile = file(releaseStore)
                storePassword = System.getenv("ROSA_ANDROID_PASSWORD")
                keyAlias = "rosa-link"
                keyPassword = storePassword
            }
        }
    }
    buildTypes {
        release {
            if (!releaseStore.isNullOrBlank()) {
                signingConfig = signingConfigs.getByName("rosa")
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
