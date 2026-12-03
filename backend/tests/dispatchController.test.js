jest.mock('../src/models/User', () => ({
  findOneAndUpdate: jest.fn(),
}));
jest.mock('../src/models/SosAlert', () => ({
  findOneAndUpdate: jest.fn(),
  findOne: jest.fn(),
}));
jest.mock('../src/models/HelpReward', () => ({
  create: jest.fn(),
}));

const User = require('../src/models/User');
const SosAlert = require('../src/models/SosAlert');
const { assignSos, updateDispatchStatus } = require('../src/controllers/dispatchController');

const responderId = '0123456789abcdef01234567';
const responder = { _id: { toString: () => responderId } };

const request = (id = 'SOS-1700000000000') => ({
  params: { id },
  body: { responderId },
  app: { get: () => null },
  user: { _id: { toString: () => 'admin-id' }, role: 'admin' },
});

const response = () => ({
  status: jest.fn().mockReturnThis(),
  json: jest.fn(),
});

describe('dispatch controller identifier handling and rollback', () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  test('looks up public SOS IDs without sending them through the ObjectId path', async () => {
    User.findOneAndUpdate.mockResolvedValueOnce(responder);
    SosAlert.findOneAndUpdate.mockResolvedValueOnce({ sosId: 'SOS-1700000000000' });
    const res = response();

    await assignSos(request(), res, jest.fn());

    expect(SosAlert.findOneAndUpdate.mock.calls[0][0]).toEqual(
      expect.objectContaining({ sosId: 'SOS-1700000000000' }),
    );
    expect(SosAlert.findOneAndUpdate.mock.calls[0][0]).not.toHaveProperty('_id');
    expect(res.json).toHaveBeenCalledWith(
      expect.objectContaining({ success: true }),
    );
  });

  test('releases the responder reservation when the database update fails', async () => {
    const databaseError = new Error('simulated update failure');
    User.findOneAndUpdate
      .mockResolvedValueOnce(responder)
      .mockResolvedValueOnce(null);
    SosAlert.findOneAndUpdate.mockRejectedValueOnce(databaseError);
    const next = jest.fn();

    await assignSos(request(), response(), next);

    expect(User.findOneAndUpdate).toHaveBeenNthCalledWith(
      2,
      { _id: responder._id, availabilityStatus: 'BUSY' },
      { availabilityStatus: 'AVAILABLE' },
    );
    expect(next).toHaveBeenCalledWith(databaseError);
  });

  test('does not query MongoDB for malformed responder identifiers', async () => {
    const req = request();
    req.body.responderId = 'not-an-object-id';
    const res = response();

    await assignSos(req, res, jest.fn());

    expect(res.status).toHaveBeenCalledWith(400);
    expect(User.findOneAndUpdate).not.toHaveBeenCalled();
    expect(SosAlert.findOneAndUpdate).not.toHaveBeenCalled();
  });

  test('validates dispatch alert identifiers before querying', async () => {
    const req = request('');
    req.body.status = 'ACKNOWLEDGED';
    const res = response();

    await updateDispatchStatus(req, res, jest.fn());

    expect(res.status).toHaveBeenCalledWith(400);
    expect(SosAlert.findOne).not.toHaveBeenCalled();
  });
});
