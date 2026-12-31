import com.android.build.api.instrumentation.AsmClassVisitorFactory
import com.android.build.api.instrumentation.ClassContext
import com.android.build.api.instrumentation.ClassData
import com.android.build.api.instrumentation.InstrumentationParameters
import com.android.build.api.instrumentation.InstrumentationScope
import org.jetbrains.kotlin.konan.properties.Properties
import org.objectweb.asm.ClassVisitor
import org.objectweb.asm.MethodVisitor
import org.objectweb.asm.Opcodes
import org.objectweb.asm.Type
import java.io.FileInputStream
import java.util.zip.ZipFile
import java.util.zip.ZipInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("org.jetbrains.kotlin.plugin.compose")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile: File = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "cc.narumi.chaldea"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        viewBinding = true
        resValues = true
    }

    packaging {
        jniLibs.useLegacyPackaging = true
    }

    flavorDimensions += "app"
    productFlavors {
        create("github") {
            dimension = "app"
            isDefault = true
        }
        create("play") {
            dimension = "app"
        }
        create("fdroid") {
            dimension = "app"
            applicationIdSuffix = ".fdroid"
        }
    }

    defaultConfig {
        applicationId = "cc.narumi.chaldea"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Split APK builds add an ABI offset to the pubspec version code.
        // Pass -P force-version-code-ignoring-abi=true to retain the exact value.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true

        resValue("string", "app_name", "Chaldea")
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            register("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        all {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
        release {
            ndk {
                debugSymbolLevel = "FULL"
            }
            // Pangle SDK compat: disable new resource shrinker to avoid
            // ShrinkProtoResourcesAction ParseError (AGP 8.0+ replacement for
            // the removed android.enableNewResourceShrinker=false gradle.properties flag)
            isShrinkResources = false

            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        // create("profile") {
        //     applicationIdSuffix = ".profile"
        //     resValue("string", "app_name", "Chaldea Profile")
        // }
        debug {
            applicationIdSuffix = ".debug"
            resValue("string", "app_name", "Chaldea Debug")
        }
    }
    lint {
        checkReleaseBuilds = false
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

afterEvaluate {
    // Fix command without flavor
    listOf("debug", "release", "profile").forEach { buildType ->
        val taskName = "assemble${buildType.replaceFirstChar { it.uppercase() }}"

        tasks.matching { it.name == taskName }.configureEach {
            doLast {
                // default flavor (github) APK path
                val sourceApk = layout.buildDirectory
                    .file("outputs/apk/github/$buildType/app-github-$buildType.apk")
                    .get().asFile

                if (sourceApk.exists()) {
                    // copy to Flutter CLI required path
                    val targetDir = layout.buildDirectory
                        .dir("outputs/flutter-apk")
                        .get().asFile
                    targetDir.mkdirs()

                    sourceApk.copyTo(
                        target = File(targetDir, "app-$buildType.apk"),
                        overwrite = true
                    )
                    println("✅ Copied app-github-$buildType.apk → app-$buildType.apk")
                }
            }
        }
    }
}

flutter {
    source = "../.."
}

// VIBRATE is app-wide. Remove only the SDK's calls, including cancel() which
// could otherwise stop a vibration started by Chaldea.
abstract class GroMoreVibrationFilter : AsmClassVisitorFactory<GroMoreVibrationFilter.Parameters> {
    interface Parameters : InstrumentationParameters {
        @get:Input val sdkClasses: SetProperty<String>
    }

    override fun isInstrumentable(classData: ClassData) =
        classData.className in parameters.get().sdkClasses.get()

    override fun createClassVisitor(classContext: ClassContext, nextClassVisitor: ClassVisitor): ClassVisitor =
        object : ClassVisitor(instrumentationContext.apiVersion.get(), nextClassVisitor) {
            override fun visitMethod(
                access: Int, name: String, descriptor: String, signature: String?, exceptions: Array<out String>?
            ): MethodVisitor {
                val next = super.visitMethod(access, name, descriptor, signature, exceptions)
                return object : MethodVisitor(api, next) {
                    override fun visitMethodInsn(
                        opcode: Int, owner: String, name: String, descriptor: String, isInterface: Boolean
                    ) {
                        if (opcode == Opcodes.INVOKEVIRTUAL && owner == "android/os/Vibrator" &&
                            (name == "vibrate" || name == "cancel") && descriptor.endsWith(")V")
                        ) {
                            // Consume arguments and receiver just as the void call would.
                            for (argument in Type.getArgumentTypes(descriptor).reversed()) {
                                visitInsn(if (argument.size == 2) Opcodes.POP2 else Opcodes.POP)
                            }
                            visitInsn(Opcodes.POP)
                            return
                        }
                        super.visitMethodInsn(opcode, owner, name, descriptor, isInterface)
                    }
                }
            }
        }

    companion object {
        // SDK class names are obfuscated and can change on each upgrade.
        fun vibratorClasses(sdk: File): Set<String> = buildSet {
            ZipFile(sdk).use { aar ->
                ZipInputStream(aar.getInputStream(aar.getEntry("classes.jar"))).use { jar ->
                    while (true) {
                        val entry = jar.nextEntry ?: break
                        if (entry.name.endsWith(".class") &&
                            jar.readBytes().toString(Charsets.ISO_8859_1).contains("android/os/Vibrator")
                        ) {
                            add(entry.name.removeSuffix(".class").replace('/', '.'))
                        }
                    }
                }
            }
        }
    }
}

rootProject.findProject(":unionad_android")?.let { unionad ->
    // Flutter Unionad supplies this AAR at runtime; use the same artifact for compilation.
    val sdk = unionad.fileTree("libs") { include("open_ad_sdk_*.aar") }.singleFile
    dependencies.compileOnly(mapOf("name" to sdk.nameWithoutExtension, "ext" to "aar"))
    val sdkClasses = GroMoreVibrationFilter.vibratorClasses(sdk)
    androidComponents.onVariants { variant ->
        variant.instrumentation.transformClassesWith(GroMoreVibrationFilter::class.java, InstrumentationScope.ALL) {
            it.sdkClasses.set(sdkClasses)
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.glance:glance-appwidget:1.1.1")
    // OkHttp: required by Pangle/GroMore SDK for network requests
    // (see official docs: https://www.csjplatform.com/supportcenter/28659)
    implementation("com.squareup.okhttp3:okhttp:3.12.1")
    // JVM unit tests: real org.json replaces the android.jar stubs for
    // XapkCore manifest parsing tests
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
