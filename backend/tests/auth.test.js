const request = require('supertest');
const { app } = require('../server');

describe('Auth Endpoints', () => {
  it('GET /api/health should return HEALTHY status', async () => {
    const res = await request(app).get('/api/health');
    expect(res.statusCode).toEqual(200);
    expect(res.body).toHaveProperty('status', 'HEALTHY');
  });

  it('POST /api/auth/login with missing parameters should return 400 without querying MongoDB', async () => {
    const res = await request(app)
      .post('/api/auth/login')
      .send({});
    expect(res.statusCode).toBe(400);
    expect(res.body.success).toBe(false);
  });

  it('POST /api/auth/register rejects invalid email and phone before database access', async () => {
    const res = await request(app)
      .post('/api/auth/register')
      .send({
        name: 'Test User',
        email: 'invalid',
        phone: '123',
        password: 'password123',
      });
    expect(res.statusCode).toBe(400);
    expect(res.body.success).toBe(false);
  });

  it('POST /api/auth/verify-reset-otp rejects malformed codes before database access', async () => {
    const res = await request(app)
      .post('/api/auth/verify-reset-otp')
      .send({
        identifier: 'user@example.test',
        otp: '12',
      });

    expect(res.statusCode).toBe(400);
    expect(res.body.success).toBe(false);
    expect(res.body.message).toMatch(/six-digit/i);
  });
});
