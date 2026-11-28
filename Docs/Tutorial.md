# Tutorial – Smart Lab Management & Continuous Evaluation System

**Project:** Smart Lab Management & Continuous Evaluation System  
**Team:** Team Arise  
**Institution:** Thapar Institute of Engineering and Technology

## 1. Introduction

This tutorial explains how to get started with the Smart Lab Management & Continuous Evaluation System. The application provides teachers with a centralized platform to manage students, teams, groups, laboratory activities, attendance, evaluation, and reports.

## 2. Technology Requirements

The project uses the following technologies:

- Flutter – Application development framework.
- Dart – Programming language.
- Firebase Authentication – Teacher authentication.
- Cloud Firestore – Cloud database.
- Excel – Student data import.
- Firebase Hosting – Web application deployment.

For development, install:

- Flutter SDK
- Dart SDK (included with Flutter)
- Android Studio or Visual Studio Code
- Git
- A web browser or Android emulator

## 3. Accessing the Application

The deployed application can be accessed here:

https://software-9c1b8.web.app/

Open the application in a supported web browser.

## 4. Getting Started

### Step 1: Login

1. Open the application.
2. Navigate to the login screen.
3. Enter your registered email address.
4. Enter your password.
5. Submit the login form.
6. After successful authentication, access the teacher dashboard.

### Step 2: Explore the Dashboard

The dashboard provides access to the major application modules:

- Student Management
- Team and Group Management
- Laboratory Activities
- Attendance Management
- Continuous Evaluation
- Reports

### Step 3: Manage Students

1. Open the student management section.
2. View the available student records.
3. Add a new student when required.
4. Update existing student information.
5. Use the Excel import functionality to import student records when supported by the application.

### Step 4: Manage Teams and Groups

1. Open the team and group management section.
2. Create or view groups.
3. Create teams within the appropriate groups.
4. Assign students to their respective teams.
5. Maintain the student-team-group relationships.

### Step 5: Manage Laboratory Activities

1. Navigate to the laboratory activity section.
2. View existing activities.
3. Add a new laboratory activity.
4. Update or remove activities when necessary.
5. Use the activities for attendance and evaluation workflows.

### Step 6: Mark Attendance

1. Open Attendance Management.
2. Select the appropriate laboratory activity.
3. View the associated student list.
4. Mark each student as Present or Absent.
5. Save the attendance records.

### Step 7: Perform Continuous Evaluation

1. Open the evaluation section.
2. Select the relevant student or team.
3. Select the laboratory activity.
4. Enter marks.
5. Add evaluation feedback.
6. Save the evaluation information.

### Step 8: View Reports

1. Navigate to the reports section.
2. Select the required student or team.
3. View available academic information.
4. Review attendance and evaluation details.
5. Generate or access the available report.

## 5. Development Setup

To run the source code locally:

1. Clone the project repository:

   `git clone https://github.com/mgupta3be24-cpu/Team-Arise-GitHub.git`

2. Navigate to the project code directory:

   `cd Team-Arise-GitHub/Code`

3. Install dependencies:

   `flutter pub get`

4. Configure the Firebase project using the project's existing Firebase configuration.

5. Run the application:

   `flutter run`

For web execution, use:

`flutter run -d chrome`

## 6. Troubleshooting

| Problem | Suggested Action |
|---|---|
| Login unsuccessful | Verify credentials and authentication configuration. |
| Student data not loading | Check the internet connection and Firestore configuration. |
| Excel import unsuccessful | Verify the file format and data structure. |
| Attendance not saving | Check database connectivity and permissions. |
| Reports unavailable | Verify that the required student and evaluation records exist. |
| Application fails to launch | Run `flutter pub get` and check Flutter configuration. |

## 7. Conclusion

This tutorial provides an introduction to the Smart Lab Management & Continuous Evaluation System, covering application access, its major modules, and local development setup.
