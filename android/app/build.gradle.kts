import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val isSplitPerAbi = project.findProperty("split-per-abi")?.toString()?.toBoolean() ?: false
val requestedPlatforms = project.findProperty("target-platform")?.toString()?.trim()
val isReleaseTask = gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
val explicitX64Only = requestedPlatforms == "android-x64"

val dartDefinesRaw = project.findProperty("dart-defines")?.toString().orEmpty()
val decodedDartDefineUrl = dartDefinesRaw
    .split(',')
    .mapNotNull { entry ->
        try {
            val decoded = String(Base64.getDecoder().decode(entry.trim()), Charsets.UTF_8)
            if (decoded.startsWith("PALADIN_BASE_URL=")) decoded.substringAfter("=") else null
        } catch (_: Exception) {
            null
        }
    }
    .firstOrNull()
val defaultPaladinBaseUrl = (
    decodedDartDefineUrl
        ?: (project.findProperty("PALADIN_BASE_URL") as String?)
        ?: System.getenv("PALADIN_BASE_URL")
        ?: "https://paladin.com.pe"
).trim().trimEnd('/').ifBlank { "https://paladin.com.pe" }

android {
    namespace = "pe.com.paladin.app_ciudadana"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        resValues = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "pe.com.paladin.app_ciudadana"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        resValue("string", "paladin_default_base_url", defaultPaladinBaseUrl)

        // En builds release sin split-per-abi ni x86_64 explícito, generar APK ARM universal (sin x86_64 de emulador)
        if (isReleaseTask && !isSplitPerAbi && !explicitX64Only) {
            ndk {
                abiFilters.clear()
                abiFilters += listOf("armeabi-v7a", "arm64-v8a")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        if (!isSplitPerAbi && !explicitX64Only) {
            variant.packaging.jniLibs.excludes.add("**/x86_64/**")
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
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("com.squareup.okhttp3:okhttp-sse:4.12.0")
    implementation("androidx.multidex:multidex:2.0.1")
}

configurations.all {
    resolutionStrategy {
        force("com.squareup.okhttp3:okhttp:4.12.0")
        force("com.squareup.okhttp3:okhttp-sse:4.12.0")
    }
}
