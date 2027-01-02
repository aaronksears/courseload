// The new style's pages, shared by the Android and Windows apps. What only one of them can do is behind Device.kt.
plugins {
    id("org.jetbrains.kotlin.multiplatform")
    id("com.android.kotlin.multiplatform.library")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
    id("org.jetbrains.compose")
}
kotlin {
    android { namespace = "com.aaronksears.courseload.pages"; compileSdk { version = release(37) { minorApiLevel = 2 } }; minSdk = 29 }
    jvm("desktop")
    sourceSets {
        commonMain.dependencies {
            api(project(":core"))
            api(project(":look"))
            api("org.jetbrains.compose.material3:material3:1.13.0")
        }
        getByName("desktopTest").dependencies { implementation(kotlin("test-junit")); implementation(compose.desktop.currentOs) }
    }
}
