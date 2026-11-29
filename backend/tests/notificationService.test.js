const { sendEmail, sendSms } = require('../src/services/notificationService');

const originalEnv = {};
const originalFetch = global.fetch;

beforeEach(() => {
  for (const key of [
    'RESEND_API_KEY',
    'RESEND_FROM_EMAIL',
    'TWILIO_ACCOUNT_SID',
    'TWILIO_AUTH_TOKEN',
    'TWILIO_FROM_NUMBER',
    'TWILIO_MESSAGING_SERVICE_SID',
  ]) {
    originalEnv[key] = process.env[key];
  }
  process.env.RESEND_API_KEY = 'test-resend-key';
  process.env.RESEND_FROM_EMAIL = 'alerts@example.test';
  process.env.TWILIO_ACCOUNT_SID = 'AC00000000000000000000000000000000';
  process.env.TWILIO_AUTH_TOKEN = 'test-twilio-token';
  process.env.TWILIO_FROM_NUMBER = '+15005550006';
  delete process.env.TWILIO_MESSAGING_SERVICE_SID;
  global.fetch = jest.fn();
});

afterEach(() => {
  for (const [key, value] of Object.entries(originalEnv)) {
    if (value === undefined) delete process.env[key];
    else process.env[key] = value;
  }
  global.fetch = originalFetch;
});

describe('notification providers', () => {
  it('only reports an email accepted when Resend returns an id', async () => {
    global.fetch.mockResolvedValue({
      ok: true,
      json: async () => ({ id: 'email-provider-id' }),
    });

    await expect(sendEmail({
      to: 'user@example.test',
      subject: 'Recovery',
      text: 'Code',
    })).resolves.toMatchObject({ provider: 'resend', id: 'email-provider-id', status: 'accepted' });

    global.fetch.mockResolvedValue({
      ok: false,
      status: 422,
      json: async () => ({
        name: 'validation_error',
        message: 'invalid sender',
      }),
    });
    await expect(sendEmail({
      to: 'user@example.test',
      subject: 'Recovery',
      text: 'Code',
    })).rejects.toMatchObject({
      message: 'Email provider rejected the submission.',
      status: 422,
      providerCode: 'validation_error',
    });
  });

  it('normalizes Indian numbers and does not report rejected Twilio requests as accepted', async () => {
    global.fetch.mockResolvedValue({
      ok: true,
      json: async () => ({ sid: 'SM-provider-id', status: 'queued' }),
    });

    await expect(sendSms({
      to: '98765 43210',
      body: 'Emergency',
    })).resolves.toMatchObject({ provider: 'twilio', status: 'queued' });
    expect(global.fetch.mock.calls[0][1].body).toContain('To=%2B919876543210');

    global.fetch.mockResolvedValue({
      ok: false,
      status: 400,
      json: async () => ({ message: 'rejected', code: 21606 }),
    });
    await expect(sendSms({
      to: '+91 98765 43210',
      body: 'Emergency',
    })).rejects.toMatchObject({
      message: 'SMS provider rejected the submission.',
      status: 400,
      providerCode: '21606',
    });
  });

  it('handles malformed provider response bodies as rejection', async () => {
    global.fetch.mockResolvedValue({
      ok: true,
      json: async () => null,
    });

    await expect(sendEmail({
      to: 'user@example.test',
      subject: 'Recovery',
      text: 'Code',
    })).rejects.toMatchObject({
      code: 'EMAIL_PROVIDER_REJECTED',
    });
  });

  it('rejects invalid Indian numbers before calling Twilio', async () => {
    await expect(sendSms({ to: '5550100', body: 'Emergency' }))
      .rejects.toThrow('SMS recipient must be a valid Indian mobile number.');
    expect(global.fetch).not.toHaveBeenCalled();
  });

  it('fails explicitly when an email provider is not configured', async () => {
    delete process.env.RESEND_API_KEY;
    await expect(sendEmail({
      to: 'user@example.test',
      subject: 'Recovery',
      text: 'Code',
    })).rejects.toThrow('Email provider is not configured');
  });
});
