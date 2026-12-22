// ── 6.8.0+73: ضمان ملف حلّ المكونات قبل تحميل المكونات ─────────────
// خط CI الجذري يجري pub get من جذر المستودع فيتولد ملف
// .flutter-plugins-dependencies في الجذر حصراً، بينما plugin-loader
// يقرأه من المجلد الأب لمجلد android حصراً (apps/hesab_app). بلا هذا
// الضمان لا تدخل وحدتا mobile_scanner وpermission_handler إلى
// classpath التطبيق فيفشل ترجمة GeneratedPluginRegistrant. الإنفاذ هنا
// في مستوى غرادل حصراً (التوكن بلا صلاحية workflow) — بلا لمس لملفات
// المنصة: إن غاب الملف المحلي ووُجد ملف الجذر نُسخ بعد تحويل مسارات
// المكونات النسبية إلى مطلقة نسبة إلى الجذر.
val pluginsProjectDir = rootProject.projectDir.parentFile // apps/hesab_app
val repoRootDir = pluginsProjectDir.parentFile.parentFile // جذر المستودع — أب مرتين
val localPluginsFile = File(pluginsProjectDir, ".flutter-plugins-dependencies")
val rootPluginsFile = File(repoRootDir, ".flutter-plugins-dependencies")
// تشخيص 6.8.0+73 — أين الملف فعلاً وماذا يحوي قسم android؟
println("بوابة المكونات: settingsDir=${rootProject.projectDir}")
println("بوابة المكونات: pluginsProjectDir=${pluginsProjectDir} existsFile=${localPluginsFile.isFile}")
println("بوابة المكونات: repoRootDir=${repoRootDir} existsFile=${rootPluginsFile.isFile}")
val altRoot = File(rootProject.projectDir, ".flutter-plugins-dependencies")
println("بوابة المكونات: altInsideAndroid existsFile=${altRoot.isFile}")
val rootFileToUse = sequenceOf(rootPluginsFile, localPluginsFile, altRoot)
    .firstOrNull { it.isFile }
if (rootFileToUse != null) {
    val parsedDiag = groovy.json.JsonSlurper().parseText(rootFileToUse.readText()) as Map<*, *>
    val pluginsMap = parsedDiag["plugins"] as? Map<*, *>
    val androidList = pluginsMap?.get("android") as? List<*>
    println("بوابة المكونات: source=${rootFileToUse} androidPlugins=${androidList}")
    // ── الربط المضمون: include مباشر من قائمة الملف الجذري — مستقل
    // ── حصراً عن plugin-loader (الذي قرأته بنفس المسار في تشغيل 144
    // ── دون أن يفعّل المكونات لأسباب خفية) — include عملية معرَّفة
    // ── مرتين بلا أي ضرر، والمسارات مطلقة من ملف الجذر نفسه.
    androidList?.forEach { anyPlugin ->
        val plugin = anyPlugin as? Map<*, *> ?: return@forEach
        val name = plugin["name"] as? String ?: return@forEach
        val path = plugin["path"] as? String ?: return@forEach
        val androidDir = File(path, "android")
        if (androidDir.isDirectory) {
            include(":$name")
            project(":$name").projectDir = androidDir
            println("بوابة المكونات: include(:$name) من ${androidDir}")
        }
    }
    if (!localPluginsFile.isFile && rootFileToUse != localPluginsFile) {
        val raw = rootFileToUse.readText()
        val parsed = groovy.json.JsonSlurper().parseText(raw)
        fun fixPaths(node: Any?): Any? = when (node) {
            is Map<*, *> -> node.entries.associate { (key, value) ->
                if (key == "path" && value is String && !File(value).isAbsolute) {
                    key to File(repoRootDir, value).canonicalPath
                } else {
                    key to fixPaths(value)
                }
            }
            is List<*> -> node.map { fixPaths(it) }
            else -> node
        }
        localPluginsFile.writeText(groovy.json.JsonOutput.toJson(fixPaths(parsed)))
        println("بوابة المكونات: توليد apps/hesab_app/.flutter-plugins-dependencies بمسارات مطلقة")
    }
} else {
    println("بوابة المكونات: لا ملف حلّ مكونات في أي مسار معروف!")
}

pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")
