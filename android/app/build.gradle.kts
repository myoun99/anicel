plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 유저 2026-10-09 (android-release-signed-with-debug-key-Q1, 「지금 업로드 키를
// 만든다」): a release is signed with the Play upload key. Until then it was
// the template's debug key — Play refuses that, and the build said nothing.
// The key and its passwords never enter the repository: the machine that
// builds a release keeps these four in its own Gradle settings
// (%USERPROFILE%\.gradle\gradle.properties), where every worktree a release
// round checks out finds them without a copy.
val uploadKey: Map<String, String?> =
    listOf(
        "anicelUploadStoreFile",
        "anicelUploadStorePassword",
        "anicelUploadKeyAlias",
        "anicelUploadKeyPassword",
    ).associateWith { providers.gradleProperty(it).orNull }
val uploadKeyMissing: List<String> =
    uploadKey.filterValues { it.isNullOrEmpty() }.keys.toList()

android {
    namespace = "com.myoun.anicel"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.myoun.anicel"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Android 13 (API 33) and up (유저 2026-12-29, card
        // the-lowest-os-follows-the-security-updates): a system whose
        // security updates have ended is not served. Google mends 14 and
        // later; 13 is kept one longer, for it is a Galaxy Tab S7's last.
        // ↩️29 since 2026-10-24, below which the engine draws with Skia
        // (`SelectedRenderingAPI`, flutter_main.cc —
        // skia-devices-out-of-release).
        minSdk = 33
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // 유저 2026-11-05 (gpu-engine-feasibility-Q2, 「요새 32비트인게 있나?
        // … 옛날껀 끊어도되」): the app ships for 64-bit devices only. The ABIs
        // are android/abis' one line, read here, by tool/release_build.sh
        // (what is compiled) and by check_android_release.sh (what came out).
        //
        // ⚠️CLEARED FIRST: the Flutter plugin, applied above, has already put
        // its own three here (FlutterPlugin.kt configureAbiWithoutSplits).
        // ↩️Until 1.0.1 this line only ADDED arm64-v8a to them, which changed
        // nothing, and 1.0.0 went out with 61 MB of armeabi-v7a.
        //
        // ⚠️AND NEEDED BESIDE THE BUILD'S --target-platform: that leaves out
        // Flutter's own 32-bit libraries, and a dependency's would still be
        // packed (package:jni's libdartjni.so) — Play reads the ABIs off the
        // folders, so it would offer a 32-bit device an app with no engine.
        ndk {
            abiFilters.clear()
            abiFilters += file("../abis").readText().trim().split(" ")
        }
    }

    // ↩️B1/2A: the C engine rode in through the qa_native FFI plugin, and
    // the app-level externalNativeBuild that predated the plugin had retired
    // with the native/ shim, until the package went (connection-round-
    // checklist, 2026-11-13). The GPU engine's library is built by its own
    // hook (packages/gpu_engine/hook/build.dart) and ships as a code asset.
    signingConfigs {
        if (uploadKeyMissing.isEmpty()) {
            create("upload") {
                storeFile = file(uploadKey.getValue("anicelUploadStoreFile")!!)
                storePassword = uploadKey.getValue("anicelUploadStorePassword")
                keyAlias = uploadKey.getValue("anicelUploadKeyAlias")
                keyPassword = uploadKey.getValue("anicelUploadKeyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload")
        }
    }

    // 유저 2026-11-22 (engine-fonts-held-twice-Q1, 「글꼴을 압축 없이 두고 둘
    // 다 비춰 쓴다」): the app's fonts lie stored in the APK, so Flutter maps
    // them instead of inflating a private copy, and the GPU engine maps the
    // same pages (EngineFaces.spansInTheApk) - about 70 MB of RAM on a
    // tablet, for about 14 MB more installed.
    androidResources {
        noCompress += "ttf"
    }

    // Every install holds all of the app's languages (res/values*/
    // languages.xml): Android asks the installed app which it has. Left to
    // itself Play hands a device its own languages' part alone, and one the
    // device is set to later has none till Play brings it. They are a word
    // each.
    bundle {
        language {
            enableSplit = false
        }
    }
}

// ⛔A release without the key STOPS here; it does not fall back to the debug
// key, which is the defect the block above replaced. Debug and profile builds
// never ask (Flutter's profile type inherits the debug signing).
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        if (uploadKeyMissing.isNotEmpty()) {
            throw GradleException(
                "A release build is signed with the Play upload key, and " +
                    "this machine's Gradle settings " +
                    "(%USERPROFILE%/.gradle/gradle.properties) lack: " +
                    uploadKeyMissing.joinToString(", ") +
                    ". See board card android-release-signed-with-debug-key.",
            )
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
