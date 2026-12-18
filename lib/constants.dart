import 'package:flutter/material.dart';

class AppColors {
  static Color primary = Colors.red.shade500;
  static Color secondary = Colors.red.shade500;

  static const Color primaryDark = Color(0xFF8E0000);
  static const Color primaryLight = Color(0xFFFFEBEE);
  static const Color text = Color(0xFF2B1B1B);
  static const Color subtext = Color(0xFF8A7474);

  static const Color grey = Color(0xFFAAAEB2);
  static const Color background = Color(0xFFF8F9FA);
  static const Color textblack = Color(0xFF212529);
  static const Color textwhite = Color.fromARGB(255, 255, 255, 255);
  static const Color error = Color(0xFFDC3545);
  static const Color success = Color(0xFF28A745);
  static const Color yellow = Color(0xFFCCAB21);

  static const red = Color(0xFFC62828);
  static const redDeep = Color(0xFF8E0000);
  static const redSoft = Color(0xFFFFEBEE);
  static const ink = Color(0xFF1C1B1F);
  static const muted = Color(0xFF6B7280);
  static const line = Color(0xFFE6E8EC);
  static const canvas = Color(0xFFF5F6F8);
}

class AppColors2 {
  static Color primary = Colors.red.shade500;
  static Color secondary = Colors.red.shade500;

  static const Color grey = Color.fromARGB(255, 255, 255, 255);
  static const Color background = Color(0xFFF8F9FA);
  static const Color textblack = Color.fromARGB(255, 255, 255, 255);
  static const Color textwhite = Color.fromARGB(255, 255, 255, 255);
  static const Color error = Color(0xFFDC3545);
  static const Color success = Color(0xFF28A745);
  static const Color yellow = Color(0xFFCCAB21);
}

class AppAssets {
  static const String logo = 'assets/images/logo.png';
  static const String cjmlogo = 'assets/playstore.png';
}

class ApiRoutes {
  // Base URLsaab build bana yrr

  static const String baseUrl = "https://softcjm.cjmambala.co.in/api";
  static const String baseUrlNewUser = "https://cjmambala.co.in/api";
  static const String baseUrlAlumniUser = "https://cjmambala.co.in/api";
  static const String baseExamUrl = "https://exam.cjmambala.co.in/api/";

  // Download URLs
  static const String downloadUrl = "https://softcjm.cjmambala.co.in/";
  static const String newUserdownloadUrl = "https://cjmambala.co.in/api/fees/";

  // New Admission Api
  static const String loginNewUser = "$baseUrlNewUser/login";
  static const String loginstudentNewUser = "$baseUrlNewUser/loginstudent";
  static const String getProfileNewUser = "$baseUrlNewUser/student-get";
  static const String msgMarkSeenNewUser = "$baseUrlNewUser/mark-seen";
  static const String orderCreateNewUser = "$baseUrlNewUser/initiatepayment";
  static const String payFeesNewUser = "$baseUrlNewUser/payfees";
  static const String admissionDownload = "$baseUrlNewUser/profile/";

  // Alumni Api
  static const String loginAlumniUser = "$baseUrlAlumniUser/alumni/login";
  static const String getProfileAlumniUser = "$baseUrlAlumniUser/alumni/profile";
  static const String alumniMessageSend = "$baseUrlAlumniUser/alumni/message/send";
  static const String getAlumniMessage = "$baseUrlAlumniUser/alumni/messages";
  static const String getAlumniCount = "$baseUrlAlumniUser/alumni/dashboard";
  static const String getAlumniNotice = "$baseUrlAlumniUser/notices";
  static const String getAlumniInbox = "$baseUrlAlumniUser/alumni/inbox";

  // Common Api
  static const String getBanner = "$baseUrl/banner";
  static const String getBirthdays = "$baseUrl/birthdays";
  static const String appReport = "$baseUrl/update-datetime";
  static const String verifyToken = "$baseUrl/verify-token";

  // Student Api
  static const String login = "$baseUrl/login";
  static const String loginstudent = "$baseUrl/loginstudent";
  static const String clear = "$baseUrl/clear";
  static const String getProfile = "$baseUrl/student-get";
  static const String updateProfile = "$baseUrl/update-student-profile";
  static const String getPhotos = "$baseUrlNewUser/getPhotos";
  static const String getVideos = "$baseUrlNewUser/getVideos";
  static const String getVideosId = "$baseUrlNewUser/getVideos/";
  static const String getAchievement = "$baseUrlNewUser/getAchievements";
  static const String getDashboard = "$baseUrl/dashboard";
  static const String getFees = "$baseUrl/get-fees";
  static const String getAssignments = "$baseUrl/get-assignments";
  static const String getTimeTable = "$baseUrl/get-class-routine?day=";
  static const String getSubject = "$baseUrl/get-subjects";
  static const String studentDashboard = "$baseUrl/dashboard";
  static const String uploadAssignment = "$baseUrl/submit-assignments";
  static const String attendance = "$baseUrl/get-attendance-monthly";
  static const String events = "$baseUrl/events";
  static const String getlibrary = "$baseUrl/library-get";
  static const String notifications = "$baseUrl/notifications";
  static const String getBookTypes = "$baseUrl/book-types";
  static const String getBookCategories = "$baseUrl/book-categories";
  static const String getBookPublishers = "$baseUrl/book-publishers";
  static const String getBookSupplier = "$baseUrl/book-supplier";
  static const String getAtomSettings = "$baseUrl/atom-settings";
  static const String orderCreate = "$baseUrl/bulkpay";
  static const String atompay = "$baseUrl/atompay";
  static const String passwordChange = "$baseUrl/change-password";
  static const String updateApk = "$baseUrl/update-apk";
  static const String forgotPassword = "$baseUrl/forgot-password";
  static const String verifyOtp = "$baseUrl/verifyOtp";
  static const String applyleave = "$baseUrl/applyleave";
  static const String getAllMessages = "$baseUrl/messages";
  static const String getUserMessagesConversation = "$baseUrl/messages/conversation/";
  static const String sendMessage = "$baseUrl/messages";
  static const String getEbooks = "$baseUrl/ebooks";
  static const String getMagzine = "$baseUrlNewUser/get-magzine";
  static const String getNepActivityVideos = "$baseUrlNewUser/nep-activity-videos";
  static const String getKnowYourTeacher = "$baseUrl/know-your-teacher";
  static const String notice = "$baseUrl/notice";
  static const String getIssuedBooks = "$baseUrl/issued-books";
  static const String getBooksAdmin = "$baseUrl/books-admin";
  static const String getTuitionFee = "$baseUrl/tuition-fee";
  static const String groupNotifications = "$baseUrl/group-notification";

  // Teacher Api
  static const String teacherlogin = "$baseUrl/teacher-login";
  static const String getTeacheProfile = "$baseUrl/teacher";
  static const String getTeacherPhotos = "$baseUrlNewUser/getPhotos";
  static const String getTeacherVideos = "$baseUrlNewUser/getVideos";
  static const String getVacancies = "$baseUrlNewUser/vacancies";
  static const String resetVacancies = "$baseUrl/reset-vacancy";
  static const String getTeacherlibrary = "$baseUrl/library-get";
  static const String getTeacherBookTypes = "$baseUrl/book-types";
  static const String getClassTeachers = "$baseUrl/class-teachers";
  static const String getStaff = "$baseUrl/staff";
  static const String getTeacherBookCategories = "$baseUrl/book-categories";
  static const String getTeacherBookPublishers = "$baseUrl/book-publishers";
  static const String getTeacherBookSupplier = "$baseUrl/book-supplier";
  static const String uploadTeacherAssignment = "$baseUrl/teacher-assignment";
  static const String deleteTeacherAssignment = "$baseUrl/teacher-assignment-delete";
  static const String getTeacherDashboard = "$baseUrl/teacher-dashboard";
  static const String getTeacherFees = "$baseUrl/get-fees";
  static const String getTeacherAssignments = "$baseUrl/teacher-assignment";
  static const String getTeacherTimeTable = "$baseUrl/teacher-timetable?day=";
  static const String getTeacherSubject = "$baseUrl/get-subjects";
  static const String getAdminStudentTimeTable = "$baseUrl/admin-student-timetable";
  static const String getAdminTeacherTimeTable = "$baseUrl/admin-teacher-timetable";
  static const String studentTeacherDashboard = "$baseUrl/dashboard";
  static const String Teacherattendance = "$baseUrl/get-attendance-monthly";
  static const String getAttendanceSummary = "$baseUrl/attendance-summary?date=";
  static const String Teacherevents = "$baseUrl/events";
  static const String TeachergetTeacherBanners = "$baseUrl/get-banners";
  static const String Teachernotifications = "$baseUrl/teacher-notifications";
  static const String getTeacherClass = "$baseUrl/teacher-student-atttendance";
  static const String getTeacherTeacherSubject = "$baseUrl/teacher-assigned-subjects";
  static const String getTeacherAllStudents1 = "$baseUrl/teachers/students";
  static const String getTeacherStudentsProfile = "$baseUrl/teachers/students/";
  static const String getStaffType = "$baseUrl/staff-by-type";
  static const String getTeacherAllStudents = "$baseUrl/teachers/students?class=1&section=1";
  static const String getAllTeacherMessages = "$baseUrl/teacher/messages";
  static const String getAllTeacherConversations = "$baseUrl/teacher/conversations";
  static const String getTeacherMessagesConversation = "$baseUrl/teacher/messages/conversation/";
  static const String sendTeacherMessage = "$baseUrl/teacher/messages/send";
  static const String sendTeacherMessageStatus = "$baseUrl/message-status/";
  static const String getSalarySlip = "$baseUrl/admin-salary";
  static const String getTeacherAppReport = "$baseUrl/app-report";
  static const String getFreeTeachers = "$baseUrl/free-teachers";
  static const String getStudentAppReport = "$baseUrl/app-report-student?page=";
  static const String messageSendStatus = "$baseUrl/message-status/";
  static const String messageDelete = "$baseUrl/message-delete/";

  // Admin Msg
  static const String getMessageSendList = "$baseUrl/teacher-send";
  static const String getTeacherSendPartner = "$baseUrl/teacher-send-partner/";
  static const String getInboxList = "$baseUrl/teacher-inbox";
  static const String adminMsgDelete = "$baseUrl/teacher-send/delete/";

  // Admin Group Api
  static const String createGroup = '$baseUrl/group/create';
  static const String updateGroup = '$baseUrl/group/update/';
  static const String editGroup = '$baseUrl/group/edit/';
  static const String deleteGroup = '$baseUrl/group/delete/';
  static const String listGroup = '$baseUrl/group/list';
  static const String listStudentGroup = '$baseUrl/group/students';

  // Admin Alumni Api
  static const String getAdminAlumniList = "$baseUrlAlumniUser/alumnis";
  static const String deleteAdminAlumniMsg = "$baseUrlAlumniUser/message/delete/";
  static const String getAdminAlumniInbox = "$baseUrlAlumniUser/message/inbox";
  static const String getAdminAlumniChat = "$baseUrlAlumniUser/message/inbox/";
  static const String sendAdminAlumniMsg = "$baseUrlAlumniUser/alumni/message/principal/send";
  static const String getAlumniProfileList = "$baseUrlAlumniUser/alumni/list";
  static const String getAdminAlumniMessageSendList = "$baseUrlAlumniUser/message/report";
  static const String getAdminAlumniDetailsMessageSendList = "$baseUrlAlumniUser/message/report/";

  // Student Msg
  static const String getStudentMessageSendList = "$baseUrl/student-send";
  static const String getStudentSendPartner = "$baseUrl/student-send-partner/";
  static const String getStudentInboxList = "$baseUrl/student-inbox";
}