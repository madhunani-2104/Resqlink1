const createAuthRateLimiter = ({
  windowMs = 15 * 60 * 1000,
  maxRequests = 10,
  message = 'Too many recovery attempts. Please try again later.',
} = {}) => {
  const requestsByIp = new Map();

  const cleanup = setInterval(() => {
    const now = Date.now();
    for (const [ip, entry] of requestsByIp) {
      if (entry.resetAt <= now) requestsByIp.delete(ip);
    }
  }, windowMs);
  cleanup.unref?.();

  return (req, res, next) => {
    const ip = req.ip || req.socket.remoteAddress || 'unknown';
    const now = Date.now();
    let entry = requestsByIp.get(ip);

    if (!entry || entry.resetAt <= now) {
      entry = { count: 0, resetAt: now + windowMs };
      requestsByIp.set(ip, entry);
    }

    if (entry.count >= maxRequests) {
      res.set('Retry-After', String(Math.ceil((entry.resetAt - now) / 1000)));
      return res.status(429).json({ success: false, message });
    }

    entry.count += 1;
    return next();
  };
};

const passwordRecoveryRequestLimiter = createAuthRateLimiter({
  maxRequests: 10,
});
const passwordRecoveryVerificationLimiter = createAuthRateLimiter({
  maxRequests: 10,
});

module.exports = {
  passwordRecoveryRequestLimiter,
  passwordRecoveryVerificationLimiter,
};
