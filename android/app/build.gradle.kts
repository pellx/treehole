import java.util.Base64
import java.io.FileInputStream
import java.util.Properties

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasReleaseSigning = keystorePropertiesFile.isFile

if (hasReleaseSigning) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

fun requiredKeystoreProperty(name: String): String =
    keystoreProperties.getProperty(name)
        ?: error("Missing '$name' in ${keystorePropertiesFile.path}")

fun resolveKeystoreFile(path: String): File {
    val candidate = File(path)
    return if (candidate.isAbsolute) candidate else rootProject.file(path)
}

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

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = requiredKeystoreProperty("keyAlias")
                keyPassword = requiredKeystoreProperty("keyPassword")
                storeFile = resolveKeystoreFile(requiredKeystoreProperty("storeFile"))
                storePassword = requiredKeystoreProperty("storePassword")
            }
        }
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
            } else {
                // Production-origin debug builds still use the isolated test package
                // so they cannot replace the user's normal application or its data.
                applicationIdSuffix = ".usbtest"
                manifestPlaceholders["appLabel"] = "树洞测试"
            }
        }
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // Keep local release builds usable when no key.properties is present.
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
    // uCrop 2.2.11 references OkHttp and its transitive Okio runtime.
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    // The uCrop activity uses Theme.AppCompat.Light.NoActionBar in the app manifest.
    implementation("androidx.appcompat:appcompat:1.7.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
