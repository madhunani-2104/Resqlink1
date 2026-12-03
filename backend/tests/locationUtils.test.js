const { isValidCoordinatePair } = require('../src/utils/locationUtils');

describe('location coordinate validation', () => {
  test('accepts finite coordinates within geographic bounds', () => {
    expect(isValidCoordinatePair(0, 45)).toBe(true);
    expect(isValidCoordinatePair(-90, 180)).toBe(true);
  });

  test('rejects malformed, out-of-range, and legacy no-location values', () => {
    expect(isValidCoordinatePair('12.3', 40)).toBe(false);
    expect(isValidCoordinatePair(90.1, 40)).toBe(false);
    expect(isValidCoordinatePair(0, 0)).toBe(false);
    expect(isValidCoordinatePair(Number.NaN, 40)).toBe(false);
  });
});
