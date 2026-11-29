import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';

class PreferenceService {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  static Future<void> setAuthToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await _secureStorage.write(key: AppConstants.keyAuthToken, value: token);
    await prefs.remove(AppConstants.keyAuthToken);
  }

  static Future<String?> getAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    final secureToken = await _secureStorage.read(
      key: AppConstants.keyAuthToken,
    );
    if (secureToken != null) return secureToken;

    final legacyToken = prefs.getString(AppConstants.keyAuthToken);
    if (legacyToken == null) return null;

    await _secureStorage.write(
      key: AppConstants.keyAuthToken,
      value: legacyToken,
    );
    await prefs.remove(AppConstants.keyAuthToken);
    return legacyToken;
  }

  static Future<void> setUserData(Map<String, dynamic> userMap) async {
    final prefs = await SharedPreferences.getInstance();
    await _secureStorage.write(
      key: AppConstants.keyUserData,
      value: jsonEncode(userMap),
    );
    await prefs.remove(AppConstants.keyUserData);
  }

  static Future<Map<String, dynamic>?> getUserData() async {
    final prefs = await SharedPreferences.getInstance();
    final secureData = await _secureStorage.read(key: AppConstants.keyUserData);
    if (secureData != null) {
      return Map<String, dynamic>.from(jsonDecode(secureData) as Map);
    }

    final str = prefs.getString(AppConstants.keyUserData);
    if (str != null) {
      final legacyData = Map<String, dynamic>.from(jsonDecode(str) as Map);
      await _secureStorage.write(key: AppConstants.keyUserData, value: str);
      await prefs.remove(AppConstants.keyUserData);
      return legacyData;
    }
    return null;
  }

  static Future<void> setDarkMode(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyIsDarkMode, isDark);
  }

  static Future<bool> isDarkMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(AppConstants.keyIsDarkMode) ?? true;
  }

  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await _secureStorage.delete(key: AppConstants.keyAuthToken);
    await _secureStorage.delete(key: AppConstants.keyUserData);
    await prefs.remove(AppConstants.keyAuthToken);
    await prefs.remove(AppConstants.keyUserData);
  }
}
