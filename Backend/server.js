'use strict';
require('dotenv').config();

const express     = require('express');
const http        = require('http');
const { Server }  = require('socket.io');
const NodeMediaServer = require('node-media-server');
const helmet      = require('helmet');
const cors        = require('cors');
const compression = require('compression');
const morgan      = require('morgan');
const rateLimit   = require('express-rate-limit');
const config      = require('./config/config');
const { sanitizeInput } = require('./middleware/auth');
const { router: usersRouter } = require('./routes/users');
const { router: streamsRouter, setSocketIO, onRTMPPublish, onRTMPUnpublish } = require('./routes/streams');
const { verifyStreamKey } = require('./middleware/auth');

// ─────────────────────────────────────────────
// Express App
// ─────────────────────────────────────────────
const app = express();
const server = http.createServer(app);

// ─────────────────────────────────────────────
// Security Middleware
// ─────────────────────────────────────────────
app.set('trust proxy', 1);

app.use(helmet({
  contentSecurityPolicy: {
    directives: {
      defaultSrc: ["'self'"],
      scriptSrc: ["'self'", "'unsafe-inline'", 'unpkg.com', 'cdnjs.cloudflare.com'],
      styleSrc: ["'self'", "'unsafe-inline'", 'unpkg.com', 'cdnjs.cloudflare.com', 'fonts.googleapis.com'],
      fontSrc: ["'self'", 'fonts.gstatic.com'],
      imgSrc: ["'self'", 'data:', '*.tile.openstreetmap.org'],
      connectSrc: ["'self'", 'wss:', 'ws:'],
      mediaSrc: ["'self'", 'blob:'],
    }
  },
  crossOriginEmbedderPolicy: false,
}));

app.use(cors({
  origin: (origin, callback) => {
    if (!origin || config.cors.origins.includes(origin)) {
      callback(null, true);
    } else {
      callback(new Error('Not allowed by CORS'));
    }
  },
  credentials: true,
  methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization'],
}));

// ─────────────────────────────────────────────
// General Middleware
// ─────────────────────────────────────────────
app.use(compression());
app.use(morgan(config.env === 'production' ? 'combined' : 'dev'));
app.use(express.json({ limit: '1mb' }));
app.use(express.urlencoded({ extended: true, limit: '1mb' }));
app.use(sanitizeInput);

// ─────────────────────────────────────────────
// Rate Limiting
// ─────────────────────────────────────────────
const globalLimiter = rateLimit({
  windowMs: config.rateLimit.windowMs,
  max: config.rateLimit.max,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many requests, please try again later.' },
});
app.use('/v1', globalLimiter);

const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 20,
  message: { error: 'Too many auth attempts.' },
});
app.use('/v1/users/login', authLimiter);
app.use('/v1/users/register', authLimiter);

// ─────────────────────────────────────────────
// Routes
// ─────────────────────────────────────────────
app.use('/v1/users', usersRouter);
app.use('/v1/streams', streamsRouter);

// Speed test endpoint for bandwidth measurement
app.post('/v1/speedtest/upload', (req, res) => {
  res.json({ ok: true, receivedBytes: req.headers['content-length'] || 0 });
});

// Health check
app.get('/health', (req, res) => {
  res.json({ status: 'ok', env: config.env, timestamp: new Date().toISOString() });
});

// Website static files (in production, serve from a CDN; here for development)
app.use(express.static('../Website'));

// 404 handler
app.use((req, res) => {
  res.status(404).json({ error: 'Not found' });
});

// Error handler
app.use((err, req, res, next) => {
  console.error('[Error]', err.message);
  if (config.env === 'production') {
    res.status(500).json({ error: 'Internal server error' });
  } else {
    res.status(500).json({ error: err.message, stack: err.stack });
  }
});

// ─────────────────────────────────────────────
// Socket.IO (WebSocket for real-time stream list & map)
// ─────────────────────────────────────────────
const io = new Server(server, {
  cors: {
    origin: config.cors.origins,
    methods: ['GET', 'POST'],
  },
  pingInterval: 10000,
  pingTimeout: 5000,
});

setSocketIO(io);

io.on('connection', (socket) => {
  console.log(`[WS] Client connected: ${socket.id}`);

  // Send current live streams on connect
  const { activeStreams } = require('./routes/streams');
  const live = Array.from(activeStreams.values()).filter(s => s.isLive);
  socket.emit('streams:initial', { streams: live });

  socket.on('disconnect', () => {
    console.log(`[WS] Client disconnected: ${socket.id}`);
  });
});

// ─────────────────────────────────────────────
// Node Media Server (RTMP ingest)
// ─────────────────────────────────────────────
const nms = new NodeMediaServer({
  rtmp: {
    port: config.rtmp.port,
    chunk_size: config.rtmp.chunk_size,
    gop_cache: config.rtmp.gop_cache,
    ping: config.rtmp.ping,
    ping_timeout: config.rtmp.ping_timeout,
  },
  http: {
    port: config.rtmp.httpPort,
    mediaroot: config.hls.path,
    allow_origin: '*',
  },
  trans: {
    ffmpeg: '/usr/bin/ffmpeg',
    tasks: [
      {
        app: 'live',
        hls: true,
        hlsFlags: `[hls_time=${config.hls.fragment}:hls_list_size=${config.hls.playlistLength}:hls_flags=delete_segments]`,
        hlsKeepDays: 0,
      },
    ],
  },
  auth: {
    play: false,   // Anyone can watch the HLS stream
    publish: true, // Only authenticated clients can publish
    secret: config.rtmp.secretKey,
    // Custom verify function
  },
});

// RTMP event callbacks
nms.on('prePublish', (id, StreamPath, args) => {
  const parts = StreamPath.split('/');
  const streamKey = parts[parts.length - 1];
  if (!verifyStreamKey(StreamPath, args)) {
    console.log(`[RTMP] Rejected publish for invalid key: ${streamKey}`);
    const session = nms.getSession(id);
    session?.reject();
    return;
  }
  onRTMPPublish(streamKey);
});

nms.on('donePublish', (id, StreamPath, args) => {
  const parts = StreamPath.split('/');
  const streamKey = parts[parts.length - 1];
  onRTMPUnpublish(streamKey);
});

nms.run();
console.log(`[RTMP] Media server running on port ${config.rtmp.port}`);

// ─────────────────────────────────────────────
// Start HTTP Server
// ─────────────────────────────────────────────
server.listen(config.port, () => {
  console.log(`[HTTP] StormCaster API running on port ${config.port} (${config.env})`);
});

// Graceful shutdown
process.on('SIGTERM', () => {
  console.log('[Server] SIGTERM received, shutting down gracefully...');
  server.close(() => {
    nms.stop();
    process.exit(0);
  });
});

process.on('unhandledRejection', (reason) => {
  console.error('[Unhandled Rejection]', reason);
});

module.exports = { app, server, io };
