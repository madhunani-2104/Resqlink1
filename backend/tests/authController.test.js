jest.mock('../src/models/User', () => ({
  findOne: jest.fn(),
  findOneAndUpdate: jest.fn(),
  updateOne: jest.fn(),
  hashPassword: jest.fn(),
}));
jest.mock('../src/services/notificationService', () => ({
  sendEmail: jest.fn(),
  sendSms: jest.fn(),
  isEmailConfigured: jest.fn(),
  isSmsConfigured: jest.fn(),
}));
jest.mock('../src/config/jwt', () => ({
  generateToken: jest.fn(() => 'signed-session-token'),
}));

const crypto = require('crypto');
const bcrypt = require('bcryptjs');
const User = require('../src/models/User');
const {
  sendEmail,
  sendSms,
  isEmailConfigured,
  isSmsConfigured,
} = require('../src/services/notificationService');
const {
  loginUser,
  forgotPassword,
  verifyResetOtp,
  resetPassword,
} = require('../src/controllers/authController');

const createResponse = () => {
  const res = {
    status: jest.fn(),
    json: jest.fn(),
  };
  res.status.mockReturnValue(res);
  res.json.mockReturnValue(res);
  return res;
};

const createQuery = (result) => ({
  select: jest.fn(() => createQuery(result)),
  then: (resolve, reject) => Promise.resolve(result).then(resolve, reject),
});

const createNext = () => jest.fn();

const matchesMongoFilter = (document, filter) =>
  Object.entries(filter).every(([key, condition]) => {
    if (key === '$or') {
      return condition.some((clause) => matchesMongoFilter(document, clause));
    }

    const exists =
      Object.prototype.hasOwnProperty.call(document, key) &&
      document[key] !== undefined;
    const value = document[key];

    if (
      condition &&
      typeof condition === 'object' &&
      !Array.isArray(condition) &&
      !(condition instanceof Date)
    ) {
      return Object.entries(condition).every(([operator, expected]) => {
        switch (operator) {
          case '$exists':
            return exists === expected;
          case '$in':
            return expected.includes(value);
          case '$gt':
            return value > expected;
          case '$gte':
            return value >= expected;
          case '$lt':
            return value < expected;
          case '$lte':
            return value <= expected;
          default:
            return false;
        }
      });
    }

    return value instanceof Date && condition instanceof Date
      ? value.getTime() === condition.getTime()
      : value === condition;
  });

const applyMongoUpdate = (document, update) => {
  for (const [key, value] of Object.entries(update.$set || {})) {
    document[key] = value;
  }
  for (const key of Object.keys(update.$unset || {})) {
    delete document[key];
  }
  for (const [key, value] of Object.entries(update.$inc || {})) {
    document[key] = (document[key] || 0) + value;
  }
};

const installMemoryUserStore = (user) => {
  const users = [user];
  User.findOne.mockImplementation((filter) =>
    createQuery(users.find((candidate) => matchesMongoFilter(candidate, filter)) || null),
  );
  User.findOneAndUpdate.mockImplementation(async (filter, update) => {
    const match = users.find((candidate) => matchesMongoFilter(candidate, filter));
    if (!match) return null;
    applyMongoUpdate(match, update);
    return match;
  });
  User.updateOne.mockImplementation(async (filter, update) => {
    const match = users.find((candidate) => matchesMongoFilter(candidate, filter));
    if (!match) return { matchedCount: 0 };
    applyMongoUpdate(match, update);
    return { matchedCount: 1 };
  });
  User.hashPassword.mockImplementation((password) => bcrypt.hash(password, 4));
  user.matchPassword = function (password) {
    return bcrypt.compare(password, this.password);
  };
  user.save = jest.fn().mockResolvedValue(user);
};

const createStoredUser = async (overrides = {}) => ({
  _id: 'user-id',
  name: 'Test User',
  email: 'user@example.test',
  phone: '+919876543210',
  role: 'user',
  isActive: true,
  password: await bcrypt.hash('old-password', 4),
  ...overrides,
});

describe('password recovery', () => {
  beforeEach(() => {
    jest.clearAllMocks();
    process.env.JWT_SECRET = 'test-jwt-secret-for-auth-controller';
    isEmailConfigured.mockReturnValue(true);
    isSmsConfigured.mockReturnValue(true);
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  it('authenticates using a normalized mobile number', async () => {
    const user = {
      _id: 'user-id',
      name: 'Test User',
      email: 'user@example.test',
      phone: '+919876543210',
      role: 'user',
      isActive: true,
      matchPassword: jest.fn().mockResolvedValue(true),
      save: jest.fn().mockResolvedValue(),
    };
    User.findOne.mockResolvedValue(user);
    const res = createResponse();

    await loginUser(
      { body: { identifier: '9876543210', password: 'correct-password' } },
      res,
      createNext(),
    );

    expect(User.findOne).toHaveBeenCalledWith({
      phone: {
        $in: [
          '+919876543210',
          '9876543210',
          '919876543210',
          '00919876543210',
          '09876543210',
        ],
      },
    });
    expect(user.matchPassword).toHaveBeenCalledWith('correct-password');
    expect(user.save).toHaveBeenCalled();
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      success: true,
      data: expect.objectContaining({ token: 'signed-session-token' }),
    }));
  });

  it('acknowledges an unknown account without disclosing whether it exists', async () => {
    User.findOne.mockReturnValue(createQuery(null));
    const res = createResponse();

    await forgotPassword({ body: { identifier: 'unknown@example.test' } }, res, createNext());

    expect(res.status).toHaveBeenCalledWith(202);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      requestReceived: true,
      deliveryStatus: 'not_confirmed',
      message: expect.not.stringContaining('accepted'),
      channel: 'email',
      maskedDestination: 'u***@e***.test',
    }));
    expect(sendEmail).not.toHaveBeenCalled();
  });

  it('stores only an OTP hash and requests provider submission for a known email', async () => {
    const user = {
      _id: 'user-id',
      email: 'user@example.test',
      phone: '+919876543210',
      isActive: true,
    };
    User.findOne.mockReturnValue(createQuery(user));
    User.findOneAndUpdate.mockResolvedValue(user);
    sendEmail.mockResolvedValue({ provider: 'resend', id: 'accepted-id' });
    const res = createResponse();

    await forgotPassword({ body: { email: 'USER@example.test' } }, res, createNext());

    const [, update] = User.findOneAndUpdate.mock.calls[0];
    const code = sendEmail.mock.calls[0][0].text.match(/\b\d{6}\b/)[0];
    const expectedHash = crypto
      .createHmac('sha256', process.env.JWT_SECRET)
      .update(`user-id:${code}`)
      .digest('hex');
    expect(update.$set.resetPasswordToken).toBe(expectedHash);
    expect(update.$set.resetPasswordToken).not.toContain(code);
    expect(update.$set.resetPasswordExpire.getTime()).toBeGreaterThan(Date.now());
    expect(sendEmail).toHaveBeenCalledWith(expect.objectContaining({
      to: user.email,
      subject: 'ResQ password recovery code',
    }));
    expect(res.status).toHaveBeenCalledWith(202);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      requestReceived: true,
      message: expect.stringContaining('does not confirm delivery'),
    }));
  });

  it('submits a recovery OTP to the registered Indian mobile through Twilio', async () => {
    const user = await createStoredUser();
    installMemoryUserStore(user);
    sendSms.mockResolvedValue({
      provider: 'twilio',
      id: 'sms-provider-id',
      status: 'queued',
    });
    const res = createResponse();

    await forgotPassword({ body: { identifier: '9876543210' } }, res, createNext());

    expect(sendSms).toHaveBeenCalledWith({
      to: user.phone,
      body: expect.stringMatching(/^\s*Your ResQ password recovery code is \d{6}\./),
    });
    expect(user.resetPasswordToken).not.toBe(
      sendSms.mock.calls[0][0].body.match(/\b\d{6}\b/)[0],
    );
    expect(res.status).toHaveBeenCalledWith(202);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      channel: 'sms',
      deliveryStatus: 'not_confirmed',
    }));
  });

  it('enforces a resend cooldown for a registered account', async () => {
    const user = await createStoredUser();
    installMemoryUserStore(user);
    sendEmail.mockResolvedValue({ provider: 'resend', id: 'email-provider-id' });
    const firstResponse = createResponse();
    const secondResponse = createResponse();

    await forgotPassword(
      { body: { identifier: user.email } },
      firstResponse,
      createNext(),
    );
    await forgotPassword(
      { body: { identifier: user.email } },
      secondResponse,
      createNext(),
    );

    expect(sendEmail).toHaveBeenCalledTimes(1);
    expect(secondResponse.status).toHaveBeenCalledWith(202);
    expect(secondResponse.json).toHaveBeenCalledWith(expect.objectContaining({
      resendAfterSeconds: 60,
    }));
  });

  it('does not attempt delivery when the selected provider is unconfigured', async () => {
    isSmsConfigured.mockReturnValue(false);
    const res = createResponse();

    await forgotPassword({ body: { phone: '+919876543210' } }, res, createNext());

    expect(res.status).toHaveBeenCalledWith(502);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      success: false,
      message: expect.stringContaining('TWILIO_ACCOUNT_SID'),
    }));
    expect(User.findOne).not.toHaveBeenCalled();
    expect(sendSms).not.toHaveBeenCalled();
  });

  it('reports the exact required Resend settings when email OTP delivery is unconfigured', async () => {
    isEmailConfigured.mockReturnValue(false);
    const res = createResponse();

    await forgotPassword(
      { body: { identifier: 'user@example.test' } },
      res,
      createNext(),
    );

    expect(res.status).toHaveBeenCalledWith(502);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      success: false,
      message: expect.stringContaining(
        'RESEND_API_KEY and RESEND_FROM_EMAIL',
      ),
    }));
    expect(User.findOne).not.toHaveBeenCalled();
    expect(sendEmail).not.toHaveBeenCalled();
  });

  it('returns a generic acknowledgement and clears an OTP when email submission fails', async () => {
    const user = {
      _id: 'user-id',
      email: 'user@example.test',
      phone: '+919876543210',
      isActive: true,
    };
    User.findOne.mockReturnValue(createQuery(user));
    User.findOneAndUpdate.mockResolvedValue(user);
    sendEmail.mockRejectedValue(new Error('provider unavailable'));
    User.updateOne.mockResolvedValue({ matchedCount: 1 });
    const res = createResponse();

    await forgotPassword({ body: { identifier: user.email } }, res, createNext());

    expect(User.updateOne).toHaveBeenCalledWith(
      expect.objectContaining({ _id: user._id }),
      expect.objectContaining({
        $unset: expect.objectContaining({
          resetPasswordToken: 1,
          resetPasswordLastSentAt: 1,
        }),
      }),
    );
    expect(res.status).toHaveBeenCalledWith(202);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      requestReceived: true,
      deliveryStatus: 'not_confirmed',
      message: expect.not.stringContaining('accepted'),
    }));
  });

  it('verifies a valid OTP once and issues a hashed reset grant', async () => {
    const user = { _id: 'user-id', isActive: true };
    const otp = '045123';
    const token = 'a'.repeat(64);
    User.findOne.mockResolvedValue(user);
    User.findOneAndUpdate.mockResolvedValue(user);
    const randomBytes = jest.spyOn(crypto, 'randomBytes').mockReturnValue(Buffer.from(token, 'hex'));
    const res = createResponse();

    await verifyResetOtp(
      { body: { identifier: 'user@example.test', otp } },
      res,
      createNext(),
    );

    const [filter, update] = User.findOneAndUpdate.mock.calls[0];
    const expectedOtpHash = crypto
      .createHmac('sha256', process.env.JWT_SECRET)
      .update(`${user._id}:${otp}`)
      .digest('hex');
    expect(filter.resetPasswordToken).toBe(expectedOtpHash);
    expect(update.$set.passwordResetGrantHash).toBe(
      crypto.createHash('sha256').update(token).digest('hex'),
    );
    expect(update.$unset.resetPasswordToken).toBe(1);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      success: true,
      data: expect.objectContaining({ resetToken: token }),
    }));
    randomBytes.mockRestore();
  });

  it('increments OTP attempts and does not issue a grant for invalid codes', async () => {
    const user = { _id: 'user-id', isActive: true };
    User.findOne.mockResolvedValue(user);
    User.findOneAndUpdate.mockResolvedValue(null);
    User.updateOne.mockResolvedValue({ matchedCount: 1 });
    const res = createResponse();

    await verifyResetOtp(
      { body: { identifier: 'user@example.test', otp: '111111' } },
      res,
      createNext(),
    );

    expect(User.updateOne).toHaveBeenCalledWith(
      expect.objectContaining({ _id: user._id }),
      { $inc: { resetPasswordAttempts: 1 } },
    );
    expect(res.status).toHaveBeenCalledWith(400);
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      success: false,
      message: 'Invalid or expired recovery code.',
    }));
  });

  it('hashes the new password and consumes the one-use reset grant', async () => {
    User.hashPassword.mockResolvedValue('bcrypt-password-hash');
    User.updateOne.mockResolvedValue({ matchedCount: 1 });
    const res = createResponse();

    await resetPassword(
      {
        body: {
          identifier: 'user@example.test',
          resetToken: 'b'.repeat(64),
          newPassword: 'new-password',
        },
      },
      res,
      createNext(),
    );

    expect(User.hashPassword).toHaveBeenCalledWith('new-password');
    expect(User.updateOne).toHaveBeenCalledWith(
      expect.objectContaining({
        email: 'user@example.test',
        passwordResetGrantHash: crypto
          .createHash('sha256')
          .update('b'.repeat(64))
          .digest('hex'),
      }),
      expect.objectContaining({
        $set: { password: 'bcrypt-password-hash' },
        $unset: expect.objectContaining({
          passwordResetGrantHash: 1,
          resetPasswordToken: 1,
        }),
      }),
    );
    expect(res.json).toHaveBeenCalledWith(expect.objectContaining({
      success: true,
      message: 'Password reset successful. You can now log in.',
    }));
  });

  it('completes email recovery, rejects reuse, and allows login with the new password', async () => {
    const user = await createStoredUser();
    installMemoryUserStore(user);
    sendEmail.mockResolvedValue({ provider: 'resend', id: 'email-provider-id' });

    const recoveryResponse = createResponse();
    const requestStartedAt = Date.now();
    await forgotPassword(
      { body: { identifier: user.email } },
      recoveryResponse,
      createNext(),
    );

    const otp = sendEmail.mock.calls[0][0].text.match(/\b\d{6}\b/)[0];
    const expiryMilliseconds = user.resetPasswordExpire.getTime() - requestStartedAt;
    expect(expiryMilliseconds).toBeGreaterThan(4 * 60 * 1000);
    expect(expiryMilliseconds).toBeLessThanOrEqual(5 * 60 * 1000);
    expect(user.resetPasswordToken).not.toBe(otp);

    const verificationResponse = createResponse();
    await verifyResetOtp(
      { body: { identifier: user.email, otp } },
      verificationResponse,
      createNext(),
    );
    const resetToken = verificationResponse.json.mock.calls[0][0].data.resetToken;
    expect(user.resetPasswordToken).toBeUndefined();
    expect(user.passwordResetGrantHash).toBe(
      crypto.createHash('sha256').update(resetToken).digest('hex'),
    );

    const reusedOtpResponse = createResponse();
    await verifyResetOtp(
      { body: { identifier: user.email, otp } },
      reusedOtpResponse,
      createNext(),
    );
    expect(reusedOtpResponse.status).toHaveBeenCalledWith(400);

    const resetResponse = createResponse();
    await resetPassword(
      {
        body: {
          identifier: user.email,
          resetToken,
          newPassword: 'new-password',
        },
      },
      resetResponse,
      createNext(),
    );
    expect(resetResponse.json).toHaveBeenCalledWith(expect.objectContaining({
      success: true,
    }));
    expect(user.passwordResetGrantHash).toBeUndefined();

    const newPasswordLogin = createResponse();
    await loginUser(
      { body: { identifier: '9876543210', password: 'new-password' } },
      newPasswordLogin,
      createNext(),
    );
    expect(newPasswordLogin.json).toHaveBeenCalledWith(expect.objectContaining({
      success: true,
    }));

    const oldPasswordLogin = createResponse();
    await loginUser(
      { body: { identifier: user.email, password: 'old-password' } },
      oldPasswordLogin,
      createNext(),
    );
    expect(oldPasswordLogin.status).toHaveBeenCalledWith(401);
  });

  it('rejects an expired OTP without creating a reset grant', async () => {
    const otp = '012345';
    const user = await createStoredUser({
      resetPasswordToken: crypto
        .createHmac('sha256', process.env.JWT_SECRET)
        .update(`user-id:${otp}`)
        .digest('hex'),
      resetPasswordExpire: new Date(Date.now() - 1),
      resetPasswordAttempts: 0,
    });
    installMemoryUserStore(user);
    const res = createResponse();

    await verifyResetOtp(
      { body: { identifier: user.email, otp } },
      res,
      createNext(),
    );

    expect(res.status).toHaveBeenCalledWith(400);
    expect(user.passwordResetGrantHash).toBeUndefined();
    expect(user.resetPasswordAttempts).toBe(0);
  });

  it('stops OTP verification after five incorrect attempts', async () => {
    const user = await createStoredUser({
      resetPasswordToken: 'stored-otp-hash',
      resetPasswordExpire: new Date(Date.now() + 5 * 60 * 1000),
      resetPasswordAttempts: 0,
    });
    installMemoryUserStore(user);

    for (let attempt = 0; attempt < 6; attempt += 1) {
      const res = createResponse();
      await verifyResetOtp(
        { body: { identifier: user.email, otp: '111111' } },
        res,
        createNext(),
      );
      expect(res.status).toHaveBeenCalledWith(400);
    }

    expect(user.resetPasswordAttempts).toBe(5);
    expect(user.passwordResetGrantHash).toBeUndefined();
  });
});
