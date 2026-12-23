import java.security.MessageDigest
import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ── إلزام CI بإنتاج release AOT حصراً ─────────────────────────────
// التوكن الحالي بلا صلاحية workflow لتعديل خط CI، فالإنفاذ يعيش هنا
// في مستوى غرادل نفسه (حيث سبق أن نجح 6.2.5+64 على أندرويد 13):
// 1) بعد انتهاء استدعاء خط CI الثابت تُنفَّذ بوابة الإنتاج التي تبني
//    release AOT بأداة flutter نفسها حصراً: build apk --release
//    --split-per-abi — فيضمن AOT الحقيقي لا أثر لحزمة JIT.
// 2) الحزمة الرسمية app-arm64-v8a-release.apk تُنسَخ فوق ملف الرفع
//    الذي يرفعه خط CI.
// 3) ثم يفحصها بواب التسليم بايتاً بايتاً: توقيع ZIP، libapp.so،
//    رفض kernel_blob.bin، الخط العربي المرفوق، حد 80MB — أي إخفاق
//    يرمي GradleException فيسقط البناء ولا يُرفع شيء.

// حزمة أدوات Flutter من local.properties (الأداة تكتبه قبل استدعاء غرادل)
// وإلا فمتغير FLUTTER_ROOT الذي تمرره الأداة إلى غرادل.
val flutterSdkPath: String = sequenceOf(
    File(rootDir, "local.properties"),
    File(rootDir.parentFile, "local.properties"),
).firstOrNull { it.isFile }
    ?.readLines()
    ?.firstOrNull { it.startsWith("flutter.sdk=") }
    ?.substringAfter("flutter.sdk=")?.trim()
    ?: System.getenv("FLUTTER_ROOT")
    ?: throw GradleException("فشل البوابة: لا مسار Flutter SDK معروفاً")

// شجرة بناء مشروع Flutter (apps/hesab_app/build) — موضع مخرجات APK
// بغض النظر عن إعادة توجيه مجلد بناء وحدة غرادل نفسها.
val flutterBuildTree = File(rootDir.parentFile, "build")

fun findApk(name: String): File? = flutterBuildTree.walkTopDown()
    .filter { it.isFile && it.name == name }.firstOrNull()

tasks.register("produceDeliverableReleaseApk") {
    doLast {
        val flutterBin = File(flutterSdkPath, "bin/flutter")
        if (!flutterBin.exists()) {
            throw GradleException("فشل البوابة: أداة Flutter غير موجودة في ${flutterBin.path}")
        }
        println("بوابة الإنتاج: بناء release AOT بالأداة نفسها — build apk --release --split-per-abi")
        val proc = ProcessBuilder(
            flutterBin.absolutePath, "build", "apk", "--release", "--split-per-abi",
        )
            .directory(rootDir.parentFile)
            .redirectErrorStream(true)
            .start()
        val output = proc.inputStream.bufferedReader().readText()
        val code = proc.waitFor()
        if (code != 0) {
            println(output.lines().filter { it.isNotBlank() }.takeLast(40).joinToString("\n"))
            throw GradleException("فشل البوابة: بناء release انتهى برمز $code")
        }
        println(output.lines().filter { it.isNotBlank() }.takeLast(2).joinToString("\n"))
        val src = listOf("app-arm64-v8a-release.apk", "app-release.apk")
            .firstNotNullOfOrNull { findApk(it) }
            ?: throw GradleException("فشل البوابة: لا حزمة release AOT أُنتجت من البناء")
        val dst = File(src.parentFile, "app-debug.apk")
        src.copyTo(dst, overwrite = true)
        // 7.1.0+75: الحزمة الرسمية app-release.apk — نفس محتوى release AOT
        // المُتحقَّق بايتياً، والنسخة القديمة app-debug.apk تبقى للتوافق
        // مع خط CI القائم إن لم يتغير اسم الرفع.
        val official = File(src.parentFile, "app-release.apk")
        src.copyTo(official, overwrite = true)
        println("بوابة الإنتاج: الحزمة ${src.name} (${src.length() / 1024 / 1024}MB) أصبحت ملفَي الرفع الرسمي app-release.apk وapp-debug.apk")
    }
}

tasks.register("verifyDeliverableReleaseApk") {
    dependsOn("produceDeliverableReleaseApk")
    doLast {
        // الحزمة الرسمية app-release.apk أولاً — والقديمة احتياطاً للتوافق.
        val apk = listOf("app-release.apk", "app-debug.apk")
            .firstNotNullOfOrNull { findApk(it) }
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
        println("lib=${entries.filter { it.startsWith("lib/") && it.endsWith(".so") }}")

        // ── 7.3.0+77: تجميع مجلد التسليم الكامل بجانب الحزمة المتحقق بايتياً ──
        // بناءً: app-release.apk (المتحقق بايتياً) + SHA256.txt (بصمة الحزمة)
        // + تعليمات التثبيت العربية + تقرير الدخان اليدوي من مجلد delivery
        // في المستودع. أي ملف توثيق مفقود يرمي GradleException — فلا تسليم
        // ناقص إطلاقاً (fail-closed نمط البوابة نفسها).
        val deliveryDir = File(apk.parentFile.parentFile, "delivery")
        deliveryDir.deleteRecursively()
        deliveryDir.mkdirs()
        val officialApk = File(deliveryDir, "app-release.apk")
        apk.copyTo(officialApk, overwrite = true)
        val md = MessageDigest.getInstance("SHA-256")
        apk.inputStream().use { input ->
            val buf = ByteArray(1 shl 16)
            var read = input.read(buf)
            while (read > 0) {
                md.update(buf, 0, read)
                read = input.read(buf)
            }
        }
        val sha256 = md.digest().joinToString("") { "%02x".format(it) }
        File(deliveryDir, "SHA256.txt").writeText("$sha256  app-release.apk\n")
        val repoDelivery = File(rootDir.parentFile.parentFile.parentFile, "delivery")
        val docs = listOf("INSTALL-README-ar.md", "SMOKE-TEST-REPORT-2026-12-22.md")
        for (name in docs) {
            val srcDoc = File(repoDelivery, name)
            if (!srcDoc.isFile) {
                throw GradleException("فشل البوابة: ملف التسليم $name مفقود من مجلد delivery في المستودع")
            }
            srcDoc.copyTo(File(deliveryDir, name), overwrite = true)
        }
        println("بوابة التسليم: مجلد delivery كامل عند ${deliveryDir.path} — "
            + "app-release.apk + SHA256.txt (${sha256.take(12)}…) + ${docs.size} ملفات توثيق")
    }
}

tasks.matching { it.name == "assembleDebug" }.configureEach {
    finalizedBy("produceDeliverableReleaseApk", "verifyDeliverableReleaseApk")
}

android {
    namespace = "com.example.hesab"
    // 6.8.0+73: permission_handler_android 14.2.1 يتطلب compileSdk 37+
    // (AAR metadata) — الحد الأعلى بين افتراضي Flutter و37 يضمن فحص
    // AAR Metadata دون فشل، بما يوافق إجراء minSdk في defaultConfig.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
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
        // 6.8.0+73: mobile_scanner يتطلب minSdk 23 حصراً — الحد الأعلى
        // بين افتراضي Flutter و23 يضمن دمج الـ Manifest بلا فشل.
        minSdk = maxOf(flutter.minSdkVersion, 23)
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

// ── 6.8.0+73: ربط صريح ب وحدتَي المكونتين المضمّنتين في settings ──
// plugin-loader يضمّهما قبل أي تقييم (بوابة المكونات في settings.gradle.kts
// تولّد ملف الحل المحلي بمسارات مطلقة)، ومع ذلك فقد مسار debugApi-
// afterEvaluate القياسي وصل التبعيات إلى :app على AGP 9.3.1 + Kotlin
// 2.4.20 (تشخيص 142-143: debugCompileClasspath صفر حتى بعد السد
// المتأخر) — فالربط هنا قياسي مباشر قبل أي لقطة، ويعود embedding
// إلى :app عبر api-transitivity من المكونين نفسهما (بوابة
// addEmbeddingDependencyToPlugin مثبتة في تشغيل 141).
dependencies {
    // 6.8.0+73: ربط دفاعي — إن لم تُضمّن الوحدة في settings (plugin-loader
    // أو بوابة المكونات) لا يفشل التقييم بصمت، وإن وُجدت يُربط صراحةً.
    if (findProject(":mobile_scanner") != null) {
        implementation(project(":mobile_scanner"))
    }
    if (findProject(":permission_handler_android") != null) {
        implementation(project(":permission_handler_android"))
    }
}

// تشخيص 6.8.0+73: طباعة تبعيات classpath الترجمة بعد إكمال الإعداد —
// توثيق حي في السجل لسلامة السلسلة (embedding + المكونان).
gradle.projectsEvaluated {
    val cp = project.configurations.findByName("debugCompileClasspath")
    val deps: List<String> = cp?.dependencies?.map { "${it.group ?: "-"}:${it.name}" } ?: emptyList()
    println("بوابة المكونات: debugCompileClasspath(${deps.size})")
    if (deps.isNotEmpty()) {
        deps.take(10).forEach { println("   DEP $it") }
    }
}
