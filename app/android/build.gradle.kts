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
// tflite_flutter 0.12 bundles LiteRT 1.4.0, which fails on our INT8-weight model on Android
// ("Input tensor ... lacks data"). Use the newest 1.x runtime (2.x drops libtensorflowlite_jni.so).
subprojects {
    configurations.all {
        resolutionStrategy.force(
            "com.google.ai.edge.litert:litert:1.4.2",
            "com.google.ai.edge.litert:litert-gpu:1.4.2",
        )
    }
}
// tflite_flutter 0.12 compiles Java for 11 but leaves Kotlin at the default (21), which Gradle
// rejects. Align its Kotlin target with its Java target.
subprojects {
    if (name == "tflite_flutter") {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
