
# Flutter Setup and Project Installation Guide

This guide explains how to install Flutter, configure it in VS Code, clone the GitHub repository, and run the application.

## 1. Installing Flutter and Configuring VS Code

### Step 1: Download Flutter

1. Visit the [official Flutter installation guide](https://docs.flutter.dev/install/manual).
2. Download and extract the Flutter SDK to your preferred location.
3. Make note of the folder where you extracted the SDK.

### Step 2: Install the Flutter Extension in VS Code

1. Open **Visual Studio Code**.
2. Navigate to the **Extensions** tab.
3. Search for **Flutter**.
4. Install the extension published by **Dart Code**.

### Step 3: Configure the Flutter SDK Path

1. Open the VS Code Command Palette by pressing `Ctrl + Shift + P`.
2. Search for and select **Flutter: Change SDK**.
3. Navigate to and select the folder containing your downloaded Flutter SDK.

Flutter is now configured in VS Code.

## 2. Cloning the GitHub Repository

### Step 1: Clone the Repository

1. Open the integrated terminal in VS Code.
2. Run the following command:

   ```bash
   git clone https://github.com/RMExplorer/rme-flutter.git
   ```

### Step 2: Navigate to the Project Folder

Navigate to the `flutter_rme` project directory by running:

```bash
cd rme-flutter/flutter_rme
```

### Step 3: Install Project Dependencies

Run the following command to download and install the dependencies required by the project:

```bash
flutter pub get
```

Wait for the process to complete before proceeding.

## 3. Running the Application

### Option 1: Run the Application in Microsoft Edge

To launch the application in Microsoft Edge, run:

```bash
flutter run -d edge --web-browser-flag "--disable-web-security"
```

**Note:** The --disable-web-security flag is required to bypass CORS restrictions when making API requests to the NRC Digital Repository.

### Option 2: Run the Application on Another Browser or Device

To see which browsers and devices are currently available, run:

```bash
flutter devices
```

Flutter will display a list of available devices.

To launch the application on a different browser or device:

1. Find the desired device in the list.
2. Note its device identifier.
3. Replace `edge` in the run command with the desired device identifier.

For example:

```bash
flutter run -d <device_id>
```
