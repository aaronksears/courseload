// Colors, backgrounds and controls shared by the Android and Windows apps.
plugins {
    id("org.jetbrains.kotlin.multiplatform")
    id("com.android.kotlin.multiplatform.library")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
    id("org.jetbrains.compose")
}
kotlin {
    android { namespace = "com.aaronksears.courseload.look"; compileSdk { version = release(37) { minorApiLevel = 2 } }; minSdk = 29 }
    jvm("desktop")
    sourceSets {
        commonMain.dependencies {
            api(project(":core"))
            api("org.jetbrains.compose.foundation:foundation:1.13.0")
            api("org.jetbrains.compose.ui:ui:1.13.0")
        }
        getByName("desktopTest").dependencies { implementation(kotlin("test-junit")); implementation(compose.desktop.currentOs) }
    }
}
