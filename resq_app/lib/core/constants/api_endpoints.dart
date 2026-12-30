class ApiEndpoints {
  // ============================================================
  // BACKEND
  // ============================================================

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://resqlink-backend-vxpk.onrender.com/api',
  );

  static const String webBaseUrl = baseUrl;

  // ============================================================
  // AUTH
  // ============================================================

  static const String login = '/auth/login';

  static const String register = '/auth/register';

  static const String rescueLogin = '/auth/rescue-login';

  static const String rescueRegister = '/auth/rescue-register';

  static const String forgotPassword = '/auth/forgot-password';

  static const String verifyResetOtp = '/auth/verify-reset-otp';

  static const String resetPassword = '/auth/reset-password';

  static const String me = '/auth/me';

  // ============================================================
  // USER
  // ============================================================

  static const String updateProfile = '/user/profile';

  static const String updateLocation = '/user/location';

  static const String myScore = '/user/score';

  static const String leaderboard = '/user/leaderboard';

  // ============================================================
  // SOS
  // ============================================================

  static const String sos = '/sos';

  static const String activeSos = '/sos/active';

  static const String rescueActivities = '/sos/activity';

  static String incidentDraft(String id) => '/sos/$id/draft';

  static String rescueFeedback(String id) => '/sos/$id/feedback';

  static String acknowledgeSos(String id) {
    return '/sos/$id/acknowledge';
  }

  static String resolveSos(String id) {
    return '/sos/$id/resolve';
  }

  static String cancelSos(String id) {
    return '/sos/$id/cancel';
  }

  // ============================================================
  // MESH
  // ============================================================

  static const String meshMessage = '/mesh/message';

  static const String meshMessages = '/mesh/messages';

  static const String syncBatch = '/mesh/sync-batch';

  static const String uploadMeshFile = '/mesh/files';

  static String downloadMeshFile(String fileId) {
    return '/mesh/files/$fileId';
  }

  // ============================================================
  // MAP
  // ============================================================

  static const String mapLayers = '/map/layers';

  static const String safeZone = '/map/safe-zone';

  static const String shelter = '/map/shelter';

  // ============================================================
  // ADMIN
  // ============================================================

  static const String adminStats = '/admin/stats';

  static const String adminUsers = '/admin/users';

  static const String adminDispatch = '/admin/dispatch';

  static const String adminResponders = '/admin/responders';

  static String assignDispatch(String id) => '/admin/dispatch/$id/assign';

  static String dispatchStatus(String id) => '/admin/dispatch/$id/status';

  static const String responderAvailability = '/admin/responder/availability';
}
