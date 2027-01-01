import java.util.concurrent.TimeUnit

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// The Android Gradle Plugin installs `ndkVersion` itself while it configures
// `:app`, so a single unguarded ~700 MB download decides whether the build can
// start at all: one truncated zip fails the build with
// "Error reading Zip content from a SeekableByteChannel" before a single Dart
// file is compiled. Install the pinned toolchain here first, with retries, so a
// flaky mirror costs a retry instead of the build.
fun ensureAndroidToolchain(project: Project) {
    val sdkRoot = sequenceOf(
        System.getenv("ANDROID_HOME"),
        System.getenv("ANDROID_SDK_ROOT"),
    ).filterNotNull().map(::File).firstOrNull { it.isDirectory } ?: return
    val ndkVersion = project.providers.gradleProperty("android.ndk.version")
        .getOrElse("28.2.13676358")
    val packages = listOf("ndk;$ndkVersion", "cmake;3.22.1")
    if (File(sdkRoot, "ndk/$ndkVersion").isDirectory &&
        File(sdkRoot, "cmake/3.22.1").isDirectory
    ) {
        return
    }
    val sdkManager = File(sdkRoot, "cmdline-tools/latest/bin/sdkmanager")
    if (!sdkManager.canExecute()) return

    repeat(3) { attempt ->
        // `providers.exec` cannot run at configuration time, so drive the
        // installer directly and answer its license prompts on stdin.
        val process = ProcessBuilder(
            listOf(
                sdkManager.absolutePath,
                "--sdk_root=${sdkRoot.absolutePath}",
                "--install",
            ) + packages,
        )
            .redirectErrorStream(true)
            .redirectOutput(ProcessBuilder.Redirect.INHERIT)
            .also { it.environment()["ANDROID_SDK_ROOT"] = sdkRoot.absolutePath }
            .start()
        process.outputStream.use { it.write("y\n".repeat(64).toByteArray()) }
        val exitCode = if (process.waitFor(10, TimeUnit.MINUTES)) {
            process.exitValue()
        } else {
            process.destroyForcibly()
            -1
        }
        if (exitCode == 0) return
        project.logger.warn(
            if (attempt < 2) {
                "Installing $packages failed with exit code $exitCode " +
                    "(attempt ${attempt + 1} of 3); retrying"
            } else {
                "Installing $packages failed with exit code $exitCode " +
                    "(attempt ${attempt + 1} of 3)"
            },
        )
        // A truncated download leaves a half-unzipped package behind and
        // sdkmanager then refuses to touch that directory.
        File(sdkRoot, "ndk/$ndkVersion").deleteRecursively()
        File(sdkRoot, ".temp").deleteRecursively()
        if (attempt < 2) Thread.sleep(2_000L * (attempt + 1))
    }
    project.logger.warn(
        "Could not pre-install $packages; the Android plugin will attempt it itself",
    )
}

gradle.beforeProject {
    if (name == "app") ensureAndroidToolchain(this)
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    if (name != "app") {
        afterEvaluate {
            val androidExtension = extensions.findByName("android") ?: return@afterEvaluate
            val compileSdkSetter = androidExtension.javaClass.methods.firstOrNull {
                it.name == "compileSdkVersion" &&
                    it.parameterCount == 1 &&
                    it.parameterTypes[0] == Integer.TYPE
            }
            if (compileSdkSetter != null) {
                compileSdkSetter.invoke(androidExtension, 37)
            } else {
                androidExtension.javaClass.methods.firstOrNull {
                    it.name == "setCompileSdk" &&
                        it.parameterCount == 1 &&
                        (it.parameterTypes[0] == Integer.TYPE || it.parameterTypes[0] == Integer::class.java)
                }?.invoke(androidExtension, 37)
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
