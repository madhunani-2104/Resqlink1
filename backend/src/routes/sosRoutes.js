const express = require('express');
const router = express.Router();
const {
  createSosAlert,
  getActiveSosAlerts,
  acknowledgeSosAlert,
  resolveSosAlert,
  cancelSosAlert,
  getRescueActivities,
  submitRescueFeedback,
} = require('../controllers/sosController');
const { protect } = require('../middleware/authMiddleware');
const { authorize } = require('../middleware/roleMiddleware');

router.post('/', protect, createSosAlert);
router.get('/active', protect, getActiveSosAlerts);
router.get('/activity', protect, getRescueActivities);
router.post('/:id/feedback', protect, submitRescueFeedback);
router.put('/:id/acknowledge', protect, authorize('rescue_team', 'admin'), acknowledgeSosAlert);
router.put('/:id/resolve', protect, authorize('rescue_team', 'admin'), resolveSosAlert);
router.put('/:id/cancel', protect, cancelSosAlert);

module.exports = router;
