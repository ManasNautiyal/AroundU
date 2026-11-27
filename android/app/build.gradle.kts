import org.gradle.api.GradleException
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.aroundu.aroundu"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.aroundu.aroundu"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            val keystorePropertiesFile = rootProject.file("key.properties")
            val isReleaseBuildRequested = gradle.startParameter.taskNames.any {
                it.contains("Release", ignoreCase = true) ||
                    it.contains("bundle", ignoreCase = true)
            }
            if (keystorePropertiesFile.exists()) {
                val keystoreProperties = Properties()
                keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }

                val alias = keystoreProperties.getProperty("keyAlias")?.trim().orEmpty()
                val keyPass = keystoreProperties.getProperty("keyPassword")?.trim().orEmpty()
                val storePath = keystoreProperties.getProperty("storeFile")?.trim().orEmpty()
                val storePass = keystoreProperties.getProperty("storePassword")?.trim().orEmpty()

                if (alias.isEmpty() || keyPass.isEmpty() || storePath.isEmpty() || storePass.isEmpty()) {
                    throw GradleException(
                        "android/key.properties must define non-empty keyAlias, keyPassword, storeFile, and storePassword."
                    )
                }

                val resolvedStoreFile = file(storePath)
                if (!resolvedStoreFile.exists()) {
                    throw GradleException("Release keystore file not found at: ${resolvedStoreFile.path}")
                }

                keyAlias = alias
                keyPassword = keyPass
                storeFile = resolvedStoreFile
                storePassword = storePass
            } else if (isReleaseBuildRequested) {
                throw GradleException(
                    "Release signing requires android/key.properties. See DEPLOYMENT_GUIDE.md for setup instructions."
                )
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
}
