const STATUS_TRANSITIONS = {
  PENDING: ['ASSIGNED', 'CANCELLED'],
  ASSIGNED: ['ACKNOWLEDGED', 'PENDING', 'CANCELLED'],
  ACKNOWLEDGED: ['RESOLVED', 'CANCELLED'],
  RESOLVED: [],
  CANCELLED: [],
  ACTIVE: ['ASSIGNED', 'ACKNOWLEDGED', 'CANCELLED'],
  RESCUED: [],
};

const canTransition = (from, to) =>
  typeof from === 'string' &&
  typeof to === 'string' &&
  STATUS_TRANSITIONS[from]?.includes(to) === true;

const isDispatchableStatus = (status) =>
  ['PENDING', 'ASSIGNED', 'ACKNOWLEDGED', 'ACTIVE'].includes(status);

const getSosAlertLookup = (id) => {
  const value = typeof id === 'string' ? id.trim() : '';
  if (!value || value.length > 128) return null;
  return /^[a-fA-F0-9]{24}$/.test(value)
    ? { $or: [{ _id: value }, { sosId: value }] }
    : { sosId: value };
};

module.exports = {
  STATUS_TRANSITIONS,
  canTransition,
  isDispatchableStatus,
  getSosAlertLookup,
};
