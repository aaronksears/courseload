import org.jetbrains.compose.desktop.application.dsl.TargetFormat

// The Windows app. It builds and runs on a Mac too, for checking the layout.
plugins {
    id("org.jetbrains.kotlin.jvm")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
    id("org.jetbrains.compose")
}
/** Goes up with every change, so the app can tell a newer build from its own. */
val build = System.getenv("COURSELOAD_BUILD")?.toIntOrNull() ?: 1
kotlin { jvmToolchain(21) }
dependencies {
    implementation(project(":pages"))
    implementation(compose.desktop.currentOs)
    implementation("net.java.dev.jna:jna-platform:5.17.0") // Windows' own sound, encryption and sleep settings
    implementation("org.apache.pdfbox:pdfbox:3.0.5")
    implementation("org.json:json:20250517")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-swing:1.10.2")
    testImplementation(kotlin("test-junit"))
}
val parts = tasks.register<Sync>("parts") {
    from("../kotlin/look/fonts") { into("common/fonts") }
    from("icon.png") { into("common") }
    into(layout.buildDirectory.dir("parts"))
}
compose.desktop.application {
    mainClass = "com.aaronksears.courseload.MainKt"
    jvmArgs += listOf("-Dcourseload.build=$build", "-Xmx1g", "-Dsun.java2d.dpiaware=true")
    nativeDistributions {
        targetFormats(TargetFormat.Msi)
        packageName = "CourseLoad"
        packageVersion = "1.0.$build"
        description = "CourseLoad"
        vendor = "CourseLoad"
        appResourcesRootDir.set(layout.dir(parts.map { it.destinationDir }))
        modules("java.desktop", "java.naming", "java.sql", "jdk.crypto.ec", "jdk.unsupported", "java.net.http", "jdk.accessibility")
        windows {
            iconFile.set(file("icon.ico"))
            menu = true
            shortcut = true
            perUserInstall = true // no administrator needed, for updates either
            upgradeUuid = "5b1a5f0e-3c0e-4a7b-9a53-0c6f5d6a2b71"
        }
    }
}
/** Where everything is, to start the app or its picture tool without Gradle. */
tasks.register("paths") { dependsOn("testClasses", parts); val all = sourceSets["test"].runtimeClasspath; val to = layout.buildDirectory.file("paths.txt"); inputs.files(all); outputs.file(to); doLast { to.get().asFile.writeText(all.asPath) } }
tasks.withType<Test> { systemProperty("courseload.fonts", file("../kotlin/look/fonts").path); if (System.getenv("COURSELOAD_HOME") == null) systemProperty("courseload.home", layout.buildDirectory.dir("test-home").get().asFile.path); maxHeapSize = "1g"; testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL; showStandardStreams = true } }
