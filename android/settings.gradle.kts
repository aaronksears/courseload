pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories { google(); mavenCentral() }
}
rootProject.name = "CourseLoad"
include(":app", ":core", ":look", ":pages", ":windows")
project(":windows").projectDir = file("../windows")
// Shared by both apps.
project(":core").projectDir = file("../kotlin/core")
project(":look").projectDir = file("../kotlin/look")
project(":pages").projectDir = file("../kotlin/pages")
