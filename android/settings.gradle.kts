pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = "Olo"
if (!providers.gradleProperty("oloAppleOnly").isPresent) include(":app")
include(":shared")
project(":shared").projectDir = file("../shared")
