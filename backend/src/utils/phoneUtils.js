const normalizeIndianPhone = (value) => {
  if (typeof value !== 'string') return null;

  const compact = value.trim().replace(/[\s().-]/g, '');
  const nationalNumber = compact.startsWith('+91')
    ? compact.slice(3)
    : compact.startsWith('0091')
      ? compact.slice(4)
      : compact;

  return /^[6-9]\d{9}$/.test(nationalNumber)
    ? `+91${nationalNumber}`
    : null;
};

module.exports = { normalizeIndianPhone };
