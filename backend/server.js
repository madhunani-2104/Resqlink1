const express = require('express');
const http = require('http');
const socketio = require('socket.io');
const cors = require('cors');
const helmet = require('helmet');
const dotenv = require('dotenv');

dotenv.config();

const connectDB = require('./src/config/db');
const logger = require('./src/config/logger');
const setupSockets = require('./src/sockets/socketHandler');
const { errorHandler, notFound } = require('./src/middleware/errorMiddleware');

// Route Imports
const authRoutes = require('./src/routes/authRoutes');
const sosRoutes = require('./src/routes/sosRoutes');
const meshRoutes = require('./src/routes/meshRoutes');
const mapRoutes = require('./src/routes/mapRoutes');
const userRoutes = require('./src/routes/userRoutes');
const adminRoutes = require('./src/routes/adminRoutes');

const app = express();
const server = http.createServer(app);
app.set('trust proxy', 1);

const configuredOrigins = (process.env.CLIENT_URL || '')
  .split(',')
  .map((origin) => origin.trim())
  .filter(Boolean);
const allowedOrigins = new Set(
  configuredOrigins.map((origin) => {
    let parsedOrigin;
    try {
      parsedOrigin = new URL(origin);
    } catch (error) {
      throw new Error('CLIENT_URL must contain comma-separated valid frontend origins.');
    }
    if (!['http:', 'https:'].includes(parsedOrigin.protocol)) {
      throw new Error('CLIENT_URL must use HTTP or HTTPS origins.');
    }
    return parsedOrigin.origin;
  })
);
if (process.env.NODE_ENV !== 'production') {
  allowedOrigins.add('http://localhost:3000');
  allowedOrigins.add('http://127.0.0.1:3000');
}
const allowedOriginList = [...allowedOrigins];

const io = socketio(server, {
  cors: {
    origin: allowedOriginList.length > 0 ? allowedOriginList : false,
    methods: ['GET', 'POST', 'PUT', 'DELETE'],
  },
});

// Attach socket.io instance to app for controller access
app.set('socketio', io);

// Setup Express Middlewares
app.use(helmet({ crossOriginResourcePolicy: false }));
const corsOptions = {
  origin: (origin, callback) => {
    if (!origin || allowedOrigins.has(origin)) {
      return callback(null, true);
    }
    callback(Object.assign(new Error('Origin is not allowed by CORS'), { status: 403 }));
  },
  methods: ['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization'],
  optionsSuccessStatus: 204,
};
app.use(cors(corsOptions));
app.options('*', cors(corsOptions));
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

// API Routes
app.get('/api/health', (req, res) => {
  res.json({
    status: 'HEALTHY',
    service: 'ResQ Emergency Backend API',
    timestamp: new Date().toISOString(),
  });
});

app.use('/api/auth', authRoutes);
app.use('/api/sos', sosRoutes);
app.use('/api/mesh', meshRoutes);
app.use('/api/map', mapRoutes);
app.use('/api/user', userRoutes);
app.use('/api/admin', adminRoutes);

// Socket.io initialization
setupSockets(io);

// Error Handling Middlewares
app.use(notFound);
app.use(errorHandler);

const PORT = process.env.PORT || 5000;

const validateProductionConfig = () => {
  if (process.env.NODE_ENV !== 'production') return;

  if (!process.env.JWT_SECRET || process.env.JWT_SECRET.length < 32) {
    throw new Error('Production JWT_SECRET must be a random value of at least 32 characters.');
  }
  if (allowedOrigins.size === 0) {
    throw new Error(
      'Production CLIENT_URL must contain the frontend HTTPS origin(s) allowed by CORS.'
    );
  }
  if ([...allowedOrigins].some((origin) => !origin.startsWith('https://'))) {
    throw new Error('Production CLIENT_URL origins must use HTTPS.');
  }
  if (!process.env.RESEND_API_KEY || !process.env.RESEND_FROM_EMAIL) {
    logger.warn('[STARTUP] Resend is not configured; password recovery and rescue email notifications are unavailable.');
  }
  if (
    !process.env.TWILIO_ACCOUNT_SID ||
    !process.env.TWILIO_AUTH_TOKEN ||
    (!process.env.TWILIO_FROM_NUMBER && !process.env.TWILIO_MESSAGING_SERVICE_SID)
  ) {
    logger.warn('[STARTUP] Twilio is not configured; cloud SMS notifications are unavailable.');
  }
};

const startServer = async () => {
  try {
    validateProductionConfig();
    await connectDB();

    if (process.env.NODE_ENV !== 'test') {
      server.listen(PORT, '0.0.0.0', () => {
        logger.info(
          `Server running in ${process.env.NODE_ENV || 'development'} mode on port ${PORT}`
        );
        if (process.env.NODE_ENV !== 'production') {
          logger.info(`Local: http://localhost:${PORT}`);
          logger.info(`Network: http://0.0.0.0:${PORT}`);
        }
      });
    }
  } catch (error) {
    logger.error(`[STARTUP] Server initialization aborted: ${error.message}`);

    if (process.env.NODE_ENV !== 'test') {
      process.exitCode = 1;
    }
  }
};

if (require.main === module) {
  startServer();
}

module.exports = { app, server, startServer };