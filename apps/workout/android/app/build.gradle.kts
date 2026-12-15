import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 출시 서명: android/key.properties(비밀값, git에 안 올림)가 있으면 그 업로드 키로 서명한다.
// 없으면 디버그 키로 서명한다 → 로컬 테스트용 release 빌드는 되지만 Google Play에는 올릴 수 없다.
// 공식 문서: https://docs.flutter.dev/deployment/android#sign-the-app (install.md 6-2절)
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKey = keystorePropertiesFile.exists()
if (hasReleaseKey) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "dev.appfactory.workout"
    // permission_handler 13은 compileSdk 37 이상이 필요하다(targetSdk는 Flutter 기본값 유지)
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.appfactory.workout"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                // 상대 경로면 android/app 기준. 절대 경로를 권장한다(예: /home/<사용자>/upload-keystore.jks)
                storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    // release 빌드 때 자동으로 도는 lintVital 검사를 끈다.
    // AGP 9.3의 lint가 JDK 17(이 PC의 flutter jdk-dir)에서 플러그인 소스(webview_flutter_android의
    // AndroidWebkitLibrary.g.kt)를 분석하다 스스로 죽는다: NoSuchMethodError 'List.removeLast()'
    // (lint 내부 코드가 JDK 21 API를 호출 = lint 버그). lintVital은 앱 의존 모듈까지 강제로 분석해서
    // 플러그인만 골라 끌 수 없다. 필요하면 `./gradlew :app:lint`로 따로 돌린다(JDK 21이면 정상 동작).
    lint {
        checkReleaseBuilds = false
    }

    buildTypes {
        release {
            if (hasReleaseKey) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "경고: android/key.properties가 없어 release 빌드를 디버그 키로 서명합니다. " +
                        "Google Play에 올릴 수 없습니다. (install.md 6-2절 참고)",
                )
                signingConfig = signingConfigs.getByName("debug")
            }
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
