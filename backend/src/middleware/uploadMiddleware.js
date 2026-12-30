const multer = require('multer');
const path = require('path');
const fs = require('fs');
const crypto = require('crypto');

const uploadDir = process.env.UPLOADS_DIR || path.join(__dirname, '../../uploads');
if (!fs.existsSync(uploadDir)) {
  fs.mkdirSync(uploadDir, { recursive: true });
}

const storage = multer.diskStorage({
  destination(req, file, cb) {
    cb(null, uploadDir);
  },
  filename(req, file, cb) {
    const extension = path.extname(file.originalname).toLowerCase();
    cb(null, `${crypto.randomUUID()}${extension}`);
  },
});

const allowedMimeTypes = new Set([
  'image/jpeg', 'image/png', 'image/gif', 'image/webp',
  'audio/aac', 'audio/amr', 'audio/3gpp', 'audio/mp4', 'audio/mpeg',
  'audio/ogg', 'audio/opus', 'audio/wav', 'audio/webm', 'audio/x-aac',
  'audio/x-m4a', 'audio/x-wav',
  'application/pdf',
  'text/plain', 'text/csv',
  'application/zip',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'application/vnd.ms-powerpoint',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation',
]);

const allowedExtensions = new Set([
  '.jpg', '.jpeg', '.png', '.gif', '.webp', '.pdf', '.txt', '.csv', '.zip',
  '.aac', '.amr', '.3gp', '.m4a', '.mp3', '.oga', '.ogg', '.opus', '.wav', '.webm',
  '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
]);

const mimeAliases = {
  'image/jpg': 'image/jpeg',
  'audio/m4a': 'audio/mp4',
  'application/x-zip-compressed': 'application/zip',
};

function checkFileType(file, cb) {
  const extension = path.extname(file.originalname).toLowerCase();
  const normalizedMime = mimeAliases[file.mimetype] || file.mimetype;
  if (allowedExtensions.has(extension) && allowedMimeTypes.has(normalizedMime)) {
    return cb(null, true);
  }
  const error = new Error('Unsupported file type.');
  error.statusCode = 400;
  cb(error);
}

const upload = multer({
  storage,
  limits: { fileSize: 5000000 },
  fileFilter: function (req, file, cb) {
    checkFileType(file, cb);
  },
});

module.exports = upload;
