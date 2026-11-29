const logger = require('../config/logger');
const { sendEmail, sendSms } = require('./notificationService');
const { normalizeIndianPhone } = require('../utils/phoneUtils');

const summarize = (results, recipientCount) => {
  const accepted = results.filter((result) => result.status === 'fulfilled').length;
  const failed = recipientCount - accepted;

  return {
    status: recipientCount === 0
      ? 'no_recipients'
      : failed === 0
        ? 'accepted'
        : accepted === 0
          ? 'failed'
          : 'partial',
    accepted,
    failed,
  };
};

const cleanEmergencyDetails = (notes) => {
  if (typeof notes !== 'string') return 'Not provided';
  const details = notes
    .split('\n')
    .filter((line) => !line.startsWith('SOS_PHOTO_BASE64:') && !line.startsWith('SOS_VOICE_BASE64:'))
    .map((line) => line.replace(/^SOS_MESSAGE:/, '').trim())
    .filter(Boolean)
    .join('\n')
    .slice(0, 500);
  return details || 'Not provided';
};

const notifySosRecipients = async ({ alert, user, rescueUsers }) => {
  const location = Number.isFinite(alert.location?.latitude) &&
      Number.isFinite(alert.location?.longitude)
    ? `${alert.location.latitude}, ${alert.location.longitude}`
    : 'Unavailable';
  const details = cleanEmergencyDetails(alert.notes);
  const message = [
    'ResQ SOS ALERT',
    `Victim: ${alert.userName}`,
    `Phone: ${alert.userPhone}`,
    `Location: ${location}`,
    `Emergency details: ${details}`,
    `Severity: ${alert.severity}`,
    `Alert ID: ${alert.sosId}`,
  ].join('\n');

  const rawContactPhones = (user.emergencyContacts || []).map((contact) => contact.phone);
  const rawRescuePhones = rescueUsers
    .filter((responder) => responder.availabilityStatus === 'AVAILABLE')
    .map((responder) => responder.phone);
  const allPhones = [...rawContactPhones, ...rawRescuePhones];
  const normalizedPhones = allPhones.map((phone) => normalizeIndianPhone(phone));
  const invalidPhoneCount = normalizedPhones.filter((phone) => !phone).length;
  const smsRecipients = [...new Set(normalizedPhones.filter(Boolean))];
  const emailRecipients = [...new Set(rescueUsers.map((responder) => responder.email).filter(Boolean))];

  const smsResults = await Promise.allSettled(smsRecipients.map((to) => sendSms({ to, body: message })));
  for (let index = 0; index < invalidPhoneCount; index += 1) {
    smsResults.push({ status: 'rejected', reason: new Error('Invalid Indian mobile number.') });
  }
  const emailResults = emailRecipients.length
    ? await Promise.allSettled([
        sendEmail({
          to: emailRecipients,
          subject: `ResQ SOS alert ${alert.sosId}`,
          text: message,
        }),
      ])
    : [];

  for (const result of [...smsResults, ...emailResults]) {
    if (result.status === 'rejected') {
      logger.warn(`[NOTIFICATION] SOS delivery failed: ${result.reason.message}`);
    }
  }

  return {
    sms: summarize(smsResults, smsRecipients.length + invalidPhoneCount),
    email: summarize(emailResults, emailRecipients.length),
  };
};

module.exports = { notifySosRecipients };
