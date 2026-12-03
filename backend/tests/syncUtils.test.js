jest.mock('../src/models/SosAlert', () => ({
  findOne: jest.fn(),
  create: jest.fn(),
}));
jest.mock('../src/models/MeshMessage', () => ({
  findOne: jest.fn(),
  create: jest.fn(),
}));
jest.mock('../src/models/User', () => ({
  find: jest.fn(() => ({ select: jest.fn().mockResolvedValue([]) })),
  findOne: jest.fn(),
  findOneAndUpdate: jest.fn(),
}));
jest.mock('../src/services/sosNotificationService', () => ({
  notifySosRecipients: jest.fn(),
}));

const SosAlert = require('../src/models/SosAlert');
const MeshMessage = require('../src/models/MeshMessage');
const User = require('../src/models/User');
const { processSyncedPayload } = require('../src/utils/syncUtils');

const user = () => ({
  _id: { toString: () => 'authenticated-user' },
  meshId: 'mesh-authenticated',
  name: 'Authenticated User',
  phone: '+911234567890',
  role: 'user',
  isActive: true,
  medicalInfo: {},
  emergencyContacts: [],
  save: jest.fn(),
});

describe('offline sync authorization and locations', () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  test('rejects mesh packets authored by another user', async () => {
    await expect(processSyncedPayload(
      'MESH_MESSAGE',
      {
        packetId: 'packet-1',
        senderId: 'another-user',
        content: 'forged message',
      },
      user(),
    )).rejects.toThrow('sender does not match');

    expect(MeshMessage.create).not.toHaveBeenCalled();
  });

  test('stores own offline mesh messages with server-authenticated identity', async () => {
    MeshMessage.findOne.mockResolvedValue(null);
    MeshMessage.create.mockResolvedValue({ packetId: 'packet-1' });
    const authenticatedUser = user();

    await processSyncedPayload(
      'MESH_MESSAGE',
      {
        packetId: 'packet-1',
        senderId: 'mesh-authenticated',
        senderName: 'Forged Display Name',
        receiverId: 'BROADCAST',
        content: 'offline message',
        packetType: 'chat',
      },
      authenticatedUser,
    );

    expect(MeshMessage.create).toHaveBeenCalledWith(
      expect.objectContaining({
        senderId: 'mesh-authenticated',
        senderName: 'Authenticated User',
        content: 'offline message',
      }),
    );
  });

  test('binds synchronized user locations to the authenticated account', async () => {
    User.findOneAndUpdate.mockResolvedValue({ _id: 'authenticated-user' });
    const authenticatedUser = user();

    await processSyncedPayload(
      'USER_LOCATION',
      {
        userId: 'another-user',
        latitude: 0,
        longitude: 45,
      },
      authenticatedUser,
    );

    expect(User.findOneAndUpdate).toHaveBeenCalledWith(
      { _id: authenticatedUser._id, isActive: true },
      expect.objectContaining({
        lastLocation: expect.objectContaining({ latitude: 0, longitude: 45 }),
      }),
      { new: true },
    );
  });

  test('rejects malformed, out-of-range, and no-GPS sentinel locations', async () => {
    for (const [latitude, longitude] of [
      ['12.5', 50],
      [91, 50],
      [0, 0],
    ]) {
      await expect(processSyncedPayload(
        'USER_LOCATION',
        { latitude, longitude },
        user(),
      )).rejects.toThrow('valid latitude and longitude');
    }

    expect(User.findOneAndUpdate).not.toHaveBeenCalled();
  });

  test('does not let a user claim an existing SOS owned by someone else', async () => {
    SosAlert.findOne.mockResolvedValue({
      userId: { toString: () => 'different-user' },
    });

    await expect(processSyncedPayload(
      'SOS_ALERT',
      { sosId: 'SOS-existing' },
      user(),
    )).rejects.toThrow('belongs to another user');
    expect(SosAlert.create).not.toHaveBeenCalled();
  });

  test('persists unavailable SOS location without fabricated coordinates', async () => {
    SosAlert.findOne.mockResolvedValue(null);
    SosAlert.create.mockResolvedValue({ sosId: 'SOS-no-gps' });

    await processSyncedPayload(
      'SOS_ALERT',
      { sosId: 'SOS-no-gps' },
      user(),
    );

    expect(SosAlert.create).toHaveBeenCalledWith(
      expect.objectContaining({
        locationAvailable: false,
        location: expect.not.objectContaining({
          latitude: expect.anything(),
          longitude: expect.anything(),
        }),
      }),
    );
  });
});
