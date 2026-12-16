plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.io.FileInputStream
import java.util.Properties

// 默认包名（飞牛音乐正式包）。
val DEFAULT_APP_ID = "com.feiniu.music"
// CI 汽水音乐兼容包包名：仅用于 GitHub Actions 自动打包（--android-project-arg
// applicationIdOverride=com.luna.music），本地构建不传入该属性，恒为正式包名。
val appIdOverride: String? = project.findProperty("applicationIdOverride") as String?
// 投影/电视精简版（TV_LITE）与正式包并存安装时使用独立应用名，CI 传
// --android-project-arg appLabelOverride=…；未传入时保持「飞牛音乐」。
val appLabelOverride: String? = project.findProperty("appLabelOverride") as String?
// 每次 Android 构建只依赖当前 ABI 的独立 AAR，避免多个 AAR 中 gomobile Java 类重复。
// CI 会分别构建三个 ABI；本地可通过 -Pp2pAndroidAbis 指定目标架构。
val p2pAndroidAbis = (project.findProperty("p2pAndroidAbis") as String?
    ?: "arm64-v8a")
    .split(",")
    .map { it.trim() }
    .filter { it.isNotEmpty() }
    .distinct()
val supportedP2pAndroidAbis = setOf("arm64-v8a", "armeabi-v7a", "x86_64")
require(p2pAndroidAbis.isNotEmpty() && p2pAndroidAbis.all { it in supportedP2pAndroidAbis }) {
    "p2pAndroidAbis must be a comma-separated subset of $supportedP2pAndroidAbis"
}
require(p2pAndroidAbis.size == 1) {
    "Build each Android ABI separately; p2pAndroidAbis must contain exactly one ABI to avoid duplicate gomobile classes."
}
val splitPerAbi = project.findProperty("split-per-abi")?.toString() == "true"
val p2pAarFiles = p2pAndroidAbis.map { abi ->
    file("../../native/p2p/fnp2p-android-$abi.aar")
}

android {
    // namespace 与 Kotlin 源码包名保持一致，不能随 applicationId 变化。
    namespace = "com.feiniu.music"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    buildFeatures {
        // Shizuku 特权服务：主工程含 AIDL（IPrivilegedService/IPrivilegedLogCallback），
        // 需显式开启 AIDL 编译，否则生成的 Stub 接口不可用。
        aidl = true
    }

    kotlin {
        compilerOptions {
            jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        }
    }

    defaultConfig {
        // applicationId：CI 传 applicationIdOverride 时（如 com.luna.music 汽水音乐
        // 兼容包）覆盖为传入值；本地构建恒为正式包名 com.feiniu.music。
        applicationId = appIdOverride ?: DEFAULT_APP_ID
        // 应用名：正式包与汽水音乐兼容包统一为「飞牛音乐」，不区分命名。
        manifestPlaceholders["appLabel"] = appLabelOverride ?: "飞牛音乐"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 27
        testInstrumentationRunner = "com.feiniu.music.p2p.P2pSmokeTest"
        targetSdk = flutter.targetSdkVersion
        if (!splitPerAbi) {
            ndk {
                abiFilters.clear()
                abiFilters.addAll(p2pAndroidAbis)
            }
        }
        versionName = flutter.versionName
        // Derive a monotonic versionCode from the semantic version so the
        // version string stays clean (e.g. "1.3.1", no "+N"). The optional
        // pubspec build number (flutter.versionCode, default 1) is the
        // maintenance counter. Example: 1.3.1 -> 1030101, 1.3.1+2 -> 1030102.
        run {
            val parts = (flutter.versionName).split(".")
            val major = parts.getOrNull(0)?.toIntOrNull() ?: 0
            val minor = parts.getOrNull(1)?.toIntOrNull() ?: 0
            val patch = parts.getOrNull(2)?.toIntOrNull() ?: 0
            versionCode = (major * 10000 + minor * 100 + patch) * 100 +
                flutter.versionCode
        }
    }

    val keystoreProperties = Properties()
    val keystorePropertiesFile = rootProject.file("key.properties")
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
    }
    fun prop(name: String): String? {
        return System.getenv(name) ?: keystoreProperties.getProperty(name)
    }
    val storeFilePath = prop("SIGNING_STORE_FILE")
    val storePasswordValue = prop("SIGNING_STORE_PASSWORD")
    val keyAliasValue = prop("SIGNING_KEY_ALIAS")
    val keyPasswordValue = prop("SIGNING_KEY_PASSWORD")
    val hasReleaseSigning = !storeFilePath.isNullOrBlank() &&
        !storePasswordValue.isNullOrBlank() &&
        !keyAliasValue.isNullOrBlank() &&
        !keyPasswordValue.isNullOrBlank()

    signingConfigs {
        create("release") {
            if (hasReleaseSigning) {
                storeFile = file(storeFilePath!!)
                storePassword = storePasswordValue
                keyAlias = keyAliasValue
                keyPassword = keyPasswordValue
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // No keystore configured: fall back to debug signing so local
                // sideload builds still work, but make it LOUD — a debug-signed
                // build must never be uploaded to the Play Store.
                logger.warn(
                    "\n**********\n" +
                    "WARNING: release build is using the DEBUG signing key " +
                    "(no key.properties / SIGNING_* env vars found).\n" +
                    "This APK is fine for local install but will be REJECTED by " +
                    "the Play Store and cannot upgrade a properly-signed install.\n" +
                    "Configure android/key.properties to sign for distribution.\n" +
                    "**********\n"
                )
                signingConfigs.getByName("debug")
            }
            // Code shrinking (R8/minify) is intentionally OFF: this is a
            // Flutter app whose size is dominated by native .so + assets that
            // R8 cannot shrink (enabling it changed the APK size by <2% in
            // testing), while the Kotlin-serialization-based lyricon provider
            // carries reflection/serializer risk under obfuscation. The keep
            // rules in proguard-rules.pro are kept ready: to enable shrinking,
            // flip these to true and test the floating-lyrics + media paths.
            isMinifyEnabled = false
            isShrinkResources = false
            // 压缩 Release APK 中的 JNI 动态库，减少 P2P Go 运行时带来的下载体积。
            // 安装时由系统解压到 native library 目录；Debug 保持原有配置。
            packaging {
                jniLibs {
                    useLegacyPackaging = true
                }
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        debug {
            isMinifyEnabled = false
            // debug 构建跳过 strip native libs 以解决 NDK 兼容问题
            packaging {
                jniLibs {
                    useLegacyPackaging = false
                }
            }
        }
    }
}

dependencies {
    implementation(files(p2pAarFiles))
    implementation("org.jupnp:org.jupnp.android:3.0.3")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // DlnaCapabilitiesBridge 位于 app 模块；投屏插件的 jUPnP 依赖为
    // implementation，不会传递到主工程编译类路径，因此需显式声明同版本依赖。
    implementation("org.jupnp:org.jupnp.android:3.0.3")
    implementation("org.jupnp:org.jupnp.support:3.0.3")
    implementation("io.github.proify.lyricon:provider:0.1.68")
    // Shizuku：歌词灵动岛焦点通知绕过系统白名单限制（ShizukuManager 等）。
    // api 自带 rikka.sui.Sui（"API of Shizuku and Sui"），无需单独引入 sui。
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")
}

flutter {
    source = "../.."
}

val verifyP2pCore by tasks.registering {
    doLast {
        p2pAarFiles.forEachIndexed { index, aar ->
            val abi = p2pAndroidAbis[index]
            check(aar.isFile) {
                "Missing native/p2p/fnp2p-android-$abi.aar. Run tool/fetch_p2p_core.dart or export it from FeiNiuMusicP2PCore."
            }
            check(zipTree(aar).matching { include("jni/$abi/libgojni.so") }.files.isNotEmpty()) {
                "Android P2P AAR for $abi is missing jni/$abi/libgojni.so"
            }
        }
    }
}
val p2pAutoFetch = project.findProperty("p2pAutoFetch")?.toString() != "false"
val fetchP2pCore by tasks.registering {
    onlyIf { p2pAutoFetch }
    doLast {
        val local = Properties().apply {
            rootProject.file("local.properties").inputStream().use { load(it) }
        }
        val flutterSdk = local.getProperty("flutter.sdk")
            ?: throw GradleException("local.properties is missing flutter.sdk")
        val dartName = if (System.getProperty("os.name").startsWith("Windows", ignoreCase = true)) {
            "dart.exe"
        } else {
            "dart"
        }
        val dart = File(flutterSdk, "bin/cache/dart-sdk/bin/$dartName")
        val appRoot = rootProject.projectDir.parentFile
        val archNames = mapOf(
            "arm64-v8a" to "arm64",
            "armeabi-v7a" to "arm",
            "x86_64" to "amd64",
        )
        p2pAndroidAbis.forEach { abi ->
            val result = providers.exec {
                workingDir(appRoot)
                commandLine(
                    dart.absolutePath,
                    appRoot.resolve("tool/fetch_p2p_core.dart").absolutePath,
                    "--target",
                    "android",
                    "--arch",
                    archNames.getValue(abi),
                )
            }.result.get()
            if (result.exitValue != 0) {
                throw GradleException("Unable to download the latest FeiNiuMusicP2PCore release for Android ABI $abi")
            }
        }
    }
}
tasks.named("verifyP2pCore").configure { dependsOn(fetchP2pCore) }
tasks.named("preBuild").configure { dependsOn(verifyP2pCore) }
