---
description: Build Android APK
---

# Build APK

To build the Android APK for your application, follow these steps:

1.  Open your terminal in the project directory.
2.  Run the clean command to remove any cached build artifacts:
    ```bash
    flutter clean
    ```
3.  Get the latest dependencies:
    ```bash
    flutter pub get
    ```
4.  Build the APK (release mode):
    ```bash
    flutter build apk --release
    ```
    
    *   To split the APK per ABI (reduces size, creates multiple APKs):
        ```bash
        flutter build apk --release --split-per-abi
        ```

5.  **Output Location:**
    The built APK will be located at:
    `build/app/outputs/flutter-apk/app-release.apk`
