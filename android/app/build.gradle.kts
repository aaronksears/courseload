import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// The signing key lives outside this public repository. android/build-apk.sh makes
// it the first time and passes its folder here. Without it, only debug builds work.
val signingDir = providers.environmentVariable("COURSELOAD_ANDROID_SIGNING").orNull
val signing = signingDir?.let { dir ->
    file("$dir/signing.properties").takeIf { it.exists() }?.let { f -> Properties().apply { f.inputStream().use { load(it) } } }
}

android {
    namespace = "com.aaronksears.courseload"
    compileSdk { version = release(37) { minorApiLevel = 2 } }

    defaultConfig {
        applicationId = "com.aaronksears.courseload"
        minSdk = 29
        targetSdk = 36
        versionCode = providers.environmentVariable("COURSELOAD_BUILD").orNull?.toInt() ?: 1
        versionName = "1.0"
    }
    signingConfigs {
        if (signing != null) create("release") {
            storeFile = file("$signingDir/courseload.jks")
            storePassword = signing.getProperty("password")
            keyAlias = "courseload"
            keyPassword = signing.getProperty("password")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.findByName("release")
        }
    }
    sourceSets["main"].assets.directories.add("../../kotlin/look/fonts")
    buildFeatures { compose = true; buildConfig = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation(project(":core"))
    implementation(project(":look"))
    implementation(project(":pages"))
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation("androidx.core:core-ktx:1.20.0")
    implementation("androidx.webkit:webkit:1.18.0")
    implementation("androidx.work:work-runtime-ktx:2.12.0")
    implementation("androidx.media3:media3-exoplayer:1.11.2")
    implementation("androidx.media3:media3-session:1.11.2")
    implementation("androidx.media3:media3-transformer:1.11.2")
    implementation("androidx.media3:media3-effect:1.11.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517") // Android has its own; plain Java tests need this one
}
