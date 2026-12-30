const { normalizeIndianPhone } = require('../utils/phoneUtils');

const isEmailConfigured = () =>
  Boolean(process.env.RESEND_API_KEY && process.env.RESEND_FROM_EMAIL);

const isSmsConfigured = () =>
  Boolean(
    process.env.TWILIO_ACCOUNT_SID &&
      process.env.TWILIO_AUTH_TOKEN &&
      (process.env.TWILIO_FROM_NUMBER || process.env.TWILIO_MESSAGING_SERVICE_SID)
  );

const requestWithTimeout = async (url, options) => {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 10000);
  if (typeof timeout.unref === 'function') timeout.unref();

  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timeout);
  }
};

const sendEmail = async ({ to, subject, text }) => {
  const apiKey = process.env.RESEND_API_KEY?.trim();
  const from = process.env.RESEND_FROM_EMAIL?.trim();
  if (!apiKey || !from) {
    const error = new Error(
      'Email provider is not configured (RESEND_API_KEY, RESEND_FROM_EMAIL).'
    );
    error.code = 'EMAIL_PROVIDER_NOT_CONFIGURED';
    throw error;
  }
  if (!to || !subject || !text) {
    throw new Error('Email recipient, subject, and content are required.');
  }

  const response = await requestWithTimeout('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ from, to, subject, text }),
  });
  const payload = await response.json().catch(() => ({}));

  if (!response.ok || typeof payload?.id !== 'string' || !payload.id) {
    const error = new Error('Email provider rejected the submission.');
    error.code = 'EMAIL_PROVIDER_REJECTED';
    error.status = response.status;
    if (typeof payload?.name === 'string') error.providerCode = payload.name;
    if (typeof payload?.message === 'string') {
      error.providerMessage = payload.message.slice(0, 240);
    }
    throw error;
  }

  return { provider: 'resend', id: payload.id, status: 'accepted' };
};

const sendSms = async ({ to, body }) => {
  const accountSid = process.env.TWILIO_ACCOUNT_SID;
  const authToken = process.env.TWILIO_AUTH_TOKEN;
  const fromNumber = process.env.TWILIO_FROM_NUMBER;
  const messagingServiceSid = process.env.TWILIO_MESSAGING_SERVICE_SID;
  if (!isSmsConfigured()) {
    const error = new Error(
      'SMS provider is not configured (TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, and a sender).'
    );
    error.code = 'SMS_PROVIDER_NOT_CONFIGURED';
    throw error;
  }
  if (!body || typeof body !== 'string') {
    throw new Error('SMS content is required.');
  }

  const normalizedTo = normalizeIndianPhone(to);
  if (!normalizedTo) {
    throw new Error('SMS recipient must be a valid Indian mobile number.');
  }

  const form = new URLSearchParams({ To: normalizedTo, Body: body });
  if (messagingServiceSid) {
    form.set('MessagingServiceSid', messagingServiceSid);
  } else {
    form.set('From', fromNumber);
  }

  const response = await requestWithTimeout(
    `https://api.twilio.com/2010-04-01/Accounts/${encodeURIComponent(accountSid)}/Messages.json`,
    {
      method: 'POST',
      headers: {
        Authorization: `Basic ${Buffer.from(`${accountSid}:${authToken}`).toString('base64')}`,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: form.toString(),
    }
  );
  const payload = await response.json().catch(() => ({}));

  if (
    !response.ok ||
    typeof payload?.sid !== 'string' ||
    !payload.sid ||
    ['failed', 'undelivered'].includes(payload?.status)
  ) {
    const error = new Error('SMS provider rejected the submission.');
    error.code = 'SMS_PROVIDER_REJECTED';
    error.status = response.status;
    if (payload?.code != null) error.providerCode = String(payload.code);
    throw error;
  }

  return {
    provider: 'twilio',
    id: payload.sid,
    status: payload.status || 'accepted',
  };
};

module.exports = { sendEmail, sendSms, isEmailConfigured, isSmsConfigured };
