# Modifs Gradle pour une app Android native ou Capacitor

À ajouter **une fois** dans le `build.gradle` du module app. Sans les variables
`CI_*`, rien ne change : les builds locaux continuent comme avant.

## Groovy (`app/build.gradle`)

```groovy
// CI (Cloud Build) : signature et numéro de version fournis par des variables
// d'environnement. Sans elles, les réglages locaux ci-dessous restent utilisés.
def ciEnv = { String key -> (System.getenv(key) ?: '').trim() }

android {
    defaultConfig {
        versionCode ciEnv('CI_VERSION_CODE') ? ciEnv('CI_VERSION_CODE').toInteger() : 1   // ← garder la valeur actuelle
        if (ciEnv('CI_VERSION_NAME')) versionName ciEnv('CI_VERSION_NAME')
        if (ciEnv('CI_VERSION_SUFFIX')) versionNameSuffix ciEnv('CI_VERSION_SUFFIX')
    }
    signingConfigs {
        ci {
            if (ciEnv('CI_KEYSTORE_PATH')) {
                storeFile file(ciEnv('CI_KEYSTORE_PATH'))
                storePassword ciEnv('CI_KEYSTORE_PASSWORD')
                keyAlias ciEnv('CI_KEY_ALIAS')
                keyPassword ciEnv('CI_KEY_PASSWORD')
            }
        }
    }
    buildTypes {
        release {
            if (ciEnv('CI_KEYSTORE_PATH')) signingConfig signingConfigs.ci
        }
    }
}
```

## Kotlin (`app/build.gradle.kts`)

```kotlin
// CI (Cloud Build) : signature et numéro de version fournis par des variables
// d'environnement. Sans elles, les réglages locaux restent utilisés.
fun ciEnv(key: String) = System.getenv(key)?.trim().orEmpty()

android {
    defaultConfig {
        versionCode = ciEnv("CI_VERSION_CODE").toIntOrNull() ?: 1   // ← garder la valeur actuelle
        if (ciEnv("CI_VERSION_NAME").isNotEmpty()) versionName = ciEnv("CI_VERSION_NAME")
        if (ciEnv("CI_VERSION_SUFFIX").isNotEmpty()) versionNameSuffix = ciEnv("CI_VERSION_SUFFIX")
    }
    signingConfigs {
        create("ci") {
            if (ciEnv("CI_KEYSTORE_PATH").isNotEmpty()) {
                storeFile = file(ciEnv("CI_KEYSTORE_PATH"))
                storePassword = ciEnv("CI_KEYSTORE_PASSWORD")
                keyAlias = ciEnv("CI_KEY_ALIAS")
                keyPassword = ciEnv("CI_KEY_PASSWORD")
            }
        }
    }
    buildTypes {
        getByName("release") {
            if (ciEnv("CI_KEYSTORE_PATH").isNotEmpty()) signingConfig = signingConfigs.getByName("ci")
        }
    }
}
```

Expo, React Native et Flutter n'ont rien à modifier : leur `cloudbuild.yaml`
applique `ci/gradle/ci-overrides.gradle` pendant le build seulement.
