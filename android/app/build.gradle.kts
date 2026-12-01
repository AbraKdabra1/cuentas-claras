import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Llave fija de firma (CLAUDE.md §9). android/key.properties no se versiona:
// tiene la ruta del .jks y sus contraseñas. Si la firma cambia, actualizar la
// app obliga a desinstalarla y se pierden los datos.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}

android {
    namespace = "mx.abrakdabra.cuentas_claras"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Lo exige flutter_local_notifications (avisos programados).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // No cambiarlo nunca: es la identidad de la app instalada.
        applicationId = "mx.abrakdabra.cuentas_claras"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Sale de `version: x.y.z+N` en pubspec.yaml; súbelo en cada entrega.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Nombre visible (android:label). Debe coincidir con kAppName.
        manifestPlaceholders["appLabel"] = "Cuentas Claras"
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
        // Las compilaciones que no son release usan la llave de depuración, así
        // que llevan su propio applicationId: se instalan junto a la app real
        // sin chocar. Si compartieran el id, `flutter run` desinstalaría la app
        // real (firma distinta) y se perderían sus datos.
        debug {
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appLabel"] = "Cuentas Claras (dev)"
        }
        // "profile" lo crea el plugin de Flutter (copia de debug): es la
        // versión de prueba optimizada que se puede mandar al teléfono.
        getByName("profile") {
            applicationIdSuffix = ".prueba"
            versionNameSuffix = "-prueba"
            manifestPlaceholders["appLabel"] = "Cuentas Claras (prueba)"
        }
    }
}

// Nunca firmar el release con la llave de depuración: mejor fallar con un
// mensaje claro.
gradle.taskGraph.whenReady {
    val buildsRelease = allTasks.any { it.name.contains("Release") }
    if (buildsRelease && !keystorePropertiesFile.exists()) {
        throw GradleException(
            "Falta android/key.properties con la llave de firma. " +
                "Corre tool/crear_llave.ps1 (una sola vez) o copia el " +
                "key.properties de la otra PC. Ver CLAUDE.md §9.",
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // FileProvider para abrir el instalador con el APK descargado (§5i).
    implementation("androidx.core:core:1.13.1")
}
