allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val relocatedBuildDirectory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.set(relocatedBuildDirectory)

subprojects {
    project.layout.buildDirectory.set(relocatedBuildDirectory.dir(project.name))
    afterEvaluate {
        val androidExtension = extensions.findByName("android")
        if (androidExtension != null) {
            val compileSdkSetter = androidExtension.javaClass.methods.firstOrNull { method ->
                (method.name == "setCompileSdkVersion" || method.name == "setCompileSdk") &&
                    method.parameterCount == 1 &&
                    method.parameterTypes[0].name in setOf("int", "java.lang.Integer")
            } ?: throw GradleException("Could not configure compileSdk for $path")
            compileSdkSetter.invoke(androidExtension, 36)
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
