import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';

import '../models/user_model.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/services/preference_service.dart';
import '../../../core/utils/logger.dart';

enum AuthStatus { unauthenticated, authenticating, authenticated, error }

class AuthProvider extends ChangeNotifier {
  final DioClient _dioClient = DioClient();
  static const Duration _authConnectTimeout = Duration(seconds: 10);
  static const Duration _authResponseTimeout = Duration(seconds: 20);

  AuthStatus _status = AuthStatus.unauthenticated;
  UserModel? _user;
  String? _errorMessage;

  AuthStatus get status => _status;
  UserModel? get user => _user;
  String? get errorMessage => _errorMessage;

  bool get isAuthenticated =>
      _status == AuthStatus.authenticated && _user != null;

  Options get _authRequestOptions => Options(
    connectTimeout: _authConnectTimeout,
    sendTimeout: _authResponseTimeout,
    receiveTimeout: _authResponseTimeout,
  );

  AuthProvider() {
    checkSavedAuth();
  }

  Future<void> checkSavedAuth() async {
    try {
      final token = await PreferenceService.getAuthToken();
      final userData = await PreferenceService.getUserData();

      if (token == null || userData == null) return;

      _user = UserModel.fromJson(userData);
      _status = AuthStatus.authenticated;
      notifyListeners();

      try {
        final response = await _dioClient.instance.get(ApiEndpoints.me);
        if (response.statusCode == 401 || response.data?['success'] != true) {
          await PreferenceService.clearAll();
          _user = null;
          _status = AuthStatus.unauthenticated;
          notifyListeners();
          return;
        }

        final userDataFromServer = Map<String, dynamic>.from(
          response.data['data'] as Map,
        )..['token'] = token;
        _user = UserModel.fromJson(userDataFromServer);
        await PreferenceService.setUserData(_user!.toJson());
        notifyListeners();
      } on DioException catch (error) {
        if (error.response?.statusCode == 401) {
          await PreferenceService.clearAll();
          _user = null;
          _status = AuthStatus.unauthenticated;
          notifyListeners();
        } else {
          AppLogger.warning(
            'Unable to refresh the saved session; retaining it for offline use.',
            'AuthProvider',
          );
        }
      }
    } catch (e) {
      AppLogger.error(
        'Failed to load saved user session',
        e,
        null,
        'AuthProvider',
      );
    }
  }

  Future<bool> login(String identifier, String password) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.login,
        data: {'identifier': identifier.trim(), 'password': password},
        options: _authRequestOptions,
      );

      if (response.data['success'] == true) {
        _user = UserModel.fromJson(response.data['data']);

        await PreferenceService.setAuthToken(_user!.token ?? '');

        await PreferenceService.setUserData(_user!.toJson());

        _status = AuthStatus.authenticated;
        notifyListeners();

        return true;
      }

      _errorMessage = response.data['message']?.toString() ?? 'Login failed';

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    } catch (e) {
      _errorMessage = _parseError(e);

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    }
  }

  Future<bool> rescueLogin(String identifier, String password) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.rescueLogin,
        data: {'identifier': identifier.trim(), 'password': password},
        options: _authRequestOptions,
      );

      if (response.data['success'] == true) {
        _user = UserModel.fromJson(response.data['data']);

        await PreferenceService.setAuthToken(_user!.token ?? '');

        await PreferenceService.setUserData(_user!.toJson());

        _status = AuthStatus.authenticated;
        notifyListeners();

        return true;
      }

      _errorMessage =
          response.data['message']?.toString() ?? 'Rescue team login failed';

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    } catch (e) {
      _errorMessage = _parseError(e);

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    String role = 'user',
    String? accessCode,
  }) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.register,
        data: {
          'name': name,
          'email': email,
          'phone': phone,
          'password': password,
          'role': role,
          if (accessCode != null && accessCode.isNotEmpty)
            'accessCode': accessCode,
        },
        options: _authRequestOptions,
      );

      if (response.data['success'] == true) {
        _user = UserModel.fromJson(response.data['data']);

        await PreferenceService.setAuthToken(_user!.token ?? '');

        await PreferenceService.setUserData(_user!.toJson());

        _status = AuthStatus.authenticated;
        notifyListeners();

        return true;
      }

      _errorMessage =
          response.data['message']?.toString() ?? 'Registration failed';

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    } catch (e) {
      _errorMessage = _parseError(e);

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    }
  }

  Future<bool> rescueRegister({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String accessCode,
  }) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.rescueRegister,
        data: {
          'name': name,
          'email': email,
          'phone': phone,
          'password': password,
          'accessCode': accessCode,
        },
        options: _authRequestOptions,
      );

      if (response.data['success'] == true) {
        _user = UserModel.fromJson(response.data['data']);

        await PreferenceService.setAuthToken(_user!.token ?? '');

        await PreferenceService.setUserData(_user!.toJson());

        _status = AuthStatus.authenticated;
        notifyListeners();

        return true;
      }

      _errorMessage =
          response.data['message']?.toString() ??
          'Rescue team registration failed';

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    } catch (e) {
      _errorMessage = _parseError(e);

      _status = AuthStatus.error;
      notifyListeners();

      return false;
    }
  }

  Future<bool> forgotPassword(String identifier) async {
    _errorMessage = null;
    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.forgotPassword,
        data: {'identifier': identifier.trim()},
        options: _authRequestOptions,
      );

      if (response.statusCode == 202 &&
          response.data is Map &&
          response.data['requestReceived'] == true) {
        return true;
      }

      _errorMessage = response.data is Map
          ? response.data['message']?.toString() ??
                'Failed to send instructions.'
          : 'The server returned an invalid response.';
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = _parseError(e);
      notifyListeners();

      return false;
    }
  }

  Future<String?> verifyResetOtp(String identifier, String otp) async {
    _errorMessage = null;
    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.verifyResetOtp,
        data: {'identifier': identifier.trim(), 'otp': otp.trim()},
        options: _authRequestOptions,
      );

      if (response.data is Map && response.data['success'] == true) {
        final data = response.data['data'];
        if (data is Map && data['resetToken'] is String) {
          return data['resetToken'] as String;
        }
      }

      _errorMessage = response.data is Map
          ? response.data['message']?.toString() ??
                'The recovery code could not be verified.'
          : 'The server returned an invalid response.';
      notifyListeners();
      return null;
    } catch (e) {
      _errorMessage = _parseError(e);
      notifyListeners();
      return null;
    }
  }

  Future<bool> resetPassword(
    String identifier,
    String resetToken,
    String newPassword,
  ) async {
    _status = AuthStatus.authenticating;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _dioClient.instance.post(
        ApiEndpoints.resetPassword,
        data: {
          'identifier': identifier.trim(),
          'resetToken': resetToken,
          'newPassword': newPassword,
        },
        options: _authRequestOptions,
      );

      if (response.data['success'] == true) {
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return true;
      }

      _errorMessage =
          response.data['message']?.toString() ?? 'Password reset failed';
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = _parseError(e);
      _status = AuthStatus.error;
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    await PreferenceService.clearAll();

    _user = null;
    _status = AuthStatus.unauthenticated;

    notifyListeners();
  }

  String _parseError(dynamic e) {
    if (e is DioException) {
      // Log the exact Dio error.
      AppLogger.error(
        'Dio Error Type: ${e.type}',
        e,
        e.stackTrace,
        'AuthProvider',
      );

      AppLogger.error(
        'Dio Error Message: ${e.message}',
        e,
        e.stackTrace,
        'AuthProvider',
      );

      AppLogger.error(
        'Request URL: ${e.requestOptions.uri}',
        e,
        e.stackTrace,
        'AuthProvider',
      );

      // Server actually responded.
      if (e.response != null) {
        final statusCode = e.response?.statusCode;
        final responseData = e.response?.data;

        AppLogger.error(
          'Response Status: $statusCode',
          e,
          e.stackTrace,
          'AuthProvider',
        );

        AppLogger.error(
          'Response Data: $responseData',
          e,
          e.stackTrace,
          'AuthProvider',
        );

        if (responseData is Map && responseData['message'] != null) {
          return responseData['message'].toString();
        }

        return 'Server returned HTTP $statusCode';
      }

      // No response from server.
      return 'Connection error: '
          '${e.message ?? e.type.name}';
    }

    return 'Unexpected error: ${e.toString()}';
  }
}
