plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "tn.fstsbz.moncampus"
    // 36: file_picker's flutter_plugin_android_lifecycle requires
    // compiling against Android API 36 or later.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications scheduled notifications.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "tn.fstsbz.moncampus"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = 1
        versionName = "0.1.0"
    }

    lint {
        // file_picker's release lint AAR task fails on this Gradle
        // version (missing aar_metadata_check dir); lint is not
        // needed to ship, analyze/tests still gate the code.
        checkReleaseBuilds = false
    }

    sourceSets {
        getByName("main") {
            // Phase B: production builds forbid cleartext HTTP. A local
            // stack build opts in explicitly and only whitelists the
            // Tailscale PC + emulator hosts:
            //   MON_CAMPUS_LOCAL_STACK=true flutter build apk --release ...
            val localStack = System.getenv("MON_CAMPUS_LOCAL_STACK") == "true"
            res.srcDir(if (localStack) "src/local/res" else "src/prod/res")
        }
    }

    buildTypes {
        release {
            // Signing with the debug keys for now, so the release APK installs.
            // TODO: create a real release keystore before publishing to the Play Store.
            signingConfig = signingConfigs.getByName("debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
