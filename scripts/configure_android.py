#!/usr/bin/env python3
"""
Configure Gradle build scripts on top of the committed `android/` directory
and the cached Flutter-generated Android Gradle skeleton.

Committed in `android/` (never regenerated on CI):
- Kotlin sources: MainActivity.kt, ApkIntegrityVerifier.kt, KaraokeUpdateJobService.kt
- Manifests & XML resources: AndroidManifest.xml (main/debug/profile), file_paths.xml,
  launch_background.xml, styles.xml, adaptive & legacy mipmap launcher icons
- Permanent 25-year release keystore: android/app/karaoke_pro_dnt_release.jks & android/key.properties
- Turbo Gradle flags: android/gradle.properties

This script only patches the Flutter-generated Gradle skeleton files:
- Disables subproject lintVital* tasks in root android/build.gradle(.kts)
- Configures minSdk=23, multiDexEnabled=true, Release signing, lint checkReleaseBuilds=false,
  and disables R8 minify/shrinkResources in android/app/build.gradle(.kts)
- Re-enforces Turbo flags in android/gradle.properties and verifies committed native files.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANDROID_DIR = ROOT / "android"
GRADLE_GROOVY = ANDROID_DIR / "app" / "build.gradle"
GRADLE_KTS = ANDROID_DIR / "app" / "build.gradle.kts"
ROOT_GRADLE_GROOVY = ANDROID_DIR / "build.gradle"
ROOT_GRADLE_KTS = ANDROID_DIR / "build.gradle.kts"
GRADLE_PROPERTIES = ANDROID_DIR / "gradle.properties"

TURBO_GRADLE_PROPERTIES = """org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError -XX:+UseParallelGC
org.gradle.daemon=true
org.gradle.parallel=true
org.gradle.caching=true
org.gradle.configureondemand=true
org.gradle.vfs.watch=false
android.useAndroidX=true
android.enableJetifier=true
android.enableDexingArtifactTransform=true
kotlin.incremental=true
kotlin.compiler.execution.strategy=in-process
systemProp.org.gradle.internal.http.connectionTimeout=60000
systemProp.org.gradle.internal.http.socketTimeout=60000
"""

REQUIRED_COMMITTED_FILES = [
    "app/src/main/AndroidManifest.xml",
    "app/src/main/kotlin/vn/dnt/karaoke/karaoke_pro_dnt/MainActivity.kt",
    "app/src/main/kotlin/vn/dnt/karaoke/karaoke_pro_dnt/ApkIntegrityVerifier.kt",
    "app/src/main/kotlin/vn/dnt/karaoke/karaoke_pro_dnt/KaraokeUpdateJobService.kt",
    "app/src/main/res/xml/file_paths.xml",
    "app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml",
    "app/karaoke_pro_dnt_release.jks",
    "key.properties",
]


def verify_committed_android_files():
    missing = [rel for rel in REQUIRED_COMMITTED_FILES if not (ANDROID_DIR / rel).exists()]
    if missing:
        print(f"ERROR: Missing committed Android files: {missing}", file=sys.stderr)
        sys.exit(1)
    print(f"Verified {len(REQUIRED_COMMITTED_FILES)} committed native Android files.")


def ensure_turbo_gradle_properties():
    GRADLE_PROPERTIES.write_text(TURBO_GRADLE_PROPERTIES, encoding="utf-8")
    print("Ensured Turbo android/gradle.properties")


def patch_root_gradle():
    """Disable lintVital tasks across all subprojects (prevents :google_sign_in_android:lintVitalAnalyzeRelease crash & speeds up Release)."""
    if ROOT_GRADLE_KTS.exists():
        text = ROOT_GRADLE_KTS.read_text(encoding="utf-8")
        if "lintVital" not in text:
            text += (
                "\nsubprojects {\n"
                "    tasks.matching { it.name.contains(\"lintVital\", ignoreCase = true) }.configureEach {\n"
                "        enabled = false\n"
                "    }\n"
                "}\n"
            )
            ROOT_GRADLE_KTS.write_text(text, encoding="utf-8")
            print("Patched root android/build.gradle.kts (disabled subproject lintVital)")

    if ROOT_GRADLE_GROOVY.exists():
        text = ROOT_GRADLE_GROOVY.read_text(encoding="utf-8")
        if "lintVital" not in text and "lintvital" not in text:
            text += (
                "\nsubprojects {\n"
                "    tasks.matching { it.name.toLowerCase().contains('lintvital') }.configureEach {\n"
                "        enabled = false\n"
                "    }\n"
                "}\n"
            )
            ROOT_GRADLE_GROOVY.write_text(text, encoding="utf-8")
            print("Patched root android/build.gradle (disabled subproject lintVital)")


def _inject_release_flags_kts(text: str) -> str:
    """Ensure release buildType explicitly disables R8 minify & shrinkResources and uses release signingConfig."""
    text = text.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = signingConfigs.getByName("release")',
    )
    if "isMinifyEnabled" not in text:
        text = re.sub(
            r'(signingConfig\s*=\s*signingConfigs\.getByName\("release"\)\s*\n)',
            r'\1            isMinifyEnabled = false\n            isShrinkResources = false\n',
            text,
            count=1,
        )
    else:
        text = re.sub(r"isMinifyEnabled\s*=\s*true", "isMinifyEnabled = false", text)
        text = re.sub(r"isShrinkResources\s*=\s*true", "isShrinkResources = false", text)
    return text


def _inject_release_flags_groovy(text: str) -> str:
    """Ensure Groovy release buildType explicitly disables R8 minify & shrinkResources and uses release signingConfig."""
    text = text.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")
    text = text.replace("signingConfig = signingConfigs.debug", "signingConfig = signingConfigs.release")
    if "minifyEnabled" not in text:
        text = re.sub(
            r"(signingConfig\s*=?\s*signingConfigs\.release\s*\n)",
            r"\1            minifyEnabled false\n            shrinkResources false\n",
            text,
            count=1,
        )
    else:
        text = re.sub(r"minifyEnabled\s+true", "minifyEnabled false", text)
        text = re.sub(r"shrinkResources\s+true", "shrinkResources false", text)
    return text


def patch_app_gradle():
    keystore_file = ANDROID_DIR / "app" / "karaoke_pro_dnt_release.jks"
    keystore_exists = keystore_file.exists()

    if GRADLE_KTS.exists():
        text = GRADLE_KTS.read_text(encoding="utf-8")
        if "import java.util.Properties" not in text:
            text = "import java.util.Properties\nimport java.io.FileInputStream\n\n" + text
        text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 23", text)
        if "multiDexEnabled" not in text:
            text = re.sub(r"(minSdk[^\n]*\n)", r"\1        multiDexEnabled = true\n", text, count=1)
        if "checkReleaseBuilds" not in text:
            lint_block = (
                "    lint {\n"
                "        checkReleaseBuilds = false\n"
                "        abortOnError = false\n"
                "    }\n\n"
                "    buildTypes {"
            )
            text = text.replace("    buildTypes {", lint_block, 1)
        if keystore_exists and "karaoke_pro_dnt_release.jks" not in text:
            signing_block = """    signingConfigs {
        create("release") {
            val props = Properties()
            val propsFile = rootProject.file("key.properties")
            if (propsFile.exists()) {
                props.load(FileInputStream(propsFile))
            }
            storeFile = file(props.getProperty("storeFile", "karaoke_pro_dnt_release.jks"))
            storePassword = props.getProperty("storePassword", "KaraokeDnt2026!")
            keyAlias = props.getProperty("keyAlias", "karaoke_dnt_key")
            keyPassword = props.getProperty("keyPassword", "KaraokeDnt2026!")
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
        text = _inject_release_flags_kts(text)
        GRADLE_KTS.write_text(text, encoding="utf-8")
        print("Patched android/app/build.gradle.kts (minSdk=23, signing, no R8/Lint)")

    if GRADLE_GROOVY.exists():
        text = GRADLE_GROOVY.read_text(encoding="utf-8")
        text = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 23", text)
        text = re.sub(r"minSdk\s+flutter\.minSdkVersion", "minSdk 23", text)
        if "multiDexEnabled" not in text:
            text = re.sub(r"(minSdk[^\n]*\n)", r"\1        multiDexEnabled true\n", text, count=1)
        if "checkReleaseBuilds" not in text:
            lint_block = (
                "    lint {\n"
                "        checkReleaseBuilds false\n"
                "        abortOnError false\n"
                "    }\n\n"
                "    buildTypes {"
            )
            text = text.replace("    buildTypes {", lint_block, 1)
        if keystore_exists and "karaoke_pro_dnt_release.jks" not in text:
            signing_block = """    signingConfigs {
        release {
            def props = new Properties()
            def propsFile = rootProject.file('key.properties')
            if (propsFile.exists()) {
                props.load(new FileInputStream(propsFile))
            }
            storeFile file(props.getProperty('storeFile', 'karaoke_pro_dnt_release.jks'))
            storePassword props.getProperty('storePassword', 'KaraokeDnt2026!')
            keyAlias props.getProperty('keyAlias', 'karaoke_dnt_key')
            keyPassword props.getProperty('keyPassword', 'KaraokeDnt2026!')
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
        text = _inject_release_flags_groovy(text)
        GRADLE_GROOVY.write_text(text, encoding="utf-8")
        print("Patched android/app/build.gradle (minSdk=23, signing, no R8/Lint)")


if __name__ == "__main__":
    verify_committed_android_files()
    ensure_turbo_gradle_properties()
    patch_root_gradle()
    patch_app_gradle()
    print("Android Turbo Gradle configuration complete.")
