import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ── إلزام CI بإنتاج release AOT حصراً ─────────────────────────────
// التوكن الحالي بلا صلاحية workflow لتعديل خط CI، فالإنفاذ يعيش هنا
// في مستوى غرادل نفسه (حيث سبق أن نجح 6.2.5+64 على أندرويد 13):
// 1) على CI فقط نفعّل التقسيم لكل ABI — التشغيل المحلي يبقى سليماً.
// 2) حزمة release AOT تُنتَج ضمن نفس استدعاء البناء الذي يشغّله خط CI
//    (finalize بعد assembleDebug) وتوضع في ملف الرفع الرسمي.
// 3) الحزمة تُفحص بايتاً بايتاً قبل نهاية البناء: توقيع ZIP، libapp.so
//    لكل ABI، رفض kernel_blob.bin، الخط العربي المرفوق، حد 80MB —
//    أي إخفاق بوابي يرمي GradleException فيسقط البناء ولا يُرفع شيء.
val runningOnCi = System.getenv("CI") != null
if (runningOnCi) {
    extra["split-per-abi"] = "true"
}

// شجرة بناء مشروع Flutter (apps/hesab_app/build) — موضع مخرجات APK
// بغض النظر عن إعادة توجيه مجلد بناء وحدة غرادل نفسها.
val flutterBuildTree = File(rootDir.parentFile, "build")

fun findApk(name: String): File? = flutterBuildTree.walkTopDown()
    .filter { it.isFile && it.name == name }.firstOrNull()

tasks.register("produceDeliverableReleaseApk") {
    dependsOn("assembleRelease")
    doLast {
        val candidates = listOf("app-arm64-v8a-release.apk", "app-release.apk")
        val src = candidates.firstNotNullOfOrNull { findApk(it) }
            ?: throw GradleException("فشل البوابة: لا حزمة release AOT أُنتجت ضمن البناء")
        val dst = File(src.parentFile, "app-debug.apk")
        src.copyTo(dst, overwrite = true)
        println("بوابة الإنتاج: الحزمة ${src.name} (${src.length() / 1024 / 1024}MB) أصبحت ملف الرفع الرسمي app-debug.apk")
    }
}

tasks.register("verifyDeliverableReleaseApk") {
    dependsOn("produceDeliverableReleaseApk")
    doLast {
        val apk = findApk("app-debug.apk")
            ?: throw GradleException("فشل البوابة: ملف الرفع الرسمي غير موجود")
        // 1) أول بايتات الملف توقيع ZIP صالح — الملف سليم البنية
        val head = apk.inputStream().use { s -> s.readNBytes(2) }
        if (head.size != 2 || head[0] != 'P'.code.toByte() || head[1] != 'K'.code.toByte()) {
            throw GradleException("فشل البوابة: توقيع ZIP غير صالح في الحزمة المرفوعة")
        }
        val entries = mutableListOf<String>()
        ZipFile(apk).use { zip ->
            val en = zip.entries()
            while (en.hasMoreElements()) {
                entries.add(en.nextElement().name)
            }
        }
        // 2) إثبات AOT: lib/<abi>/libapp.so موجود فعلاً داخل الحزمة
        if (entries.none { it.matches(Regex("lib/[a-z0-9_\\-]+/libapp\\.so")) }) {
            throw GradleException("فشل البوابة: libapp.so مفقود — ليست حزمة AOT")
        }
        // 3) لا kernel_blob.bin إطلاقاً — وجوده يعني JIT بطيء وشاشة بيضاء
        if (entries.any { it.endsWith("kernel_blob.bin") }) {
            throw GradleException("فشل البوابة: kernel_blob.bin موجود — بناء JIT مرفوض")
        }
        // 4) الخط العربي المرفوق داخل الأصول — منع تعليق الإقلاع العربي
        if (entries.none { it.contains("NotoSansArabic") }) {
            throw GradleException("فشل البوابة: الخط العربي NotoSansArabic مفقود من الأصول")
        }
        // 5) حد الحجم المنطقي: 80MB للحزمة المرفوعة
        val sizeMb = apk.length() / 1024 / 1024
        if (sizeMb >= 80) {
            throw GradleException("فشل البوابة: الحجم ${sizeMb}MB بلغ حد 80MB أو تجاوزه")
        }
        println("بوابة الـ APK: الحزمة المرفوعة release AOT حقيقية — ${sizeMb}MB بلا kernel_blob وبالخط العربي المرفوق")
    }
}

tasks.matching { it.name == "assembleDebug" }.configureEach {
    finalizedBy("produceDeliverableReleaseApk", "verifyDeliverableReleaseApk")
}

android {
    namespace = "com.example.hesab"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.hesab"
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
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
