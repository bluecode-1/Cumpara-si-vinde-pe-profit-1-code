import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

/**
 * Release signing (F-3). Read from `android/key.properties` when that file
 * exists (gitignored; see `key.properties.example`), otherwise from the
 * environment variables PROFITNET_KEYSTORE_PATH, PROFITNET_KEYSTORE_PASSWORD,
 * PROFITNET_KEY_ALIAS and PROFITNET_KEY_PASSWORD (CI). `null` when neither
 * provides all four values.
 */
data class ReleaseSigning(
    val storeFile: File,
    val storePassword: String,
    val keyAlias: String,
    val keyPassword: String,
)

fun releaseSigning(): ReleaseSigning? {
    val propertiesFile = rootProject.file("key.properties")
    val properties: Properties? =
        if (propertiesFile.isFile) {
            val loaded = Properties()
            propertiesFile.inputStream().use { stream -> loaded.load(stream) }
            loaded
        } else {
            null
        }

    // The file, when present, is the only source; otherwise the environment.
    fun values(key: String, env: String): String? {
        val raw = if (properties != null) properties.getProperty(key) else System.getenv(env)
        return raw?.trim()?.takeIf { it.isNotEmpty() }
    }
    val storeFile = values("storeFile", "PROFITNET_KEYSTORE_PATH") ?: return null
    return ReleaseSigning(
        storeFile = rootProject.file(storeFile),
        storePassword = values("storePassword", "PROFITNET_KEYSTORE_PASSWORD") ?: return null,
        keyAlias = values("keyAlias", "PROFITNET_KEY_ALIAS") ?: return null,
        keyPassword = values("keyPassword", "PROFITNET_KEY_PASSWORD") ?: return null,
    )
}

val signing: ReleaseSigning? = releaseSigning()

/** CI smoke builds only: sign the release build with the debug key. */
val allowDebugSigning: Boolean =
    providers.gradleProperty("profitnet.allowDebugSigning").orNull?.toBoolean() == true

android {
    namespace = "ro.profitnet.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ro.profitnet.app"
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
        if (signing != null) {
            create("release") {
                storeFile = signing.storeFile
                storePassword = signing.storePassword
                keyAlias = signing.keyAlias
                keyPassword = signing.keyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                when {
                    signing != null -> signingConfigs.getByName("release")
                    allowDebugSigning -> signingConfigs.getByName("debug")
                    // Unsigned; the check below stops the build first.
                    else -> null
                }
        }
    }
}

// Environments are not flavours: they are chosen with --dart-define (see
// flutter/README.md). There is therefore exactly one release variant.
//
// Checked once the task graph is known, before any task runs, so a release
// build without signing data stops at once with this message.
if (signing == null) {
    val releaseCheck = "${project.path}:preReleaseBuild"
    gradle.taskGraph.whenReady {
        if (hasTask(releaseCheck)) {
            if (!allowDebugSigning) {
                throw GradleException(
                    "No release signing configured. Create android/key.properties " +
                        "(see android/key.properties.example) or set PROFITNET_KEYSTORE_PATH, " +
                        "PROFITNET_KEYSTORE_PASSWORD, PROFITNET_KEY_ALIAS and " +
                        "PROFITNET_KEY_PASSWORD. For a CI smoke build only, pass the Gradle " +
                        "property profitnet.allowDebugSigning=true to sign with the debug key.",
                )
            }
            logger.warn(
                "WARNING: release build signed with the DEBUG key " +
                    "(profitnet.allowDebugSigning=true). Not for distribution.",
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
