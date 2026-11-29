const express = require('express');
const router = express.Router();
const {
  registerUser,
  loginUser,
  rescueRegister,
  rescueLogin,
  forgotPassword,
  verifyResetOtp,
  resetPassword,
  getMe,
} = require('../controllers/authController');
const { protect } = require('../middleware/authMiddleware');
const { body } = require('express-validator');
const { validateRequest } = require('../middleware/validationMiddleware');
const { normalizeIndianPhone } = require('../utils/phoneUtils');
const {
  passwordRecoveryRequestLimiter,
  passwordRecoveryVerificationLimiter,
} = require('../middleware/authRateLimitMiddleware');

const emailField = body('email')
  .isString()
  .trim()
  .isEmail()
  .withMessage('A valid email address is required.');
const passwordField = body('password')
  .isString()
  .isLength({ min: 6, max: 128 })
  .withMessage('Password must be between 6 and 128 characters.');
const phoneField = body('phone')
  .isString()
  .custom((value) => normalizeIndianPhone(value) !== null)
  .withMessage('Enter a valid Indian mobile number.');
const identifierField = body('identifier')
  .custom((value, { req }) => {
    const identifier = value ?? req.body.email ?? req.body.phone;
    if (typeof identifier !== 'string') return false;
    const normalized = identifier.trim();
    return (
      /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalized) ||
      normalizeIndianPhone(normalized) !== null
    );
  })
  .withMessage('Enter a valid email address or Indian mobile number.');
const nameField = body('name')
  .isString()
  .trim()
  .isLength({ min: 2, max: 100 })
  .withMessage('Name must be between 2 and 100 characters.');

router.post(
  '/register',
  emailField,
  passwordField,
  phoneField,
  nameField,
  validateRequest,
  registerUser
);
router.post('/login', identifierField, passwordField, validateRequest, loginUser);
router.post(
  '/rescue-register',
  emailField,
  passwordField,
  phoneField,
  nameField,
  body('accessCode').isString().notEmpty(),
  validateRequest,
  rescueRegister
);
router.post(
  '/rescue-login',
  identifierField,
  passwordField,
  validateRequest,
  rescueLogin
);
router.post(
  '/forgot-password',
  passwordRecoveryRequestLimiter,
  identifierField,
  validateRequest,
  forgotPassword
);
router.post(
  '/verify-reset-otp',
  passwordRecoveryVerificationLimiter,
  identifierField,
  body('otp')
    .isString()
    .matches(/^\d{6}$/)
    .withMessage('Enter a valid six-digit code.'),
  validateRequest,
  verifyResetOtp
);
router.post(
  '/reset-password',
  identifierField,
  body('resetToken')
    .custom((value, { req }) =>
      (typeof req.body.resetToken === 'string' &&
        /^[a-f\d]{64}$/i.test(req.body.resetToken)) ||
      (typeof req.body.resetCode === 'string' &&
        /^\d{6}$/.test(req.body.resetCode))
    )
    .withMessage('A verified recovery code is required.'),
  body('newPassword')
    .isString()
    .isLength({ min: 6, max: 128 })
    .withMessage('Password must be between 6 and 128 characters.'),
  validateRequest,
  resetPassword,
);
router.get('/me', protect, getMe);

module.exports = router;
