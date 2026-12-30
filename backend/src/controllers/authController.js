const User = require('../models/User');
const crypto = require('crypto');
const { generateToken } = require('../config/jwt');
const {
  sendEmail,
  sendSms,
  isEmailConfigured,
  isSmsConfigured,
} = require('../services/notificationService');
const { normalizeIndianPhone } = require('../utils/phoneUtils');
const logger = require('../config/logger');

const RESCUE_ACCESS_CODE = process.env.RESCUE_TEAM_ACCESS_CODE;
const ADMIN_ACCESS_CODE = process.env.ADMIN_ACCESS_CODE;
const OTP_TTL_MS = 5 * 60 * 1000;
const OTP_RESEND_COOLDOWN_MS = 60 * 1000;
const OTP_MAX_ATTEMPTS = 5;
const RESET_GRANT_TTL_MS = 10 * 60 * 1000;
const RECOVERY_ACKNOWLEDGEMENT =
  'If an account exists for this contact, a recovery code may arrive. This response does not confirm delivery.';

const getIdentifierDetails = (rawIdentifier) => {
  if (typeof rawIdentifier !== 'string') return null;

  const identifier = rawIdentifier.trim();
  if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(identifier)) {
    const email = identifier.toLowerCase();
    return { channel: 'email', value: email, query: { email } };
  }

  const phone = normalizeIndianPhone(identifier);
  if (!phone) return null;

  const nationalNumber = phone.slice(3);
  const phoneNumbers = [
    phone,
    nationalNumber,
    `91${nationalNumber}`,
    `0091${nationalNumber}`,
    `0${nationalNumber}`,
  ];
  return {
    channel: 'sms',
    value: phone,
    query: { phone: { $in: phoneNumbers } },
  };
};

const getRequestIdentifier = (body) =>
  body.identifier ?? body.email ?? body.phone;

const hashOtp = (userId, otp) =>
  crypto
    .createHmac('sha256', process.env.JWT_SECRET)
    .update(`${userId}:${otp}`)
    .digest('hex');

const hashResetGrant = (token) =>
  crypto.createHash('sha256').update(token).digest('hex');

const maskDestination = ({ channel, value }) => {
  if (channel === 'sms') return `******${value.slice(-4)}`;

  const [localPart, domain] = value.split('@');
  const [domainName, ...domainSuffix] = domain.split('.');
  return `${localPart[0]}***@${domainName[0]}***.${domainSuffix.join('.')}`;
};

const invalidRecoveryResponse = (res) =>
  res.status(400).json({
    success: false,
    message: 'Invalid or expired recovery code.',
  });

const clearRecoveryFields = {
  resetPasswordToken: 1,
  resetPasswordExpire: 1,
  resetPasswordAttempts: 1,
  resetPasswordLastSentAt: 1,
  passwordResetGrantHash: 1,
  passwordResetGrantExpire: 1,
};

const formatAuthUser = (user) => ({
  _id: user._id,
  name: user.name,
  email: user.email,
  phone: user.phone,
  role: user.role,
  meshId: user.meshId,
  emergencyContacts: user.emergencyContacts,
  medicalInfo: user.medicalInfo,
  helpPoints: user.helpPoints || 0,
  rescuesCompleted: user.rescuesCompleted || 0,
  token: generateToken(user._id),
});

// @desc    Register a new user
// @route   POST /api/auth/register
// @access  Public
const registerUser = async (req, res, next) => {
  try {
    const {
      name,
      password,
      role = 'user',
      accessCode,
    } = req.body;
    const email = req.body.email.trim().toLowerCase();
    const phone = normalizeIndianPhone(req.body.phone);

    if (!['user', 'admin'].includes(role)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid registration role',
      });
    }

    if (role === 'admin' && (!accessCode || accessCode !== ADMIN_ACCESS_CODE)) {
      return res.status(403).json({
        success: false,
        message: 'Valid admin access code is required',
      });
    }

    const phoneDetails = getIdentifierDetails(phone);
    const userExists = await User.findOne({
      $or: [{ email }, phoneDetails.query],
    });
    if (userExists) {
      return res.status(409).json({
        success: false,
        message: 'User already exists with this email or phone number',
      });
    }

    const meshId = `RESQ-${Math.random().toString(36).substring(2, 8).toUpperCase()}`;

    const user = await User.create({
      name,
      email,
      phone,
      password,
      role,
      meshId,
    });

    if (user) {
      res.status(201).json({
        success: true,
        data: formatAuthUser(user),
      });
    } else {
      res.status(400).json({ success: false, message: 'Invalid user data' });
    }
  } catch (error) {
    if (error.code === 11000) {
      return res.status(409).json({
        success: false,
        message: 'User already exists with this email or phone number',
      });
    }
    next(error);
  }
};

// @desc    Auth user & get token
// @route   POST /api/auth/login
// @access  Public
const loginUser = async (req, res, next) => {
  try {
    const identifier = getIdentifierDetails(getRequestIdentifier(req.body));
    const { password } = req.body;

    if (!identifier) {
      return res.status(400).json({
        success: false,
        message: 'Enter a valid email address or Indian mobile number.',
      });
    }

    const user = await User.findOne(identifier.query);
    if (user && user.isActive && (await user.matchPassword(password))) {
      user.isOnline = true;
      await user.save();

      res.json({
        success: true,
        data: formatAuthUser(user),
      });
    } else {
      res.status(401).json({ success: false, message: 'Invalid credentials.' });
    }
  } catch (error) {
    next(error);
  }
};

// @desc    Register a rescue team account with an access code
// @route   POST /api/auth/rescue-register
// @access  Public
const rescueRegister = async (req, res, next) => {
  try {
    const {
      name,
      password,
      accessCode,
    } = req.body;
    const email = req.body.email.trim().toLowerCase();
    const phone = normalizeIndianPhone(req.body.phone);

    if (!accessCode || accessCode !== RESCUE_ACCESS_CODE) {
      return res.status(403).json({ success: false, message: 'Invalid rescue team access code' });
    }

    const phoneDetails = getIdentifierDetails(phone);
    const userExists = await User.findOne({
      $or: [{ email }, phoneDetails.query],
    });
    if (userExists) {
      return res.status(409).json({
        success: false,
        message: 'User already exists with this email or phone number',
      });
    }

    const meshId = `TEAM-${Math.random().toString(36).substring(2, 8).toUpperCase()}`;

    const user = await User.create({
      name,
      email,
      phone,
      password,
      role: 'rescue_team',
      meshId,
    });

    res.status(201).json({ success: true, data: formatAuthUser(user) });
  } catch (error) {
    if (error.code === 11000) {
      return res.status(409).json({
        success: false,
        message: 'User already exists with this email or phone number',
      });
    }
    next(error);
  }
};

// @desc    Auth rescue team user & get token
// @route   POST /api/auth/rescue-login
// @access  Public
const rescueLogin = async (req, res, next) => {
  try {
    const identifier = getIdentifierDetails(getRequestIdentifier(req.body));
    const { password } = req.body;

    if (!identifier) {
      return res.status(400).json({
        success: false,
        message: 'Enter a valid email address or Indian mobile number.',
      });
    }

    const user = await User.findOne(identifier.query);
    if (!user || !user.isActive || user.role !== 'rescue_team' || !(await user.matchPassword(password))) {
      return res.status(401).json({ success: false, message: 'Invalid rescue team credentials.' });
    }

    user.isOnline = true;
    await user.save();

    res.json({ success: true, data: formatAuthUser(user) });
  } catch (error) {
    next(error);
  }
};

// @desc    Forgot Password - Reset trigger
// @route   POST /api/auth/forgot-password
// @access  Public
const forgotPassword = async (req, res, next) => {
  try {
    const identifier = getIdentifierDetails(getRequestIdentifier(req.body));
    if (!identifier) {
      return res.status(400).json({
        success: false,
        message: 'Enter a valid email address or Indian mobile number.',
      });
    }

    const providerConfigured =
      identifier.channel === 'email' ? isEmailConfigured() : isSmsConfigured();
    if (!providerConfigured) {
      const requiredVariables =
        identifier.channel === 'email'
          ? 'RESEND_API_KEY and RESEND_FROM_EMAIL'
          : 'TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, and a Twilio sender';
      return res.status(502).json({
        success: false,
        message: `Password recovery delivery is not configured. Set ${requiredVariables} on the backend.`,
      });
    }

    const now = new Date();
    const user = await User.findOne(identifier.query).select(
      '+resetPasswordLastSentAt'
    );

    if (user?.isActive) {
      const otp = crypto.randomInt(0, 1000000).toString().padStart(6, '0');
      const otpHash = hashOtp(user._id, otp);
      const resendAllowedAt = new Date(now.getTime() - OTP_RESEND_COOLDOWN_MS);
      const recoveryRequest = await User.findOneAndUpdate(
        {
          _id: user._id,
          $or: [
            { resetPasswordLastSentAt: { $exists: false } },
            { resetPasswordLastSentAt: { $lte: resendAllowedAt } },
          ],
        },
        {
          $set: {
            resetPasswordToken: otpHash,
            resetPasswordExpire: new Date(now.getTime() + OTP_TTL_MS),
            resetPasswordAttempts: 0,
            resetPasswordLastSentAt: now,
          },
          $unset: {
            passwordResetGrantHash: 1,
            passwordResetGrantExpire: 1,
          },
        },
        { new: false }
      );

      if (recoveryRequest) {
        try {
          if (identifier.channel === 'email') {
            await sendEmail({
              to: user.email,
              subject: 'ResQ password recovery code',
              text: `Your ResQ password recovery code is ${otp}. It expires in 5 minutes. If you did not request this, ignore this email.`,
            });
          } else {
            await sendSms({
              to: user.phone,
              body: `Your ResQ password recovery code is ${otp}. It expires in 5 minutes. Do not share it.`,
            });
          }
        } catch (error) {
          await User.updateOne(
            { _id: user._id, resetPasswordToken: otpHash },
            {
              $unset: {
                resetPasswordToken: 1,
                resetPasswordExpire: 1,
                resetPasswordAttempts: 1,
                resetPasswordLastSentAt: 1,
              },
            }
          );
          logger.warn(
            `[AUTH] Recovery code submission failed (${error.code || error.name || 'provider error'}; HTTP ${error.status || 'unavailable'}${error.providerCode ? `; provider code ${error.providerCode}` : ''}${error.providerMessage ? `; detail: ${error.providerMessage}` : ''}).`
          );
        }
      }
    }

    return res.status(202).json({
      requestReceived: true,
      deliveryStatus: 'not_confirmed',
      message: RECOVERY_ACKNOWLEDGEMENT,
      channel: identifier.channel,
      maskedDestination: maskDestination(identifier),
      resendAfterSeconds: OTP_RESEND_COOLDOWN_MS / 1000,
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Verify a password-recovery OTP and issue a one-use reset grant
// @route   POST /api/auth/verify-reset-otp
// @access  Public
const verifyResetOtp = async (req, res, next) => {
  try {
    const identifier = getIdentifierDetails(getRequestIdentifier(req.body));
    if (!identifier) return invalidRecoveryResponse(res);

    const user = await User.findOne(identifier.query);
    if (!user?.isActive) return invalidRecoveryResponse(res);

    const otpHash = hashOtp(user._id, req.body.otp);
    const now = new Date();
    const resetToken = crypto.randomBytes(32).toString('hex');
    const updatedUser = await User.findOneAndUpdate(
      {
        _id: user._id,
        resetPasswordToken: otpHash,
        resetPasswordExpire: { $gt: now },
        $or: [
          { resetPasswordAttempts: { $lt: OTP_MAX_ATTEMPTS } },
          { resetPasswordAttempts: { $exists: false } },
        ],
      },
      {
        $set: {
          passwordResetGrantHash: hashResetGrant(resetToken),
          passwordResetGrantExpire: new Date(now.getTime() + RESET_GRANT_TTL_MS),
        },
        $unset: {
          resetPasswordToken: 1,
          resetPasswordExpire: 1,
          resetPasswordAttempts: 1,
        },
      },
      { new: false }
    );

    if (!updatedUser) {
      await User.updateOne(
        {
          _id: user._id,
          resetPasswordToken: { $exists: true },
          resetPasswordExpire: { $gt: now },
          $or: [
            { resetPasswordAttempts: { $lt: OTP_MAX_ATTEMPTS } },
            { resetPasswordAttempts: { $exists: false } },
          ],
        },
        { $inc: { resetPasswordAttempts: 1 } }
      );
      return invalidRecoveryResponse(res);
    }

    return res.json({
      success: true,
      message: 'Recovery code verified.',
      data: {
        resetToken,
        expiresInSeconds: RESET_GRANT_TTL_MS / 1000,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Reset a password using a one-use grant (or a legacy OTP)
// @route   POST /api/auth/reset-password
// @access  Public
const resetPassword = async (req, res, next) => {
  try {
    const identifier = getIdentifierDetails(getRequestIdentifier(req.body));
    if (!identifier) return invalidRecoveryResponse(res);

    const { resetToken, resetCode, newPassword } = req.body;
    const now = new Date();
    let updateFilter = identifier.query;

    if (resetToken) {
      updateFilter = {
        ...updateFilter,
        passwordResetGrantHash: hashResetGrant(resetToken),
        passwordResetGrantExpire: { $gt: now },
      };
    } else {
      const user = await User.findOne(identifier.query);
      if (!user?.isActive) return invalidRecoveryResponse(res);
      updateFilter = {
        ...updateFilter,
        _id: user._id,
        resetPasswordToken: hashOtp(user._id, resetCode),
        resetPasswordExpire: { $gt: now },
        $or: [
          { resetPasswordAttempts: { $lt: OTP_MAX_ATTEMPTS } },
          { resetPasswordAttempts: { $exists: false } },
        ],
      };
    }

    const passwordHash = await User.hashPassword(newPassword);
    const result = await User.updateOne(
      updateFilter,
      {
        $set: { password: passwordHash },
        $unset: clearRecoveryFields,
      }
    );

    if (result.matchedCount === 0) {
      if (resetCode) {
        const user = await User.findOne(identifier.query);
        if (user) {
          await User.updateOne(
            {
              _id: user._id,
              resetPasswordToken: { $exists: true },
              resetPasswordExpire: { $gt: now },
              $or: [
                { resetPasswordAttempts: { $lt: OTP_MAX_ATTEMPTS } },
                { resetPasswordAttempts: { $exists: false } },
              ],
            },
            { $inc: { resetPasswordAttempts: 1 } }
          );
        }
      }
      return invalidRecoveryResponse(res);
    }

    return res.json({
      success: true,
      message: 'Password reset successful. You can now log in.',
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Get current user profile
// @route   GET /api/auth/me
// @access  Private
const getMe = async (req, res, next) => {
  try {
    const user = await User.findById(req.user._id).select(
      '-password -resetPasswordToken -resetPasswordExpire'
    );
    res.json({ success: true, data: user });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  registerUser,
  loginUser,
  rescueRegister,
  rescueLogin,
  forgotPassword,
  verifyResetOtp,
  resetPassword,
  getMe,
};
