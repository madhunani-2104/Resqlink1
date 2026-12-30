const fs = require('fs');
const path = require('path');
const SosAlert = require('../models/SosAlert');
const MeshMessage = require('../models/MeshMessage');
const User = require('../models/User');
const { notifySosRecipients } = require('../services/sosNotificationService');
const logger = require('../config/logger');
const { isValidCoordinatePair } = require('./locationUtils');

const uploadsDir = process.env.UPLOADS_DIR || path.join(__dirname, '../../uploads');
const isSafeFileId = (fileId) => typeof fileId === 'string' && /^[a-zA-Z0-9-]+\.[a-zA-Z0-9]+$/.test(fileId);

const normalizeAttachmentContent = (content) => {
  const prefix = 'FILE_ATTACHMENT:';
  if (typeof content !== 'string' || !content.startsWith(prefix)) {
    return { content, attachment: undefined };
  }
  try {
    const data = JSON.parse(content.slice(prefix.length));
    if (!data || typeof data !== 'object') {
      return { content, attachment: undefined };
    }
    delete data.inlineBase64;
    const cleanedContent = `${prefix}${JSON.stringify(data)}`;
    if (isSafeFileId(data.fileId) && data.fileName) {
      const storedPath = path.join(uploadsDir, path.basename(data.fileId));
      if (fs.existsSync(storedPath)) {
        return {
          content: cleanedContent,
          attachment: {
            fileId: data.fileId,
            fileName: String(data.fileName).slice(0, 255),
            mimeType: String(data.mimeType || 'application/octet-stream').slice(0, 150),
            fileSize: Number(data.fileSize) || 0,
          },
        };
      }
    }
    return { content: cleanedContent, attachment: undefined };
  } catch (_) {
    return { content, attachment: undefined };
  }
};

const normalizePacketType = (value) => {
  if (typeof value !== 'string') return 'CHAT';
  const normalized = value
    .replace(/([a-z])([A-Z])/g, '$1_$2')
    .replace(/-/g, '_')
    .toUpperCase();
  const aliases = {
    SOSBEACON: 'SOS_BEACON',
    LOCATIONUPDATE: 'LOCATION_UPDATE',
  };
  const packetType = aliases[normalized] || normalized;
  return ['CHAT', 'SOS_BEACON', 'LOCATION_UPDATE', 'ACK'].includes(packetType)
    ? packetType
    : null;
};

async function processSyncedPayload(dataType, payload, user, io) {
  if (!user?._id || !user.isActive) {
    throw new Error('The authenticated user is unavailable.');
  }

  switch (dataType) {
    case 'SOS_ALERT': {
      if (!payload || typeof payload.sosId !== 'string' || !payload.sosId.trim() || payload.sosId.length > 128) {
        throw new Error('SOS sync payload requires a sosId.');
      }
      const existing = await SosAlert.findOne({ sosId: payload.sosId });
      if (existing) {
        if (existing.userId.toString() !== user._id.toString()) {
          throw new Error('The SOS identifier belongs to another user.');
        }
        return { alert: existing, notifications: null };
      }

      const hasLatitude = payload.latitude !== undefined && payload.latitude !== null;
      const hasLongitude = payload.longitude !== undefined && payload.longitude !== null;
      const locationAvailable = hasLatitude && hasLongitude &&
        isValidCoordinatePair(payload.latitude, payload.longitude);
      if (hasLatitude !== hasLongitude || (hasLatitude && !locationAvailable)) {
        throw new Error('SOS sync payload contains invalid GPS coordinates.');
      }

      if (locationAvailable) {
        user.lastLocation = {
          latitude: payload.latitude,
          longitude: payload.longitude,
          updatedAt: new Date(),
        };
        await user.save();
      }

      const alert = await SosAlert.create({
        sosId: payload.sosId,
        userId: user._id,
        userName: user.name,
        userPhone: user.phone,
        medicalInfoSummary: {
          bloodGroup: user.medicalInfo?.bloodGroup || 'Unknown',
          allergies: user.medicalInfo?.allergies || [],
          chronicConditions: user.medicalInfo?.chronicConditions || [],
          notes: user.medicalInfo?.notes || '',
        },
        location: {
          ...(locationAvailable
            ? { latitude: payload.latitude, longitude: payload.longitude }
            : {}),
          altitude: Number.isFinite(payload.altitude) ? payload.altitude : 0,
          accuracy: Number.isFinite(payload.accuracy) && payload.accuracy >= 0
            ? payload.accuracy
            : 0,
          address: typeof payload.address === 'string' ? payload.address : '',
        },
        locationAvailable,
        batteryLevel: Number.isInteger(payload.batteryLevel)
          ? payload.batteryLevel
          : 100,
        severity: ['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'].includes(payload.severity)
          ? payload.severity
          : 'CRITICAL',
        riskLevel: ['LOW', 'MEDIUM', 'HIGH'].includes(payload.riskLevel)
          ? payload.riskLevel
          : null,
        riskScore: Number.isFinite(payload.riskScore) ? payload.riskScore : null,
        riskReason: typeof payload.riskReason === 'string' ? payload.riskReason : '',
        riskPredictedAt: payload.riskPredictedAt,
        notes: typeof payload.notes === 'string' ? payload.notes : '',
        isMeshRelayed: payload.isMeshRelayed === true || payload.isMeshRelayed === 1,
        relayHops: Number.isInteger(payload.relayHops) ? payload.relayHops : 0,
      });

      if (io) {
        io.to('rescue_team').emit('new_sos_alert', alert);
        io.to('admin').emit('new_sos_alert', alert);
        try {
          const contactPhones = (user.emergencyContacts || [])
            .map((contact) => contact.phone)
            .filter(Boolean);
          if (contactPhones.length) {
            const contactUsers = await User.find({
              phone: { $in: contactPhones },
              _id: { $ne: user._id },
              isActive: true,
            }).select('_id');
            for (const contactUser of contactUsers) {
              io.to(`user:${contactUser._id.toString()}`).emit('sos_emergency_alert', alert);
            }
          }
        } catch (error) {
          logger.warn(`[NOTIFICATION] Synced SOS contact socket delivery failed: ${error.message}`);
        }
      }

      let notifications = null;
      try {
        const rescueUsers = await User.find({
          role: { $in: ['rescue_team', 'admin'] },
          isActive: true,
        }).select('email phone role availabilityStatus');
        notifications = await notifySosRecipients({ alert, user, rescueUsers });
      } catch (error) {
        logger.warn(`[NOTIFICATION] Synced SOS notification processing failed: ${error.message}`);
      }

      return { alert, notifications };
    }
    case 'MESH_MESSAGE': {
      if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
        throw new Error('Mesh sync payload must be an object.');
      }
      if (typeof payload.packetId !== 'string' || !payload.packetId.trim() || payload.packetId.length > 160) {
        throw new Error('Mesh sync payload requires a valid packetId.');
      }
      const authenticatedSenderIds = [user._id.toString(), user.meshId].filter(Boolean);
      if (payload.senderId && !authenticatedSenderIds.includes(payload.senderId)) {
        throw new Error('Mesh message sender does not match the authenticated user.');
      }
      const { content: normalizedContent, attachment } = normalizeAttachmentContent(payload.content);
      if (typeof normalizedContent !== 'string' || !normalizedContent.trim() || normalizedContent.length > 10000) {
        throw new Error('Mesh message content must be between 1 and 10000 characters.');
      }

      const packetType = normalizePacketType(payload.packetType);
      if (!packetType) throw new Error('Unsupported mesh packet type.');

      const receiverId = typeof payload.receiverId === 'string' && payload.receiverId.trim()
        ? payload.receiverId.trim()
        : 'BROADCAST';
      let recipient = null;
      if (receiverId === 'RESPONDERS_OPS') {
        if (!['rescue_team', 'admin'].includes(user.role)) {
          throw new Error('Rescue team access is required for this channel.');
        }
      } else if (receiverId !== 'BROADCAST') {
        recipient = /^[a-fA-F0-9]{24}$/.test(receiverId)
          ? await User.findOne({ _id: receiverId, isActive: true }).select('_id meshId')
          : await User.findOne({ meshId: receiverId, isActive: true }).select('_id meshId');
        if (!recipient) throw new Error('Invalid message recipient.');
      }

      if (payload.location !== undefined &&
          (!payload.location || typeof payload.location !== 'object' || Array.isArray(payload.location))) {
        throw new Error('Mesh message location must be an object.');
      }
      const rawLocation = payload.location && typeof payload.location === 'object'
        ? payload.location
        : payload;
      const hasLatitude = rawLocation.latitude !== undefined && rawLocation.latitude !== null;
      const hasLongitude = rawLocation.longitude !== undefined && rawLocation.longitude !== null;
      if (hasLatitude !== hasLongitude ||
          (hasLatitude && !isValidCoordinatePair(rawLocation.latitude, rawLocation.longitude)) ||
          (packetType === 'LOCATION_UPDATE' && !hasLatitude)) {
        throw new Error('Mesh message contains invalid GPS coordinates.');
      }

      const existing = await MeshMessage.findOne({ packetId: payload.packetId });
      if (existing) {
        const userIds = [user._id.toString(), user.meshId].filter(Boolean);
        const isVisible = userIds.includes(existing.senderId) ||
          userIds.includes(existing.receiverId) ||
          existing.receiverId === 'BROADCAST' ||
          (existing.receiverId === 'RESPONDERS_OPS' && ['rescue_team', 'admin'].includes(user.role));
        if (!isVisible) throw new Error('Mesh message is not accessible to this user.');
        return existing;
      }

      const relayedBy = Array.isArray(payload.relayedBy)
        ? payload.relayedBy.filter((node) => typeof node === 'string').slice(0, 10)
        : [];
      const timestampSent = payload.timestampSent ? new Date(payload.timestampSent) : new Date();
      if (Number.isNaN(timestampSent.getTime())) {
        throw new Error('Mesh message timestamp is invalid.');
      }
      const ttl = Number.isInteger(payload.ttl) && payload.ttl >= 0 && payload.ttl <= 32
        ? payload.ttl
        : 7;
      const hopCount = Number.isInteger(payload.hopCount) && payload.hopCount >= 0 && payload.hopCount <= 32
        ? payload.hopCount
        : 0;
      const newMsg = await MeshMessage.create({
        packetId: payload.packetId,
        senderId: user.meshId || user._id.toString(),
        senderName: user.name,
        receiverId,
        content: normalizedContent,
        packetType,
        ttl,
        hopCount,
        relayedBy,
        ...(hasLatitude ? {
          location: {
            latitude: rawLocation.latitude,
            longitude: rawLocation.longitude,
          },
        } : {}),
        ...(attachment ? { attachment } : {}),
        timestampSent,
        syncStatus: 'SYNCED',
      });

      if (io) {
        if (receiverId === 'BROADCAST') {
          io.emit('mesh_message_received', newMsg);
        } else if (receiverId === 'RESPONDERS_OPS') {
          io.to('rescue_team').emit('mesh_message_received', newMsg);
          io.to('admin').emit('mesh_message_received', newMsg);
        } else {
          io.to(`user:${recipient._id.toString()}`).emit('mesh_message_received', newMsg);
          io.to(`user:${user._id.toString()}`).emit('mesh_message_received', newMsg);
        }
      }
      return newMsg;
    }
    case 'USER_LOCATION': {
      if (!payload || !isValidCoordinatePair(payload.latitude, payload.longitude)) {
        throw new Error('A valid latitude and longitude are required for location sync.');
      }
      const updatedUser = await User.findOneAndUpdate(
        { _id: user._id, isActive: true },
        {
          lastLocation: {
            latitude: payload.latitude,
            longitude: payload.longitude,
            updatedAt: new Date(),
          },
        },
        { new: true },
      );
      if (!updatedUser) throw new Error('The authenticated user was not found.');
      return { success: true };
    }
    default:
      throw new Error(`Unsupported sync dataType: ${dataType}`);
  }
}

module.exports = { processSyncedPayload };
