# Installation & Access Guide
## Smart Lab Management & Continuous Evaluation System

**Developed by:** Team Arise  
**Institution:** Thapar Institute of Engineering and Technology  
**Technology Stack:** Flutter, Dart, Firebase, Cloud Firestore, Excel

---

# 1. Introduction

The Smart Lab Management & Continuous Evaluation System is a centralized Flutter application designed to simplify laboratory administration and academic record management.

The application is deployed online using Firebase Hosting. Users can access it directly through a web browser without installing any additional development software.

Additionally, developers can download the source code from GitHub and run the application locally using the Flutter development environment.

This guide explains both online access and local installation procedures.

# 2. System Requirements

## 2.1 Online Access Requirements

To access the deployed application, users need:

- A computer, laptop, tablet, or supported smartphone.
- A modern web browser.
- An active internet connection.
- Authorized teacher login credentials.

No Flutter SDK, Dart SDK, or development environment is required for normal online usage.

## 2.2 Local Development Requirements

For running the application locally, developers need:

| Software | Purpose |
|---|---|
| Flutter SDK | Application development framework |
| Dart SDK | Programming language |
| Android Studio / VS Code | Development environment |
| Git | Source code management |
| Google Chrome | Running the web application |
| Firebase Account | Backend and database configuration |

A stable internet connection is recommended for downloading dependencies and accessing Firebase services.

# 3. Method 1: Online Access (No Installation Required)

The application is deployed using Firebase Hosting and can be accessed directly through the internet.

## Step 1: Open the Application

Visit the deployment link:

**https://software-9c1b8.web.app/**

Open the URL in a supported web browser.

## Step 2: Login

1. Wait for the application to load.
2. Navigate to the login screen.
3. Enter your registered email address.
4. Enter your password.
5. Submit the login form.
6. After successful authentication, the teacher dashboard will appear.

Use authorized teacher credentials to access the application.

## Step 3: Access Application Modules

The teacher dashboard provides access to the available modules:

- Student Management
- Team and Group Management
- Laboratory Activity Management
- Attendance Management
- Continuous Evaluation
- Reports

## Step 4: Use the Application

Teachers can perform the supported operations through the application interface, including:

- Managing student records.
- Organizing teams and groups.
- Maintaining laboratory activities.
- Recording student attendance.
- Entering marks and evaluation feedback.
- Viewing student and team reports.
- Importing student information using Excel, where supported.

## 3.1 Online Access Advantages

- No software installation required.
- No need to download the source code.
- Accessible through a web browser.
- Centralized data storage through Firebase.
- Application updates can be deployed centrally.

**Important:** Online usage requires internet connectivity because the deployed application and its Firebase services are accessed over the network.

# 4. Method 2: Offline / Local Installation

Developers can download the source code from GitHub and run the application on their local machine.

This method is useful for development, debugging, testing, and modifying the application.

## 4.1 Download the Source Code

The project repository is available at:

https://github.com/mgupta3be24-cpu/Team-Arise-GitHub

### Option A: Clone Using Git

Open a terminal and execute:

```bash
git clone https://github.com/mgupta3be24-cpu/Team-Arise-GitHub.git
```

Navigate to the repository:

```bash
cd Team-Arise-GitHub
```

Navigate to the Flutter project directory:

```bash
cd Code
```

### Option B: Download ZIP

1. Open the GitHub repository.
2. Select the Code button.
3. Select Download ZIP.
4. Extract the downloaded archive.
5. Open the extracted project folder.
6. Navigate to the Code directory.

## 4.2 Install Flutter

1. Visit the official Flutter installation page:

   https://docs.flutter.dev/get-started/install

2. Download the Flutter SDK for your operating system.
3. Extract the SDK.
4. Add the Flutter `bin` directory to the system PATH.
5. Open a terminal and execute:

```bash
flutter doctor
```

Resolve the required setup issues reported by Flutter Doctor.

## 4.3 Install the Development Environment

Install either:

- Android Studio: https://developer.android.com/studio
- Visual Studio Code: https://code.visualstudio.com/

For Visual Studio Code or Android Studio, install the Flutter and Dart extensions or plugins.

## 4.4 Install Project Dependencies

Open a terminal inside the Flutter project directory containing `pubspec.yaml`.

Execute:

```bash
flutter pub get
```

This downloads the dependencies specified in the project configuration.

## 4.5 Configure Firebase

The application uses Firebase Authentication and Cloud Firestore.

To run the application with its backend:

1. Obtain access to the Firebase project configuration.
2. Verify that the existing Firebase configuration files are present.
3. If using a separate Firebase project, register the application with that project.
4. Configure Firebase Authentication.
5. Enable and configure Cloud Firestore.
6. Apply the required Firestore security rules.
7. Ensure that the application initializes Firebase correctly.

For additional information, refer to:

https://firebase.google.com/docs/flutter/setup

**Important:** The original Firebase project configuration and authorized access may be required. Downloading the source code alone does not guarantee access to the original backend.

## 4.6 Run the Application Locally

### Run on Google Chrome

Execute:

```bash
flutter run -d chrome
```

### Run on Android

1. Connect an Android device with USB debugging enabled or start an emulator.
2. Check available devices:

```bash
flutter devices
```

3. Execute:

```bash
flutter run
```

The application will launch on the selected device.

## 4.7 Build the Web Application

To generate a production web build, execute:

```bash
flutter build web
```

The generated files will be available in:

```text
build/web/
```

These files can be deployed to a suitable web hosting service after the necessary configuration.

# 5. Understanding Offline Functionality

There is an important distinction between running the application locally and using it without internet connectivity.

**Local execution does not automatically mean offline functionality.**

The application uses Firebase Authentication and Cloud Firestore, which generally require internet connectivity for authentication and cloud database operations.

Therefore:

- The Flutter application can be launched locally.
- The user interface may load locally.
- Firebase login and cloud database operations require connectivity.
- Data synchronization and cloud-based reports require access to Firebase.

Cloud Firestore provides offline persistence in supported configurations, but its availability and behaviour depend on the platform, SDK configuration, and application implementation.

Offline access to cached records should not be assumed unless it has been implemented and tested.

# 6. Useful Development Commands

| Command | Purpose |
|---|---|
| `flutter doctor` | Check Flutter environment |
| `flutter --version` | Display Flutter version |
| `flutter pub get` | Install project dependencies |
| `flutter devices` | List available devices |
| `flutter run` | Run the application |
| `flutter run -d chrome` | Run on Chrome |
| `flutter clean` | Clear generated build files |
| `flutter build web` | Generate web production build |

# 7. Troubleshooting

| Problem | Possible Solution |
|---|---|
| Application does not load online | Check internet connectivity and reload the page. |
| Login unsuccessful | Verify credentials and Firebase Authentication configuration. |
| Flutter command not recognized | Check Flutter SDK installation and PATH settings. |
| Dependencies fail to install | Run `flutter pub get` again after checking internet connectivity. |
| Firebase initialization fails | Verify Firebase configuration files and initialization. |
| Firestore permission denied | Check database security rules and user authorization. |
| Android device not detected | Enable USB debugging or start an emulator. |
| Chrome not detected | Install Chrome and verify Flutter web support. |
| Application fails to build | Run `flutter clean` followed by `flutter pub get`. |
| Student records are not displayed | Check database connectivity and available records. |

# 8. Application Resources

### Live Deployment

https://software-9c1b8.web.app/

### GitHub Repository

https://github.com/mgupta3be24-cpu/Team-Arise-GitHub

### Project Documentation

https://github.com/mgupta3be24-cpu/Team-Arise-GitHub/tree/main/Docs

### Firebase Flutter Setup

https://firebase.google.com/docs/flutter/setup

### Flutter Installation

https://docs.flutter.dev/get-started/install

# 9. Conclusion

The Smart Lab Management & Continuous Evaluation System supports two methods of access.

**Online Access:** Users can directly access the deployed application through a web browser without installing any additional software.

**Local Installation:** Developers can download the source code, configure Flutter and Firebase, install dependencies, and execute the application locally.

Although the application can be launched locally, cloud-dependent features such as authentication and Firestore operations require internet connectivity unless additional offline functionality has been implemented.

This guide provides the necessary information for users, teachers, evaluators, and developers to access and work with the system.
