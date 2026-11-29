import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file(
    System.getenv("ANDROID_SIGNING_PROPERTIES")?.takeIf { it.isNotBlank() } ?: "key.properties",
)
if (keystorePropertiesFile.isFile) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

val requiredSigningProperties = listOf("keyAlias", "keyPassword", "storeFile", "storePassword")
val missingSigningProperties = requiredSigningProperties.filter {
    keystoreProperties.getProperty(it).isNullOrBlank()
}
val keystorePath = keystoreProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }
val releaseKeystoreFile = keystorePath?.let { file(it) }
val hasReleaseSigningConfig =
    keystorePropertiesFile.isFile &&
        missingSigningProperties.isEmpty() &&
        releaseKeystoreFile?.isFile == true

val validateReleaseSigning by tasks.registering {
    doLast {
        val problems = mutableListOf<String>()
        if (!keystorePropertiesFile.isFile) {
            problems.add("Signing properties file is missing: ${keystorePropertiesFile.absolutePath}")
        }
        if (missingSigningProperties.isNotEmpty()) {
            problems.add("Required entries are missing: ${missingSigningProperties.joinToString()}")
        }
        if (keystorePath != null && releaseKeystoreFile?.isFile != true) {
            problems.add("The keystore configured by storeFile was not found.")
        }

        check(problems.isEmpty()) {
            "Cannot build a signed release. ${problems.joinToString(" ")} " +
                "Provide the existing key.properties and keystore outside Git. " +
                "Debug builds do not require release signing credentials."
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(validateReleaseSigning)
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
}

android {
    namespace = "com.example.resq_app"

    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.example.resq_app"

        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion

        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigningConfig) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = requireNotNull(releaseKeystoreFile)
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigningConfig) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget =
            org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}