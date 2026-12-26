allprojects {
    repositories {
        google()
        mavenCentral()
    }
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
