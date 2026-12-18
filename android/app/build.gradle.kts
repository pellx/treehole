import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.treehole"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.treehole"
        manifestPlaceholders["appLabel"] = "treehole"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Reserve an ABI range per build: Flutter adds 1000/2000/3000
        // for split APKs. Every future universal APK must exceed older splits.
        require(flutter.versionCode in 1..210000) { "Android build number out of range" }
        versionCode = flutter.versionCode * 10000
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            val defines = providers.gradleProperty("dart-defines").orNull.orEmpty()
            if (defines.split(",").any {
                String(Base64.getDecoder().decode(it)) == "API_ORIGIN=https://test-tree.leisure.xin"
            }) {
                applicationIdSuffix = ".usbtest"
                manifestPlaceholders["appLabel"] = "树洞测试"
            } else if (defines.split(",").any {
                String(Base64.getDecoder().decode(it)) == "MESSAGES_FIXTURE=true"
            }) {
                applicationIdSuffix = ".messagestest"
                manifestPlaceholders["appLabel"] = "消息流程测试"
            }
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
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
    // uCrop 2.2.11 references OkHttp and its transitive Okio runtime.
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
