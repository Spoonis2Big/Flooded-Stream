import org.jetbrains.kotlin.gradle.dsl.JvmTarget

// Plain Kotlin/JVM so the parsing and Xtream code can be unit-tested without an Android device.
plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
}

dependencies {
    api(libs.kotlinx.coroutines.core)
    implementation(libs.kotlinx.serialization.json)
    api(libs.okhttp)
    // Android ships an XmlPullParser; on the JVM (tests) kxml2 provides one. Bundling it in the APK
    // would clash with the platform's copy, hence compileOnly.
    compileOnly(libs.kxml2)

    testImplementation(kotlin("test"))
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.launcher)
    testImplementation(libs.kxml2)
}

tasks.test { useJUnitPlatform() }
