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
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
