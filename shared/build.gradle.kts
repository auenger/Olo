plugins { kotlin("multiplatform") }
kotlin {
    jvm()
    listOf(iosArm64(), iosSimulatorArm64(), macosArm64()).forEach { target ->
        target.binaries.framework {
            baseName = "OloCore"
            isStatic = true
        }
    }
    sourceSets {
        commonMain.dependencies { implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.10.0") }
        jvmMain.dependencies { implementation("org.bouncycastle:bcprov-jdk15to18:1.83") }
        commonTest.dependencies { implementation(kotlin("test")) }
    }
}
