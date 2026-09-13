const mongoose = require('mongoose');

const RescueFeedbackSchema = new mongoose.Schema(
  {
    sosId: { type: mongoose.Schema.Types.ObjectId, ref: 'SosAlert', required: true, unique: true },
    victimId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    responderId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    rating: { type: Number, required: true, min: 1, max: 5 },
    text: { type: String, default: '', maxlength: 2000, trim: true },
  },
  { timestamps: true },
);

module.exports = mongoose.model('RescueFeedback', RescueFeedbackSchema);
