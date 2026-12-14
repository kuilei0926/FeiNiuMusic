allprojects {
    repositories {
        // 优先使用镜像，降低 CI 访问 Maven Central 时触发 HTTP 429 的概率。
        maven("https://maven.aliyun.com/repository/google")
        maven("https://maven.aliyun.com/repository/public")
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

// image_cropper 9.x 的 Android 模块自身固定使用 compileSdk 33，
// 新版 AndroidX 依赖需要更高的编译 SDK。等待插件自身脚本执行完成后再覆盖，
// 避免插件原有的 android { compileSdkVersion 33 } 配置将其覆盖。
// 这里只提高该插件的 compileSdk 到 API 36，不改变 minSdk 和 targetSdk。
project(":image_cropper") {
    afterEvaluate {
        val androidExtension = extensions.findByName("android")
        val compileSdkSetter = androidExtension?.javaClass?.methods?.firstOrNull {
            it.name == "setCompileSdk" &&
                it.parameterCount == 1 &&
                (it.parameterTypes[0] == Int::class.javaPrimitiveType ||
                    it.parameterTypes[0] == Int::class.javaObjectType)
        } ?: throw GradleException(
            "Unable to configure compileSdk for image_cropper after evaluation"
        )
        compileSdkSetter.invoke(androidExtension, 36)
        logger.lifecycle("Configured :image_cropper compileSdk = 36")
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
