const isValidCoordinate = (value, min, max) =>
  typeof value === 'number' && Number.isFinite(value) && value >= min && value <= max;

const isValidCoordinatePair = (latitude, longitude) =>
  isValidCoordinate(latitude, -90, 90) &&
  isValidCoordinate(longitude, -180, 180) &&
  (latitude !== 0 || longitude !== 0);

module.exports = { isValidCoordinate, isValidCoordinatePair };
