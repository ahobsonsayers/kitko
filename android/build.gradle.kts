import com.flutter.gradle.FlutterExtension

plugins {
    // Not applied here: this only puts the Flutter toolchain's own extension
    // on the classpath so this file can read its compileSdk version.
    id("dev.flutter.flutter-gradle-plugin") apply false
}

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
    project.afterEvaluate {
        val library = project.extensions
            .findByType(com.android.build.gradle.LibraryExtension::class.java)
            ?: return@afterEvaluate
        // webview_cookie_manager_plus pins compileSdk 34, older than the
        // androidx dependencies it needs. Use the Flutter toolchain's own
        // compileSdk so plugin modules follow the toolchain.
        val flutter = rootProject.project(":app").extensions
            .getByType(FlutterExtension::class.java)
        library.compileSdk = flutter.compileSdkVersion
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
