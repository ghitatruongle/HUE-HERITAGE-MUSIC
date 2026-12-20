import java.io.File
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val envStorePath = System.getenv("ANDROID_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
val envStorePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")?.takeIf { it.isNotBlank() }
val envKeyAlias = System.getenv("ANDROID_KEY_ALIAS")?.takeIf { it.isNotBlank() }
val envKeyPassword = System.getenv("ANDROID_KEY_PASSWORD")?.takeIf { it.isNotBlank() }

val resolvedStorePath = envStorePath ?: keystoreProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }
val resolvedStorePassword = envStorePassword ?: keystoreProperties.getProperty("storePassword")?.takeIf { it.isNotBlank() }
val resolvedKeyAlias = envKeyAlias ?: keystoreProperties.getProperty("keyAlias")?.takeIf { it.isNotBlank() }
val resolvedKeyPassword = envKeyPassword ?: keystoreProperties.getProperty("keyPassword")?.takeIf { it.isNotBlank() }

val resolvedStoreFile: File? = resolvedStorePath?.let { p ->
    val f = File(p)
    if (f.isAbsolute) f else rootProject.file(p)
}

val hasReleaseSigning = resolvedStoreFile != null &&
    resolvedStoreFile.exists() &&
    resolvedStorePassword != null &&
    resolvedKeyAlias != null &&
    resolvedKeyPassword != null

val requireReleaseSigning = System.getenv("REQUIRE_RELEASE_SIGNING") == "true"

if (requireReleaseSigning && !hasReleaseSigning) {
    throw GradleException("Release signing is required but keystore or credentials are missing.")
}

android {
    namespace = "com.ghita.hueheritagemusic"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.ghita.hueheritagemusic"
        minSdk = 23
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = resolvedKeyAlias
                keyPassword = resolvedKeyPassword
                storeFile = resolvedStoreFile
                storePassword = resolvedStorePassword
                storeType = "PKCS12"
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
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
