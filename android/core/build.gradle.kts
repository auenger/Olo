plugins { kotlin("multiplatform") }
kotlin {
    jvm()
    iosArm64()
    iosSimulatorArm64()
    sourceSets {
        jvmMain.dependencies { implementation("org.bouncycastle:bcprov-jdk15to18:1.83") }
        commonTest.dependencies { implementation(kotlin("test")) }
    }
}
