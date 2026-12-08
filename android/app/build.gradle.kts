plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// 版本：versionName 手動改；versionCode 用 Actions 的 run_number（本機建置用 1）
val appVersionName = "1.0.0"
val ciBuildNumber = (System.getenv("BUILD_NUMBER") ?: "1").toInt()

android {
    namespace = "app.calcite3909.fightcard.tv"
    compileSdk = 35

    defaultConfig {
        applicationId = "app.calcite3909.fightcard.tv"
        minSdk = 26
        targetSdk = 35
        versionCode = ciBuildNumber
        versionName = appVersionName
    }

    // 固定簽章：每版簽章相同，才能直接覆蓋安裝、App 內更新。
    // Actions 從 Secrets（TV_KEYSTORE_BASE64／TV_KEYSTORE_PASSWORD）還原 keystore 並設 TV_KEYSTORE_PATH。
    // 沒有 keystore 時退回 debug 簽章（每次建置簽章都不同，只能測試用，Actions 不會發佈）。
    val ksPath = System.getenv("TV_KEYSTORE_PATH")
    val ksFile = ksPath?.let { file(it) }?.takeIf { it.exists() }
    signingConfigs {
        if (ksFile != null) {
            create("sideload") {
                storeFile = ksFile
                storePassword = System.getenv("TV_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("TV_KEY_ALIAS") ?: "fightcard"
                keyPassword = System.getenv("TV_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = if (ksFile != null) signingConfigs.getByName("sideload") else signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
        freeCompilerArgs += listOf("-opt-in=androidx.tv.material3.ExperimentalTvMaterial3Api")
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2025.05.00")
    implementation(composeBom)
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.tv:tv-material:1.0.0")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("io.coil-kt.coil3:coil-compose:3.2.0")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.2.0")
}
