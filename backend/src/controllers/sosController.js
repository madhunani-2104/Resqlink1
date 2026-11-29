const SosAlert = require('../models/SosAlert');
const User = require('../models/User');
const HelpReward = require('../models/HelpReward');
const RescueFeedback = require('../models/RescueFeedback');
const { predictEmergencyRisk } = require('../utils/riskPredictor');
const { isValidCoordinatePair } = require('../utils/locationUtils');
const { notifySosRecipients } = require('../services/sosNotificationService');

const findSosAlertByParam = async (idOrSosId) => {
  const query = idOrSosId.match(/^[0-9a-fA-F]{24}$/)
    ? {
        $or: [
          { _id: idOrSosId },
          { sosId: idOrSosId },
        ],
      }
    : {
        sosId: idOrSosId,
      };

  return SosAlert.findOne(query);
};

const getEvidenceReferences = (notes) => {
  if (typeof notes !== 'string' || notes.trim().length === 0) return [];

  return notes
    .split('\n')
    .filter((line) => line.startsWith('SOS_PHOTO_BASE64:') || line.startsWith('SOS_VOICE_BASE64:'))
    .map((line) => {
      const type = line.startsWith('SOS_PHOTO_BASE64:') ? 'photo' : 'voice';
      const encoded = line.substring(line.indexOf(':') + 1);
      try {
        const payload = JSON.parse(Buffer.from(encoded, 'base64').toString('utf8'));
        return {
          type,
          fileName: payload.fileName || 'Not provided',
          mimeType: payload.mimeType || 'Not provided',
          available: true,
        };
      } catch (_) {
        return {
          type,
          fileName: 'Attachment payload present but unreadable',
          mimeType: 'Not provided',
          available: false,
        };
      }
    });
};

const getIncidentDraft = async (req, res, next) => {
  try {
    const alert = await findSosAlertByParam(req.params.id);
    if (!alert) {
      return res.status(404).json({
        success: false,
        message: 'SOS Alert not found',
      });
    }

    await alert.populate([
      { path: 'assignedResponder', select: 'name phone role' },
      { path: 'respondedBy', select: 'name phone role' },
    ]);

    const details = typeof alert.notes === 'string'
      ? alert.notes
          .split('\n')
          .filter((line) => !line.startsWith('SOS_PHOTO_BASE64:') && !line.startsWith('SOS_VOICE_BASE64:'))
          .join('\n')
          .replace(/^SOS_MESSAGE:/, '')
          .trim()
      : '';

    return res.json({
      success: true,
      data: {
        title: 'FIR / Emergency Incident Draft',
        documentStatus: 'DRAFT',
        legalStatus: 'Not filed, registered, submitted to police, or accepted',
        generatedAt: new Date(),
        incident: {
          databaseId: alert._id,
          sosId: alert.sosId,
          emergencyType: 'SOS',
          emergencyDetails: details || 'Not provided',
          victim: {
            id: alert.userId,
            name: alert.userName || 'Not provided',
            phone: alert.userPhone || 'Not provided',
            medicalInfo: alert.medicalInfoSummary || 'Not provided',
          },
          location: alert.location || 'Not provided',
          createdAt: alert.createdAt,
          updatedAt: alert.updatedAt,
          severity: alert.severity || 'Not provided',
          hazard: {
            riskLevel: alert.riskLevel || 'Not provided',
            riskScore: alert.riskScore ?? 'Not provided',
            riskReason: alert.riskReason || 'Not provided',
            riskPredictedAt: alert.riskPredictedAt || 'Not provided',
          },
          evidence: getEvidenceReferences(alert.notes),
          rescue: {
            status: alert.status || 'Not provided',
            assignedResponder: alert.assignedResponder || 'Not provided',
            respondedBy: alert.respondedBy || 'Not provided',
            assignedAt: alert.assignedAt || 'Not provided',
            acknowledgedAt: alert.acknowledgedAt || 'Not provided',
            resolvedAt: alert.resolvedAt || 'Not provided',
          },
          mesh: {
            isRelayed: alert.isMeshRelayed,
            relayHops: alert.relayHops,
            relayNodes: alert.meshRelayNodes,
          },
        },
      },
    });
  } catch (error) {
    next(error);
  }
};

// ============================================================
// CREATE SOS
// POST /api/sos
// ============================================================

const createSosAlert = async (req, res, next) => {
  try {
    const {
      sosId,
      latitude,
      longitude,
      altitude,
      accuracy,
      address,
      batteryLevel,
      severity,
      notes,
      isMeshRelayed,
      relayHops,
      meshRelayNodes,
    } = req.body;

    const user = await User.findById(req.user._id);

    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found',
      });
    }

    // ----------------------------------------------------------
    // Validate GPS
    // ----------------------------------------------------------

    const hasLatitude = latitude !== undefined && latitude !== null;
    const hasLongitude = longitude !== undefined && longitude !== null;
    const locationAvailable = hasLatitude && hasLongitude &&
      isValidCoordinatePair(latitude, longitude);

    if (
      hasLatitude !== hasLongitude ||
      (hasLatitude && !locationAvailable)
    ) {
      return res.status(400).json({
        success: false,
        message:
          'GPS coordinates must include a valid latitude and longitude.',
      });
    }

    // ----------------------------------------------------------
    // Normalize values
    // ----------------------------------------------------------

    const normalizedAltitude =
      typeof altitude === 'number' &&
      Number.isFinite(altitude)
        ? altitude
        : 0;

    const normalizedAccuracy =
      typeof accuracy === 'number' &&
      Number.isFinite(accuracy) &&
      accuracy >= 0
        ? accuracy
        : 0;

    const generatedSosId =
      sosId ||
      `SOS-${Date.now()}-${Math.floor(
        Math.random() * 1000,
      )}`;

    // ----------------------------------------------------------
    // Prevent duplicate SOS
    // ----------------------------------------------------------

    const existingAlert =
      await SosAlert.findOne({
        sosId: generatedSosId,
      });

    if (existingAlert) {
      return res.status(200).json({
        success: true,
        data: existingAlert,
        duplicate: true,
      });
    }

    // ----------------------------------------------------------
    // Risk prediction
    // ----------------------------------------------------------

    const riskPrediction =
      predictEmergencyRisk({
        severity: severity || 'CRITICAL',
        notes: notes || '',
        latitude,
        longitude,
        accuracy: normalizedAccuracy,
      });

    // ----------------------------------------------------------
    // Create SOS
    // ----------------------------------------------------------

    const sosAlert = await SosAlert.create({
      sosId: generatedSosId,

      userId: user._id,

      userName: user.name,

      userPhone: user.phone,

      medicalInfoSummary: {
        bloodGroup:
          user.medicalInfo?.bloodGroup ||
          'Unknown',

        allergies:
          user.medicalInfo?.allergies ||
          [],

        chronicConditions:
          user.medicalInfo?.chronicConditions ||
          [],

        notes:
          user.medicalInfo?.notes ||
          '',
      },

      location: {
        ...(locationAvailable ? { latitude, longitude } : {}),
        altitude: normalizedAltitude,
        accuracy: normalizedAccuracy,
        address: address || '',
      },
      locationAvailable,

      batteryLevel:
        typeof batteryLevel === 'number'
          ? batteryLevel
          : 100,

      severity:
        severity || 'CRITICAL',

      riskLevel:
        riskPrediction.riskLevel,

      riskScore:
        riskPrediction.riskScore,

      riskReason:
        riskPrediction.reason,

      riskPredictedAt:
        riskPrediction.predictedAt,

      notes:
        notes || '',

      isMeshRelayed:
        Boolean(isMeshRelayed),

      relayHops:
        relayHops || 0,

      meshRelayNodes:
        meshRelayNodes || [],
    });

    // ----------------------------------------------------------
    // Update user location
    // ----------------------------------------------------------

    if (locationAvailable) {
      user.lastLocation = {
        latitude,
        longitude,
        updatedAt: new Date(),
      };
      await user.save();
    }

    // ----------------------------------------------------------
    // Socket.IO
    // ----------------------------------------------------------

    const io = req.app.get('socketio');

    if (io) {
      // Rescue teams
      io.to('rescue_team').emit(
        'new_sos_alert',
        sosAlert,
      );

      // Admin
      io.to('admin').emit(
        'new_sos_alert',
        sosAlert,
      );

      // --------------------------------------------------------
      // Emergency contacts who also have ResQ accounts
      // --------------------------------------------------------

      const contactPhones =
        (user.emergencyContacts || [])
          .map(
            (contact) => contact.phone,
          )
          .filter(Boolean);

      if (contactPhones.length > 0) {
        const contactUsers =
          await User.find({
            phone: {
              $in: contactPhones,
            },

            _id: {
              $ne: user._id,
            },

            isActive: true,
          }).select('_id');

        for (
          const contactUser of contactUsers
        ) {
          io.to(
            `user:${contactUser._id.toString()}`,
          ).emit(
            'sos_emergency_alert',
            sosAlert,
          );
        }
      }
    }

    const rescueUsers = await User.find({
      role: { $in: ['rescue_team', 'admin'] },
      isActive: true,
    }).select('email phone role availabilityStatus');
    const notifications = await notifySosRecipients({
      alert: sosAlert,
      user,
      rescueUsers,
    });

    // ----------------------------------------------------------
    // Response
    // ----------------------------------------------------------

    return res.status(201).json({
      success: true,
      data: sosAlert,
      notifications,
    });
  } catch (error) {
    next(error);
  }
};

// ============================================================
// GET ACTIVE SOS
// GET /api/sos/active
// ============================================================

const getActiveSosAlerts = async (
  req,
  res,
  next,
) => {
  try {
    const alerts =
      await SosAlert.find({
        status: {
          $in: [
            'ACTIVE',
              'PENDING',
              'ASSIGNED',
            'ACKNOWLEDGED',
          ],
        },
      })
        .sort({
          riskScore: -1,
          createdAt: -1,
        })
        .populate(
          'userId',
          'name phone medicalInfo',
        );

    return res.json({
      success: true,
      count: alerts.length,
      data: alerts,
    });
  } catch (error) {
    next(error);
  }
};

// ============================================================
// ACKNOWLEDGE SOS
// PUT /api/sos/:id/acknowledge
// ============================================================

const acknowledgeSosAlert = async (
  req,
  res,
  next,
) => {
  try {
    const alert =
      await findSosAlertByParam(
        req.params.id,
      );

    if (!alert) {
      return res.status(404).json({
        success: false,
        message: 'SOS Alert not found',
      });
    }

    if (!['PENDING', 'ASSIGNED', 'ACTIVE'].includes(alert.status)) {
      return res.status(409).json({
        success: false,
        message: `Cannot acknowledge SOS in ${alert.status} state`,
      });
    }

    if (alert.assignedResponder &&
        alert.assignedResponder.toString() !== req.user._id.toString() &&
        req.user.role === 'rescue_team') {
      return res.status(403).json({
        success: false,
        message: 'SOS is assigned to another responder',
      });
    }

    alert.status = 'ACKNOWLEDGED';

    alert.respondedBy =
      req.user._id;

    alert.acknowledgedAt =
      new Date();

    await alert.save();

    const io =
      req.app.get('socketio');

    if (io) {
      io.to('rescue_team').emit(
        'sos_status_updated',
        alert,
      );

      io.to('admin').emit(
        'sos_status_updated',
        alert,
      );
    }

    return res.json({
      success: true,
      data: alert,
    });
  } catch (error) {
    next(error);
  }
};

// ============================================================
// RESOLVE SOS
// PUT /api/sos/:id/resolve
// ============================================================

const resolveSosAlert = async (
  req,
  res,
  next,
) => {
  try {
    const alert =
      await findSosAlertByParam(
        req.params.id,
      );

    if (!alert) {
      return res.status(404).json({
        success: false,
        message: 'SOS Alert not found',
      });
    }

    if (!['PENDING', 'ACKNOWLEDGED', 'ASSIGNED', 'ACTIVE'].includes(alert.status)) {
      return res.status(409).json({
        success: false,
        message: `Cannot resolve SOS in ${alert.status} state`,
      });
    }

    // ----------------------------------------------------------
    // Assign helper if nobody acknowledged yet
    // ----------------------------------------------------------

    if (!alert.respondedBy) {
      alert.respondedBy =
        req.user._id;

      alert.acknowledgedAt =
        alert.acknowledgedAt ||
        new Date();
    }

    const helperId =
      alert.respondedBy;

    // ----------------------------------------------------------
    // Prevent self reward
    // ----------------------------------------------------------

    if (
      helperId.toString() ===
      alert.userId.toString()
    ) {
      return res.status(403).json({
        success: false,
        message:
          'A user cannot receive rescue points for their own SOS',
      });
    }

    const wasAlreadyRescued =
      alert.status === 'RESCUED';

    alert.status = 'RESOLVED';

    alert.resolvedAt =
      alert.resolvedAt ||
      new Date();

    await alert.save();

    // ----------------------------------------------------------
    // Reward
    // ----------------------------------------------------------

    const configuredPoints =
      Number.parseInt(
        process.env.RESCUE_HELP_POINTS ||
          '10',
        10,
      );

    const rewardPoints =
      Number.isFinite(
        configuredPoints,
      ) &&
      configuredPoints > 0
        ? configuredPoints
        : 10;

    let rewardCreated = false;

    if (!wasAlreadyRescued) {
      try {
        await HelpReward.create({
          sosId: alert._id,
          helperId,
          points: rewardPoints,
        });

        await User.findByIdAndUpdate(
          helperId,
          {
            $inc: {
              helpPoints:
                rewardPoints,

              rescuesCompleted: 1,
            },
          },
        );

        rewardCreated = true;
      } catch (rewardError) {
        if (
          rewardError?.code !==
          11000
        ) {
          throw rewardError;
        }
      }
    }

    // ----------------------------------------------------------
    // Get helper
    // ----------------------------------------------------------

    const helper =
      await User.findById(
        helperId,
      ).select(
        '_id name helpPoints rescuesCompleted',
      );

    // ----------------------------------------------------------
    // Socket update
    // ----------------------------------------------------------

    const io =
      req.app.get('socketio');

    if (io) {
      io.to('rescue_team').emit(
        'sos_status_updated',
        alert,
      );

      io.to('admin').emit(
        'sos_status_updated',
        alert,
      );

      io.to(
        `user:${helperId.toString()}`,
      ).emit(
        'leaderboard_updated',
        {
          userId: helperId,

          helpPoints:
            helper?.helpPoints || 0,

          rescuesCompleted:
            helper?.rescuesCompleted ||
            0,

          rewardCreated,

          pointsAwarded:
            rewardCreated
              ? rewardPoints
              : 0,

          sosId: alert.sosId,
        },
      );
    }

    return res.json({
      success: true,

      data: alert,

      reward: {
        awarded: rewardCreated,

        points:
          rewardCreated
            ? rewardPoints
            : 0,

        helperId,

        helpPoints:
          helper?.helpPoints || 0,

        rescuesCompleted:
          helper?.rescuesCompleted || 0,
      },
    });
  } catch (error) {
    next(error);
  }
};

// ============================================================
// CANCEL SOS
// PUT /api/sos/:id/cancel
// ============================================================

const cancelSosAlert = async (
  req,
  res,
  next,
) => {
  try {
    const alert =
      await findSosAlertByParam(
        req.params.id,
      );

    if (!alert) {
      return res.status(404).json({
        success: false,
        message: 'SOS Alert not found',
      });
    }

    // ----------------------------------------------------------
    // User can cancel only their own SOS
    // ----------------------------------------------------------

    if (
      alert.userId.toString() !==
        req.user._id.toString() &&
      req.user.role === 'user'
    ) {
      return res.status(403).json({
        success: false,
        message:
          'Not authorized to cancel this alert',
      });
    }

    alert.status = 'CANCELLED';

    alert.resolvedAt =
      new Date();

    await alert.save();

    // ----------------------------------------------------------
    // Socket update
    // ----------------------------------------------------------

    const io =
      req.app.get('socketio');

    if (io) {
      io.to('rescue_team').emit(
        'sos_status_updated',
        alert,
      );

      io.to('admin').emit(
        'sos_status_updated',
        alert,
      );
    }

    return res.json({
      success: true,
      data: alert,
    });
  } catch (error) {
    next(error);
  }
};

const getRescueActivities = async (req, res, next) => {
  try {
    const canViewAllActivities = req.user.role === 'admin';
    const rewards = await HelpReward.find(
      canViewAllActivities ? {} : { helperId: req.user._id },
    )
      .populate('helperId', 'name role')
      .populate('sosId')
      .sort({ rewardedAt: -1 });
    const victimAlerts = await SosAlert.find({
      userId: req.user._id,
      status: { $in: ['RESOLVED', 'RESCUED'] },
    })
      .populate('respondedBy', 'name role')
      .populate('assignedResponder', 'name role')
      .sort({ resolvedAt: -1, updatedAt: -1 });
    const feedbacks = await RescueFeedback.find(
      canViewAllActivities
        ? {}
        : { $or: [{ victimId: req.user._id }, { responderId: req.user._id }] },
    );
    const feedbackBySosId = new Map(
      feedbacks.map((feedback) => [feedback.sosId.toString(), feedback]),
    );

    const toFeedback = (feedback) => feedback
      ? {
          id: feedback._id,
          rating: feedback.rating,
          text: feedback.text,
          submittedAt: feedback.createdAt,
        }
      : null;
    const toActivity = ({ alert, rescuer, points, viewerRole, id }) => ({
      id,
      sosId: alert._id,
      viewerRole,
      rescuer,
      emergencyType: 'SOS',
      identifiedBy: alert.riskReason || `Severity ${alert.severity}`,
      actionsTaken: 'SOS acknowledged and resolved',
      outcome: alert.status,
      victim: { id: alert.userId, name: alert.userName },
      location: alert.location,
      hazard: {
        severity: alert.severity,
        riskLevel: alert.riskLevel,
        riskScore: alert.riskScore,
      },
      completedAt: alert.resolvedAt || alert.updatedAt,
      feedback: toFeedback(feedbackBySosId.get(alert._id.toString())),
      points,
    });

    const responderActivities = rewards
      .filter((reward) => reward.sosId)
      .map((reward) => toActivity({
        alert: reward.sosId,
        rescuer: reward.helperId,
        points: reward.points,
        viewerRole: canViewAllActivities ? 'admin' : 'responder',
        id: reward._id,
      }));
    const victimActivities = victimAlerts.map((alert) => toActivity({
      alert,
      rescuer: alert.respondedBy || alert.assignedResponder || null,
      points: 0,
      viewerRole: 'victim',
      id: alert._id,
    }));

    res.json({
      success: true,
      data: req.user.role === 'rescue_team' || req.user.role === 'admin'
        ? responderActivities
        : victimActivities,
    });
  } catch (error) {
    next(error);
  }
};

const submitRescueFeedback = async (req, res, next) => {
  try {
    const rating = Number(req.body.rating);
    const text = typeof req.body.text === 'string' ? req.body.text.trim() : '';
    if (!Number.isInteger(rating) || rating < 1 || rating > 5) {
      return res.status(400).json({ success: false, message: 'Rating must be an integer from 1 to 5' });
    }
    if (text.length > 2000) {
      return res.status(400).json({ success: false, message: 'Feedback must be 2000 characters or fewer' });
    }

    const alert = await findSosAlertByParam(req.params.id);
    if (!alert ||
        alert.userId.toString() !== req.user._id.toString() ||
        !['RESOLVED', 'RESCUED'].includes(alert.status)) {
      return res.status(404).json({ success: false, message: 'Completed rescue for this victim was not found' });
    }
    const responderId = alert.respondedBy || alert.assignedResponder;
    if (!responderId) {
      return res.status(409).json({ success: false, message: 'This rescue has no assigned responder' });
    }

    const feedback = await RescueFeedback.create({
      sosId: alert._id,
      victimId: req.user._id,
      responderId,
      rating,
      text,
    });
    res.status(201).json({
      success: true,
      data: {
        id: feedback._id,
        rating: feedback.rating,
        text: feedback.text,
        submittedAt: feedback.createdAt,
      },
    });
  } catch (error) {
    if (error?.code === 11000) {
      return res.status(409).json({ success: false, message: 'Feedback has already been submitted for this rescue' });
    }
    next(error);
  }
};

module.exports = {
  createSosAlert,
  getActiveSosAlerts,
  getIncidentDraft,
  acknowledgeSosAlert,
  resolveSosAlert,
  cancelSosAlert,
  getRescueActivities,
  submitRescueFeedback,
};