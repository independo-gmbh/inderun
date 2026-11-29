plugins {
    id("com.android.library")
    id("com.vanniktech.maven.publish")
}

android {
    namespace = "app.independo.inderun.providers.onnx"
    // The consumer compileSdk floor, kept below the newest SDK on purpose; see the root build.gradle.kts.
    //noinspection GradleDependency
    compileSdk = 36
    ndkVersion = "27.2.12479018"

    defaultConfig {
        minSdk = 26

        // No native code of our own: this CMake target exists solely to make the NDK's CMake
        // toolchain copy libc++_shared.so into the build output, because
        // ai.djl.android:tokenizer-native's libdjl_tokenizer.so dynamically links it without
        // shipping it. See docs/architecture/onnx-runtime-provider-family.md#android-implementation.
        externalNativeBuild {
            cmake {
                arguments += "-DANDROID_STL=c++_shared"
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }
}

dependencies {
    // `api`, not `implementation` -- these types appear in this module's public
    // signatures, so consumers need them on their compile classpath. See the note
    // in :inderun-core's build file.
    api(project(":inderun-contracts"))
    api(project(":inderun-core"))

    // OnnxSpeechGraphExecutor and OnnxNeuralSpeechRuntime implement and compose this module's
    // SpeechGraphExecutor / NeuralSpeechRuntime types in their public signatures.
    api(project(":inderun-neural-speech"))

    // ONNX Runtime and the tokenizer are reached only through `internal` declarations
    // (LoadedSession, runOnnxSession), and this module publishes no `Flow` of its own.
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.32.0")
    implementation("ai.djl.huggingface:tokenizers:0.40.0")
    implementation("ai.djl.android:tokenizer-native:0.33.0")
    implementation("org.json:json:20260814")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
    testImplementation("androidx.test:core:1.7.0")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
}
