'use strict';
const express = require('express');
const router = express.Router();
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const { body, validationResult } = require('express-validator');
const config = require('../config/config');
const { authenticate, sanitizeInput } = require('../middleware/auth');

// In-memory user store for development; replace with Mongoose model in production
const users = new Map();
const loginAttempts = new Map();  // rate limiting per IP
const MAX_LOGIN_ATTEMPTS = 5;
const LOCKOUT_DURATION_MS = 15 * 60 * 1000;

// MARK: - Register
router.post('/register',
  sanitizeInput,
  [
    body('username')
      .trim()
      .isLength({ min: 3, max: 30 })
      .matches(/^[a-zA-Z0-9._-]+$/)
      .withMessage('Username must be 3-30 chars, alphanumeric with . _ -'),
    body('email')
      .isEmail()
      .normalizeEmail()
      .withMessage('Valid email required'),
    body('password')
      .isLength({ min: 8 })
      .matches(/^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)/)
      .withMessage('Password must be 8+ chars with uppercase, lowercase, and number'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ errors: errors.array() });
    }

    const { username, email, password } = req.body;

    // Check uniqueness
    for (const user of users.values()) {
      if (user.username === username.toLowerCase()) {
        return res.status(409).json({ error: 'Username already taken' });
      }
      if (user.email === email) {
        return res.status(409).json({ error: 'Email already registered' });
      }
    }

    const passwordHash = await bcrypt.hash(password, 12);
    const id = require('uuid').v4();
    const streamKey = generateStreamKey();

    const user = {
      id,
      username: username.toLowerCase(),
      displayName: username,
      email,
      passwordHash,
      streamKey,
      createdAt: new Date().toISOString(),
      isOnline: false,
    };
    users.set(id, user);

    const token = signToken({ userId: id, username: user.username });
    res.status(201).json({
      token,
      user: safeUser(user),
    });
  }
);

// MARK: - Login
router.post('/login',
  sanitizeInput,
  [
    body('username').trim().notEmpty(),
    body('password').notEmpty(),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ errors: errors.array() });
    }

    const ip = req.ip;
    const attempts = loginAttempts.get(ip) || { count: 0, lockedUntil: 0 };

    if (attempts.lockedUntil > Date.now()) {
      const remaining = Math.ceil((attempts.lockedUntil - Date.now()) / 1000 / 60);
      return res.status(429).json({ error: `Too many attempts. Try again in ${remaining} minutes.` });
    }

    const { username, password } = req.body;
    const user = Array.from(users.values()).find(u => u.username === username.toLowerCase());

    if (!user || !await bcrypt.compare(password, user.passwordHash)) {
      attempts.count = (attempts.count || 0) + 1;
      if (attempts.count >= MAX_LOGIN_ATTEMPTS) {
        attempts.lockedUntil = Date.now() + LOCKOUT_DURATION_MS;
      }
      loginAttempts.set(ip, attempts);
      return res.status(401).json({ error: 'Invalid credentials' });
    }

    // Reset attempts
    loginAttempts.delete(ip);

    const token = signToken({ userId: user.id, username: user.username });
    res.json({ token, user: safeUser(user) });
  }
);

// MARK: - Get Profile
router.get('/profile', authenticate, (req, res) => {
  const user = users.get(req.user.userId);
  if (!user) return res.status(404).json({ error: 'User not found' });
  res.json({ user: safeUser(user) });
});

// MARK: - Update Profile
router.patch('/profile', authenticate, sanitizeInput, [
  body('displayName').optional().trim().isLength({ max: 50 }),
], async (req, res) => {
  const user = users.get(req.user.userId);
  if (!user) return res.status(404).json({ error: 'User not found' });

  const { displayName } = req.body;
  if (displayName !== undefined) user.displayName = displayName.slice(0, 50);

  res.json({ user: safeUser(user) });
});

// MARK: - Regenerate Stream Key
router.post('/stream-key/regenerate', authenticate, (req, res) => {
  const user = users.get(req.user.userId);
  if (!user) return res.status(404).json({ error: 'User not found' });
  user.streamKey = generateStreamKey();
  res.json({ streamKey: user.streamKey });
});

// MARK: - Get Stream Key
router.get('/stream-key', authenticate, (req, res) => {
  const user = users.get(req.user.userId);
  if (!user) return res.status(404).json({ error: 'User not found' });
  res.json({ streamKey: user.streamKey });
});

// MARK: - Helpers
function signToken(payload) {
  return jwt.sign(payload, config.jwt.secret, { expiresIn: config.jwt.expiresIn });
}

function safeUser(user) {
  const { passwordHash, streamKey: _sk, ...safe } = user;
  return safe;
}

function generateStreamKey() {
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  let key = '';
  const randomValues = require('crypto').randomBytes(32);
  for (let i = 0; i < 32; i++) {
    key += chars[randomValues[i] % chars.length];
  }
  return key;
}

module.exports = { router, users };
