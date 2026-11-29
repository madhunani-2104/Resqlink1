const MeshMessage = require('../models/MeshMessage');
const User = require('../models/User');
const uploadPath = require('path');
const fs = require('fs');
const SyncQueue = require('../models/SyncQueue');
const { processSyncedPayload } = require('../utils/syncUtils');

const uploadsDir = process.env.UPLOADS_DIR || uploadPath.join(__dirname, '../../uploads');
const isSafeFileId = (fileId) => typeof fileId === 'string' && /^[a-zA-Z0-9-]+\.[a-zA-Z0-9]+$/.test(fileId);
const isVisibleToUser = (message, user) => {
  const userIds = [user._id.toString(), user.meshId].filter(Boolean);
  return userIds.includes(message.senderId) ||
    userIds.includes(message.receiverId) ||
    message.receiverId === 'BROADCAST' ||
    (message.receiverId === 'RESPONDERS_OPS' && ['rescue_team', 'admin'].includes(user.role));
};

const stripInlineData = (content) => {
  const prefix = 'FILE_ATTACHMENT:';
  if (typeof content !== 'string' || !content.startsWith(prefix)) return content;
  try {
    const data = JSON.parse(content.slice(prefix.length));
    if (!data || typeof data !== 'object') return content;
    delete data.inlineBase64;
    return `${prefix}${JSON.stringify(data)}`;
  } catch (_) {
    return content;
  }
};

const parseAttachment = (content) => {
  const prefix = 'FILE_ATTACHMENT:';
  if (typeof content !== 'string' || !content.startsWith(prefix)) return null;
  try {
    const data = JSON.parse(content.slice(prefix.length));
    if (!data || !isSafeFileId(data.fileId) || !data.fileName) return null;
    return {
      fileId: data.fileId,
      fileName: String(data.fileName).slice(0, 255),
      mimeType: String(data.mimeType || 'application/octet-stream').slice(0, 150),
      fileSize: Number(data.fileSize) || 0,
    };
  } catch (_) {
    return null;
  }
};

// @desc    Store/Sync Mesh Message from Client or Relay
// @route   POST /api/mesh/message
// @access  Private
const postMeshMessage = async (req, res, next) => {
  try {
    const { packetId, senderId, receiverId, content, packetType, ttl, hopCount, relayedBy, location } =
      req.body;

    const authenticatedSenderIds = [req.user._id.toString(), req.user.meshId].filter(Boolean);
    if (senderId && !authenticatedSenderIds.includes(senderId)) {
      return res.status(403).json({ success: false, message: 'Sender does not match the authenticated user.' });
    }

    const existing = typeof packetId === 'string' && packetId
      ? await MeshMessage.findOne({ packetId })
      : null;
    if (existing) {
      if (!isVisibleToUser(existing, req.user)) {
        return res.status(404).json({ success: false, message: 'Message not found' });
      }
      return res.json({ success: true, message: 'Message already received/deduplicated', data: existing });
    }

    const normalizedReceiverId = typeof receiverId === 'string' && receiverId.trim()
      ? receiverId.trim()
      : 'BROADCAST';
    let directRecipient = null;
    if (normalizedReceiverId === 'RESPONDERS_OPS') {
      if (!['rescue_team', 'admin'].includes(req.user.role)) {
        return res.status(403).json({ success: false, message: 'Rescue team access is required for this channel.' });
      }
    } else if (normalizedReceiverId !== 'BROADCAST') {
      directRecipient = /^[a-fA-F0-9]{24}$/.test(normalizedReceiverId)
        ? await User.findOne({ _id: normalizedReceiverId, isActive: true }).select('_id meshId')
        : await User.findOne({ meshId: normalizedReceiverId, isActive: true }).select('_id meshId');
      if (!directRecipient) {
        return res.status(400).json({ success: false, message: 'Invalid message recipient.' });
      }
    }

    if (typeof content !== 'string' || !content.trim() || content.length > 10000) {
      return res.status(400).json({ success: false, message: 'Message content must be between 1 and 10000 characters.' });
    }

    const attachment = parseAttachment(content);
    const storedContent = attachment ? stripInlineData(content) : content;
    if (attachment) {
      const authenticatedIds = new Set([req.user._id.toString(), req.user.meshId].filter(Boolean));
      const effectiveSenderId = senderId || req.user.meshId || req.user._id.toString();
      if (!authenticatedIds.has(effectiveSenderId)) {
        return res.status(403).json({ success: false, message: 'Attachment sender does not match authenticated user' });
      }
      if (attachment.fileSize < 0 || attachment.fileSize > 5000000) {
        return res.status(400).json({ success: false, message: 'Invalid attachment size' });
      }
      const storedPath = uploadPath.join(uploadsDir, uploadPath.basename(attachment.fileId));
      if (!isSafeFileId(attachment.fileId) || !fs.existsSync(storedPath)) {
        return res.status(400).json({ success: false, message: 'Attachment is missing from storage' });
      }
    }

    const message = await MeshMessage.create({
      packetId: packetId || `PKT-${Date.now()}-${Math.floor(Math.random() * 1000)}`,
      senderId: req.user.meshId || req.user._id.toString(),
      senderName: req.user.name,
      receiverId: normalizedReceiverId,
      content: storedContent,
      packetType: typeof packetType === 'string'
        ? ({
            SOSBEACON: 'SOS_BEACON',
            LOCATIONUPDATE: 'LOCATION_UPDATE',
          }[packetType.replace(/([a-z])([A-Z])/g, '$1_$2').replace(/-/g, '_').toUpperCase()] ||
            packetType.replace(/([a-z])([A-Z])/g, '$1_$2').replace(/-/g, '_').toUpperCase())
        : 'CHAT',
      ttl: ttl !== undefined ? ttl : 7,
      hopCount: hopCount || 0,
      relayedBy: relayedBy || [],
      location: location || undefined,
      attachment: attachment || undefined,
      syncStatus: 'SYNCED',
    });

    const io = req.app.get('socketio');
    if (io) {
      if (normalizedReceiverId === 'BROADCAST') {
        io.emit('mesh_message_received', message);
      } else if (normalizedReceiverId === 'RESPONDERS_OPS') {
        io.to('rescue_team').emit('mesh_message_received', message);
        io.to('admin').emit('mesh_message_received', message);
      } else {
        io.to(`user:${directRecipient._id.toString()}`).emit('mesh_message_received', message);
        io.to(`user:${req.user._id.toString()}`).emit('mesh_message_received', message);
      }
    }

    res.status(201).json({ success: true, data: message });
  } catch (error) {
    next(error);
  }
};

// @desc    Get recent broadcast mesh messages
// @route   GET /api/mesh/messages
// @access  Private
const getMeshMessages = async (req, res, next) => {
  try {
    const requestedLimit = Number.parseInt(req.query.limit, 10) || 50;
    const limit = Math.min(Math.max(requestedLimit, 1), 100);
    const userIds = [req.user._id.toString(), req.user.meshId].filter(Boolean);
    const visibleReceivers = ['BROADCAST'];
    if (['rescue_team', 'admin'].includes(req.user.role)) {
      visibleReceivers.push('RESPONDERS_OPS');
    }
    const messages = await MeshMessage.find({
      $or: [
        { senderId: { $in: userIds } },
        { receiverId: { $in: [...userIds, ...visibleReceivers] } },
      ],
    })
      .sort({ createdAt: -1 })
      .limit(limit);

    res.json({ success: true, count: messages.length, data: messages.reverse() });
  } catch (error) {
    next(error);
  }
};

// @desc    Upload a file for an authenticated mesh conversation
// @route   POST /api/mesh/files
// @access  Private
const uploadMeshFile = async (req, res, next) => {
  try {
    if (!req.file) {
      return res.status(400).json({ success: false, message: 'No file selected' });
    }

    const receiverId = typeof req.body.receiverId === 'string' ? req.body.receiverId.trim() : '';
    if (!receiverId) {
      fs.unlink(req.file.path, () => {});
      return res.status(400).json({ success: false, message: 'Receiver is required' });
    }

    if (!['BROADCAST', 'RESPONDERS_OPS'].includes(receiverId)) {
      let receiver = null;
      if (/^[a-fA-F0-9]{24}$/.test(receiverId)) {
        receiver = await User.findById(receiverId).select('_id meshId');
      }
      if (!receiver) receiver = await User.findOne({ meshId: receiverId }).select('_id meshId');
      if (!receiver) {
        fs.unlink(req.file.path, () => {});
        return res.status(400).json({ success: false, message: 'Invalid recipient' });
      }
    }

    res.status(201).json({
      success: true,
      data: {
        fileId: req.file.filename,
        name: req.file.originalname,
        mimeType: req.file.mimetype,
        size: req.file.size,
        downloadPath: `/api/mesh/files/${encodeURIComponent(req.file.filename)}`,
      },
    });
  } catch (error) {
    if (req.file?.path) fs.unlink(req.file.path, () => {});
    next(error);
  }
};

// @desc    Download a file only when the authenticated user belongs to its message
// @route   GET /api/mesh/files/:fileId
// @access  Private
const downloadMeshFile = async (req, res, next) => {
  try {
    const fileId = req.params.fileId;
    if (!isSafeFileId(fileId)) {
      return res.status(400).json({ success: false, message: 'Invalid file id' });
    }

    const message = await MeshMessage.findOne({ 'attachment.fileId': fileId }).select('senderId receiverId attachment');
    if (!message) return res.status(404).json({ success: false, message: 'File record not found' });

    const currentUserId = req.user._id.toString();
    const currentMeshId = req.user.meshId || '';
    const isSender = message.senderId === currentUserId || message.senderId === currentMeshId;
    const isDirectRecipient = message.receiverId === currentUserId || message.receiverId === currentMeshId;
    const isBroadcastRecipient = message.receiverId === 'BROADCAST';
    const isOpsRecipient = message.receiverId === 'RESPONDERS_OPS' && ['rescue_team', 'admin'].includes(req.user.role);
    if (!isSender && !isDirectRecipient && !isBroadcastRecipient && !isOpsRecipient) {
      return res.status(403).json({ success: false, message: 'Not authorized to access this file' });
    }

    const safeFileName = uploadPath.basename(fileId);
    const filePath = uploadPath.join(uploadsDir, safeFileName);
    if (!filePath.startsWith(uploadsDir + uploadPath.sep) || !fs.existsSync(filePath)) {
      return res.status(404).json({ success: false, message: 'File not found on storage' });
    }

    res.setHeader('Content-Type', message.attachment.mimeType || 'application/octet-stream');
    res.download(filePath, message.attachment.fileName, (error) => {
      if (error && !res.headersSent) next(error);
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Batch sync offline packets (automatic sync on internet recovery)
// @route   POST /api/mesh/sync-batch
// @access  Private
const syncBatch = async (req, res, next) => {
  try {
    const { items, deviceId } = req.body;
    if (!Array.isArray(items) || items.length === 0 || items.length > 100) {
      return res.status(400).json({ success: false, message: 'Provide between 1 and 100 sync items.' });
    }

    const results = [];
    for (const item of items) {
      try {
        if (!item || typeof item !== 'object' || Array.isArray(item) ||
            typeof item.dataType !== 'string' ||
            !item.payload || typeof item.payload !== 'object' || Array.isArray(item.payload)) {
          throw new Error('Each sync item must include a dataType and object payload.');
        }
        const processed = await processSyncedPayload(
          item.dataType,
          item.payload,
          req.user,
          req.app.get('socketio')
        );
        
        await SyncQueue.create({
          deviceId: typeof deviceId === 'string' && deviceId.trim()
            ? deviceId.trim().slice(0, 128)
            : 'UNKNOWN_DEVICE',
          userId: req.user._id,
          dataType: item.dataType,
          payload: item.payload,
        });

        results.push({
          id: item.id || item.payload?.packetId || item.payload?.sosId,
          status: 'SUCCESS',
          notifications: processed?.notifications || undefined,
        });
      } catch (err) {
        results.push({ id: item.id || 'UNKNOWN', status: 'FAILED', error: err.message });
      }
    }

    res.json({
      success: true,
      message: `Batch processed ${items.length} sync items`,
      results,
    });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  postMeshMessage,
  getMeshMessages,
  uploadMeshFile,
  downloadMeshFile,
  syncBatch,
};
