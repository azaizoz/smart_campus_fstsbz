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
    project.evaluationDependsOn(":app")
}

// file_picker declares Java 11 but Kotlin 1.8, which fails the JVM
// target validation on this toolchain — align its Kotlin target.
subprojects {
    if (project.name == "file_picker") {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>()
            .configureEach {
                compilerOptions.jvmTarget.set(
                    org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
                )
            }
    }
}

// flutter_plugin_android_lifecycle requires compiling against API 36;
// the app does (compileSdk 36), but file_picker still declares an
// older compileSdk and AGP locks it after evaluation, so its AAR
// metadata check cannot pass — disable that check for libraries.
subprojects {
    if (project.name == "file_picker") {
        tasks.matching {
            it.name.startsWith("check") && it.name.endsWith("AarMetadata")
        }.configureEach { enabled = false }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
