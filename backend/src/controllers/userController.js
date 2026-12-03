const User = require('../models/User');
const { normalizeIndianPhone } = require('../utils/phoneUtils');
const { isValidCoordinatePair } = require('../utils/locationUtils');

// @desc    Update user profile & medical info & emergency contacts
// @route   PUT /api/user/profile
// @access  Private
const updateProfile = async (req, res, next) => {
  try {
    const user = await User.findById(req.user._id);
    if (!user) {
      return res.status(404).json({ success: false, message: 'User not found' });
    }

    const { name, phone, emergencyContacts, medicalInfo, avatar } = req.body;

    if (name) user.name = name;
    if (phone !== undefined) {
      const normalizedPhone = normalizeIndianPhone(phone);
      if (!normalizedPhone) {
        return res.status(400).json({ success: false, message: 'Enter a valid Indian mobile number.' });
      }
      user.phone = normalizedPhone;
    }
    if (avatar) user.avatar = avatar;
    if (emergencyContacts !== undefined) {
      if (!Array.isArray(emergencyContacts)) {
        return res.status(400).json({ success: false, message: 'Emergency contacts must be a list.' });
      }
      const normalizedContacts = emergencyContacts.map((contact) => {
        const normalizedPhone = normalizeIndianPhone(contact?.phone);
        return normalizedPhone
          ? { ...contact, phone: normalizedPhone }
          : null;
      });
      if (normalizedContacts.some((contact) => contact === null)) {
        return res.status(400).json({ success: false, message: 'Each emergency contact needs a valid Indian mobile number.' });
      }
      user.emergencyContacts = normalizedContacts;
    }
    if (medicalInfo) user.medicalInfo = { ...user.medicalInfo, ...medicalInfo };

    await user.save();

    res.json({
      success: true,
      message: 'Profile updated successfully',
      data: {
        _id: user._id,
        name: user.name,
        email: user.email,
        phone: user.phone,
        role: user.role,
        meshId: user.meshId,
        avatar: user.avatar,
        emergencyContacts: user.emergencyContacts,
        medicalInfo: user.medicalInfo,
      },
    });
  } catch (error) {
    next(error);
  }
};

// @desc    Update user location
// @route   PUT /api/user/location
// @access  Private
const updateLocation = async (req, res, next) => {
  try {
    const { latitude, longitude } = req.body;
    if (!isValidCoordinatePair(latitude, longitude)) {
      return res.status(400).json({ success: false, message: 'Valid latitude and longitude are required.' });
    }

    const user = await User.findByIdAndUpdate(
      req.user._id,
      {
        lastLocation: {
          latitude,
          longitude,
          updatedAt: new Date(),
        },
      },
      { new: true }
    ).select('-password');

    res.json({ success: true, data: user.lastLocation });
  } catch (error) {
    next(error);
  }
};

module.exports = {
  updateProfile,
  updateLocation,
};
