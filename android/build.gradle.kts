allprojects {
    repositories {
        // Espejos de Aliyun (Google Maven y Maven Central) solo en el PC:
        // dl.google.com bloquea las descargas desde Cuba. En GitHub Actions
        // (CI=true) se usan los oficiales: si Aliyun falla (502), Gradle lo
        // desactiva y la compilación se cae sin probar los demás.
        if (System.getenv("CI") != "true") {
            maven { url = uri("https://maven.aliyun.com/repository/google") }
            maven { url = uri("https://maven.aliyun.com/repository/public") }
        }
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
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
