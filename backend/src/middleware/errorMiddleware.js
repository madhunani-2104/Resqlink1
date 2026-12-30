const logger = require('../config/logger');

const errorHandler = (err, req, res, next) => {
  const isMalformedJson = err.type === 'entity.parse.failed';
  const isUploadSizeLimit = err.code === 'LIMIT_FILE_SIZE';
  const isMulterError = typeof err.code === 'string' && err.code.startsWith('LIMIT_');
  const statusCode = err.code === 11000
    ? 409
    : isMalformedJson
    ? 400
    : isUploadSizeLimit
    ? 413
    : isMulterError
    ? 400
    : Number.isInteger(err.statusCode || err.status) && (err.statusCode || err.status) >= 400 && (err.statusCode || err.status) <= 599
    ? err.statusCode || err.status
    : res.statusCode === 200
    ? 500
    : res.statusCode;
  const message = isMalformedJson
    ? 'Malformed JSON request'
    : isUploadSizeLimit
    ? 'The file exceeds the 5 MB upload limit.'
    : err.code === 11000
    ? 'A user with this email or phone number already exists.'
    : statusCode === 403
    ? 'Origin is not allowed by CORS'
    : statusCode >= 500
    ? 'Server error'
    : err.message || 'Request failed';

  logger.error(`Error ${statusCode} - ${message} - ${req.originalUrl} - ${req.method}`);

  res.status(statusCode).json({
    success: false,
    message,
  });
};

const notFound = (req, res, next) => {
  const error = new Error(`Not Found - ${req.originalUrl}`);
  res.status(404);
  next(error);
};

module.exports = { errorHandler, notFound };
