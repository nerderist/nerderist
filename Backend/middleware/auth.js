'use strict';
const jwt = require('jsonwebtoken');
const config = require('../config/config');

// MARK: - JWT Authentication Middleware
const authenticate = (req, res, next) => {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return res.status(401).json({ error: 'Authorization token required' });
  }

  const token = authHeader.split(' ')[1];
  try {
    const decoded = jwt.verify(token, config.jwt.secret);
    req.user = decoded;
    next();
  } catch (err) {
    if (err.name === 'TokenExpiredError') {
      return res.status(401).json({ error: 'Token expired' });
    }
    return res.status(401).json({ error: 'Invalid token' });
  }
};

// MARK: - Optional Auth (for public endpoints that may have user context)
const optionalAuth = (req, res, next) => {
  const authHeader = req.headers.authorization;
  if (authHeader && authHeader.startsWith('Bearer ')) {
    try {
      const token = authHeader.split(' ')[1];
      req.user = jwt.verify(token, config.jwt.secret);
    } catch {
      // Ignore invalid tokens for optional auth
    }
  }
  next();
};

// MARK: - RTMP Stream Key Verification
const verifyStreamKey = (streamPath, params) => {
  // streamPath example: /live/stream_key_here
  const parts = streamPath.split('/');
  if (parts.length < 3) return false;
  const streamKey = parts[2];
  // In production: verify streamKey exists in database for an authenticated user
  // For now, reject empty keys
  return streamKey && streamKey.length >= 8;
};

// MARK: - Input Sanitization Middleware
const sanitizeInput = (req, res, next) => {
  // Prevent NoSQL injection
  const sanitize = (obj) => {
    if (typeof obj === 'object' && obj !== null) {
      for (const key of Object.keys(obj)) {
        if (key.startsWith('$')) {
          delete obj[key];
        } else if (typeof obj[key] === 'object') {
          sanitize(obj[key]);
        }
      }
    }
  };
  sanitize(req.body);
  sanitize(req.query);
  sanitize(req.params);
  next();
};

module.exports = { authenticate, optionalAuth, verifyStreamKey, sanitizeInput };
