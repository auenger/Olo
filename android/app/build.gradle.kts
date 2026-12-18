import java.security.MessageDigest
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}
android {
    namespace = "local.olo.eyes"
    compileSdk { version = release(37) }
    defaultConfig {
        applicationId = "local.olo.companion"
        minSdk = 28
        if(providers.gradleProperty("oloArm64").isPresent) ndk { abiFilters += "arm64-v8a" }
        targetSdk = 36
        versionCode = 7
        versionName = "0.2.5"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true }
}
dependencies {
    androidTestImplementation(platform("androidx.compose:compose-bom:2026.02.01"))
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    implementation(project(":shared"))
    implementation("io.github.dokar3:quickjs-kt:1.1.3")
    implementation("com.alphacephei:vosk-android:0.3.75@aar")
    implementation("net.java.dev.jna:jna:5.18.1@aar")
    implementation(platform("androidx.compose:compose-bom:2026.02.01"))
    implementation("androidx.activity:activity-compose:1.12.4")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.camera:camera-camera2:1.4.2")
    implementation("androidx.camera:camera-lifecycle:1.4.2")
    implementation("com.google.mlkit:face-detection:16.1.7")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
}

// Optional verified offline Mandarin model. No model download during Gradle configuration.
providers.gradleProperty("oloMandarin").orNull?.let { source ->
    val dir = file(source)
    require(dir.list()?.toList() == listOf("mandarin.zip"))
    val sha = MessageDigest.getInstance("SHA-256").digest(dir.resolve("mandarin.zip").readBytes())
    check(sha.joinToString("") { "%02x".format(it) } == "3af8b0e7e0f835ae9d414ce5df580237a3cfb08d586c9fbbb0f7ff29ad5b14ba")
    android.sourceSets.getByName("main").assets.srcDir(dir)
}

val bundlePi by tasks.registering(Exec::class) {
    workingDir(rootProject.file("pi"))
    inputs.files(fileTree(rootProject.file("pi")) { include("*.mjs","*.json","LICENSE.pi") })
    outputs.dir(layout.buildDirectory.dir("generated/pi"))
    commandLine("node", "build.mjs")
}
android.sourceSets.getByName("main").assets.srcDir("build/generated/pi")
tasks.named("preBuild") { dependsOn(bundlePi) }

val interfaceCatalog = tasks.register<Copy>("interfaceCatalog") {
    from(rootProject.file("../ios/Olo/Resources/Interface.json"))
    into(layout.buildDirectory.dir("generated/interface"))
}
android.sourceSets.getByName("main").assets.srcDir("build/generated/interface")
tasks.named("preBuild") { dependsOn(interfaceCatalog) }
