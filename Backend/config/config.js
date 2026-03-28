'use strict';
require('dotenv').config();

const config = {
  env: process.env.NODE_ENV || 'development',
  port: parseInt(process.env.PORT, 10) || 3000,
  apiBaseUrl: process.env.API_BASE_URL || 'http://localhost:3000/v1',
  websiteUrl: process.env.WEBSITE_URL || 'http://localhost:8080',

  // Database
  mongodb: {
    uri: process.env.NODE_ENV === 'production'
      ? process.env.MONGODB_URI_PROD
      : (process.env.MONGODB_URI || 'mongodb://localhost:27017/stormcaster'),
    options: {
      maxPoolSize: 10,
      serverSelectionTimeoutMS: 5000,
      socketTimeoutMS: 45000,
    }
  },

  // JWT
  jwt: {
    secret: process.env.JWT_SECRET || (() => { throw new Error('JWT_SECRET must be set'); })(),
    expiresIn: process.env.JWT_EXPIRES_IN || '24h',
    refreshExpiresIn: process.env.JWT_REFRESH_EXPIRES_IN || '7d',
  },

  // RTMP Server
  rtmp: {
    port: parseInt(process.env.RTMP_PORT, 10) || 1935,
    httpPort: parseInt(process.env.RTMP_HTTP_PORT, 10) || 8000,
    httpsPort: parseInt(process.env.RTMP_HTTPS_PORT, 10) || 8443,
    chunk_size: parseInt(process.env.RTMP_CHUNK_SIZE, 10) || 60000,
    gop_cache: process.env.RTMP_GOP_CACHE !== 'false',
    ping: parseInt(process.env.RTMP_PING, 10) || 30,
    ping_timeout: parseInt(process.env.RTMP_PING_TIMEOUT, 10) || 60,
    secretKey: process.env.RTMP_SECRET_KEY,
  },

  // HLS
  hls: {
    fragment: parseInt(process.env.HLS_FRAGMENT, 10) || 2,
    playlistLength: parseInt(process.env.HLS_PLAYLIST_LENGTH, 10) || 10,
    path: process.env.HLS_PATH || '/tmp/hls',
  },

  // CORS
  cors: {
    origins: (process.env.CORS_ORIGINS || 'http://localhost:8080').split(','),
  },

  // Rate limiting
  rateLimit: {
    windowMs: parseInt(process.env.RATE_LIMIT_WINDOW_MS, 10) || 15 * 60 * 1000,
    max: parseInt(process.env.RATE_LIMIT_MAX_REQUESTS, 10) || 100,
    streamMax: parseInt(process.env.STREAM_RATE_LIMIT_MAX, 10) || 20,
  },

  // Content moderation
  moderation: {
    apiKey: process.env.MODERATION_API_KEY || null,
  },

  // Storage
  storage: {
    uploadMaxSizeMB: parseInt(process.env.UPLOAD_MAX_SIZE_MB, 10) || 10,
    recordingsPath: process.env.RECORDINGS_PATH || './recordings',
  },
};

module.exports = config;
