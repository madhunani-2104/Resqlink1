import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

enum _PermissionAction { cancel, continueRequest, retry, openSettings }

class RuntimePermissionService {
  static bool _isGranted(PermissionStatus status) {
    return status.isGranted || status.isLimited;
  }

  static Future<bool> request({
    required BuildContext context,
    required Permission permission,
    required String title,
    required String explanation,
  }) async {
    if (kIsWeb) {
      return true;
    }

    var status = await permission.status;
    if (_isGranted(status)) {
      return true;
    }
    if (!context.mounted) {
      return false;
    }

    if (status.isPermanentlyDenied || status.isRestricted) {
      return _showSettingsDialog(
        context,
        title: title,
        explanation: explanation,
      );
    }

    var action = await _showPermissionDialog(
      context,
      title: title,
      message: explanation,
      primaryAction: _PermissionAction.continueRequest,
      primaryLabel: 'Continue',
    );
    if (action != _PermissionAction.continueRequest || !context.mounted) {
      return false;
    }

    while (true) {
      status = await permission.request();
      if (_isGranted(status)) {
        return true;
      }
      if (!context.mounted) {
        return false;
      }

      final permanentlyDenied =
          status.isPermanentlyDenied || status.isRestricted;
      action = await _showPermissionDialog(
        context,
        title: title,
        message: permanentlyDenied
            ? '$explanation\n\nPermission is blocked. Open app settings to enable it.'
            : '$explanation\n\nPermission was not granted.',
        primaryAction: permanentlyDenied
            ? _PermissionAction.openSettings
            : _PermissionAction.retry,
        primaryLabel: permanentlyDenied ? 'Open settings' : 'Try again',
      );

      if (action == _PermissionAction.openSettings) {
        await openAppSettings();
        return false;
      }
      if (action != _PermissionAction.retry || !context.mounted) {
        return false;
      }
    }
  }

  static Future<bool> _showSettingsDialog(
    BuildContext context, {
    required String title,
    required String explanation,
  }) async {
    final action = await _showPermissionDialog(
      context,
      title: title,
      message:
          '$explanation\n\nPermission is blocked. Open app settings to enable it.',
      primaryAction: _PermissionAction.openSettings,
      primaryLabel: 'Open settings',
    );
    if (action == _PermissionAction.openSettings) {
      await openAppSettings();
    }
    return false;
  }

  static Future<_PermissionAction?> _showPermissionDialog(
    BuildContext context, {
    required String title,
    required String message,
    required _PermissionAction primaryAction,
    required String primaryLabel,
  }) {
    return showDialog<_PermissionAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_PermissionAction.cancel),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(primaryAction),
            child: Text(primaryLabel),
          ),
        ],
      ),
    );
  }
}
