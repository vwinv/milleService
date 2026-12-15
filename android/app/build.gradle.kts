import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// DataStore 1.2.0 (via shared_preferences) livre libdatastore_shared_counter.so
// compilée pour des pages de 4 Ko. 1.2.1 aligne cette bibliothèque sur 16 Ko.
configurations.configureEach {
    // Navigation SDK embarque déjà Maps SDK. Exclure sa copie transitive évite
    // les classes dupliquées lorsque les cartes historiques restent actives.
    exclude(group = "com.google.android.gms", module = "play-services-maps")
    resolutionStrategy.eachDependency {
        if (requested.group == "androidx.datastore") {
            useVersion("1.2.1")
            because("Align libdatastore_shared_counter.so on 16 KB pages")
        }
    }
}

dependencies {
  // Import the Firebase BoM
  implementation(platform("com.google.firebase:firebase-bom:34.11.0"))
  implementation("androidx.multidex:multidex:2.0.1")
  coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")


  // TODO: Add the dependencies for Firebase products you want to use
  // When using the BoM, don't specify versions in Firebase dependencies
  implementation("com.google.firebase:firebase-analytics")


  // Add the dependencies for any other desired Firebase products
  // https://firebase.google.com/docs/android/setup#available-libraries
}

// Load keystore properties from android/key.properties (if it exists)
val keystoreProperties = Properties().apply {
    val keystoreFile = rootProject.file("key.properties")
    if (keystoreFile.exists()) {
      load(keystoreFile.inputStream())
    }
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        load(localPropertiesFile.inputStream())
    }
}

val googleMapsApiKey = (
    localProperties.getProperty("google.maps.api.key")
        ?: System.getenv("GOOGLE_MAPS_API_KEY")
        ?: ""
).trim()

android {
    namespace = "com.mille.services"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.mille.services"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Requis par google_navigation_flutter / Navigation SDK.
        // Ne pas descendre sous 24 : Navigation / Maps casseraient.
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        // Couvre arm64, armeabi-v7a et x86_64 (émulateurs).
        ndk {
            abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86_64")
        }
        manifestPlaceholders["GOOGLE_MAPS_API_KEY"] = googleMapsApiKey
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

flutter {
    source = "../.."
}
