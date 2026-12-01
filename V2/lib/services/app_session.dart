enum UserRole {
  admin,
  teacher,
}

class AppSession {
  static UserRole? role;
  static String userId = '';
  static String userName = '';

  static bool get isLoggedIn => role != null && userId.isNotEmpty;
  static bool get isAdmin => role == UserRole.admin;
  static bool get isTeacher => role == UserRole.teacher;

  static void loginAdmin({
    required String userId,
    required String userName,
  }) {
    role = UserRole.admin;
    AppSession.userId = userId;
    AppSession.userName = userName;
  }

  static void loginTeacher({
    required String userId,
    required String userName,
  }) {
    role = UserRole.teacher;
    AppSession.userId = userId;
    AppSession.userName = userName;
  }

  static void logout() {
    role = null;
    userId = '';
    userName = '';
  }
}
