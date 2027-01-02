pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories { google(); mavenCentral() }
}
rootProject.name = "CourseLoad"
include(":app", ":core", ":look", ":pages")
// Shared with the Windows app.
project(":core").projectDir = file("../kotlin/core")
project(":look").projectDir = file("../kotlin/look")
project(":pages").projectDir = file("../kotlin/pages")
