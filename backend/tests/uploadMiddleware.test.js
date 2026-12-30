const express = require('express');
const fs = require('fs');
const os = require('os');
const path = require('path');
const request = require('supertest');

const previousUploadsDir = process.env.UPLOADS_DIR;
const uploadDir = fs.mkdtempSync(path.join(os.tmpdir(), 'resqlink-upload-test-'));
process.env.UPLOADS_DIR = uploadDir;
const upload = require('../src/middleware/uploadMiddleware');
const { errorHandler } = require('../src/middleware/errorMiddleware');

const app = express();
app.post('/upload', upload.single('file'), (req, res) => {
  res.status(201).json({ fileName: req.file.originalname });
});
app.use(errorHandler);

afterAll(() => {
  fs.rmSync(uploadDir, { recursive: true, force: true });
  if (previousUploadsDir === undefined) {
    delete process.env.UPLOADS_DIR;
  } else {
    process.env.UPLOADS_DIR = previousUploadsDir;
  }
});

describe('media upload middleware', () => {
  test.each([
    ['evidence.jpg', 'image/jpeg'],
    ['evidence_alias.jpg', 'image/jpg'],
    ['photo.png', 'image/png'],
    ['voice.m4a', 'audio/mp4'],
    ['voice_alias.m4a', 'audio/m4a'],
    ['voice.mp3', 'audio/mpeg'],
    ['voice.wav', 'audio/wav'],
    ['document.pdf', 'application/pdf'],
    ['notes.txt', 'text/plain'],
    ['archive.zip', 'application/zip'],
    ['report.docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
    ['sheet.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  ])('accepts supported media %s', async (filename, contentType) => {
    const response = await request(app)
      .post('/upload')
      .attach('file', Buffer.from('test media'), { filename, contentType });

    expect(response.status).toBe(201);
    expect(response.body.fileName).toBe(filename);
  });

  test('rejects unsupported files with a client error', async () => {
    const response = await request(app)
      .post('/upload')
      .attach('file', Buffer.from('test'), {
        filename: 'script.exe',
        contentType: 'application/octet-stream',
      });

    expect(response.status).toBe(400);
    expect(response.body.message).toBe('Unsupported file type.');
  });

  test('reports the configured file size limit', async () => {
    const response = await request(app)
      .post('/upload')
      .attach('file', Buffer.alloc(5_000_001), {
        filename: 'large.mp3',
        contentType: 'audio/mpeg',
      });

    expect(response.status).toBe(413);
    expect(response.body.message).toBe('The file exceeds the 5 MB upload limit.');
  });
});
