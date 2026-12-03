const express = require('express');
const router = express.Router();
const {
  createSosAlert,
  getActiveSosAlerts,
  getIncidentDraft,
  acknowledgeSosAlert,
  resolveSosAlert,
  cancelSosAlert,
  getRescueActivities,
  submitRescueFeedback,
} = require('../controllers/sosController');
const { protect } = require('../middleware/authMiddleware');
const { authorize } = require('../middleware/roleMiddleware');

router.post('/', protect, createSosAlert);
router.get('/active', protect, authorize('rescue_team', 'admin'), getActiveSosAlerts);
router.get('/activity', protect, getRescueActivities);
router.get('/:id/draft', protect, authorize('rescue_team', 'admin'), getIncidentDraft);
router.post('/:id/feedback', protect, submitRescueFeedback);
router.put('/:id/acknowledge', protect, authorize('rescue_team', 'admin'), acknowledgeSosAlert);
router.put('/:id/resolve', protect, authorize('rescue_team', 'admin'), resolveSosAlert);
router.put('/:id/cancel', protect, cancelSosAlert);

module.exports = router;
