'use strict';
const express = require('express');
const router = express.Router();
const { v4: uuidv4 } = require('uuid');
const { authenticate, optionalAuth } = require('../middleware/auth');
const { users } = require('./users');

// In-memory stream registry; replace with persistent DB in production
const activeStreams = new Map();  // streamId -> StreamRecord
const streamsByKey  = new Map();  // streamKey -> streamId

// Socket.IO instance (injected from server.js)
let io = null;
function setSocketIO(socketIO) { io = socketIO; }

// MARK: - Stream Record Shape
function createStreamRecord(userId, streamKey, locationData = {}) {
  return {
    id: uuidv4(),
    userId,
    streamKey,
    startedAt: new Date().toISOString(),
    lastHeartbeat: Date.now(),
    isLive: true,
    viewerCount: 0,
    location: {
      latitude: locationData.latitude || null,
      longitude: locationData.longitude || null,
      county: locationData.county || '',
      state: locationData.state || '',
      country: locationData.country || '',
    },
    title: locationData.title || 'StormCaster Live',
    thumbnailUrl: null,
    hlsUrl: null,
  };
}

// MARK: - GET /streams — list all live streams
router.get('/', optionalAuth, (req, res) => {
  const live = Array.from(activeStreams.values())
    .filter(s => s.isLive)
    .map(s => {
      const user = users.get(s.userId);
      return {
        id: s.id,
        username: user?.displayName || user?.username || 'Unknown',
        title: s.title,
        startedAt: s.startedAt,
        viewerCount: s.viewerCount,
        location: s.location,
        thumbnailUrl: s.thumbnailUrl,
        hlsUrl: s.hlsUrl,
      };
    });
  res.json({ streams: live, count: live.length });
});

// MARK: - GET /streams/:id — single stream info
router.get('/:id', optionalAuth, (req, res) => {
  const stream = activeStreams.get(req.params.id);
  if (!stream || !stream.isLive) {
    return res.status(404).json({ error: 'Stream not found or offline' });
  }
  const user = users.get(stream.userId);
  res.json({
    id: stream.id,
    username: user?.displayName || 'Unknown',
    title: stream.title,
    startedAt: stream.startedAt,
    viewerCount: stream.viewerCount,
    location: stream.location,
    hlsUrl: stream.hlsUrl,
    thumbnailUrl: stream.thumbnailUrl,
  });
});

// MARK: - POST /streams/register — register a new live stream
router.post('/register', authenticate, (req, res) => {
  const { streamKey, location, title } = req.body;
  if (!streamKey) return res.status(400).json({ error: 'streamKey required' });

  const user = users.get(req.user.userId);
  if (!user) return res.status(404).json({ error: 'User not found' });

  // Verify stream key belongs to user
  if (user.streamKey !== streamKey) {
    return res.status(403).json({ error: 'Stream key mismatch' });
  }

  // If already streaming, return existing
  const existingId = streamsByKey.get(streamKey);
  if (existingId && activeStreams.get(existingId)?.isLive) {
    return res.json({ streamId: existingId });
  }

  const record = createStreamRecord(req.user.userId, streamKey, { ...location, title });
  activeStreams.set(record.id, record);
  streamsByKey.set(streamKey, record.id);

  // Notify all connected web clients
  if (io) {
    io.emit('stream:started', {
      streamId: record.id,
      username: user.displayName || user.username,
      location: record.location,
      title: record.title,
    });
  }

  res.status(201).json({ streamId: record.id });
});

// MARK: - POST /streams/:id/heartbeat — keep stream alive
router.post('/:id/heartbeat', authenticate, (req, res) => {
  const stream = activeStreams.get(req.params.id);
  if (!stream) return res.status(404).json({ error: 'Stream not found' });
  if (stream.userId !== req.user.userId) return res.status(403).json({ error: 'Forbidden' });

  stream.lastHeartbeat = Date.now();

  // Update location if provided
  if (req.body.location) {
    const loc = req.body.location;
    stream.location.latitude  = loc.latitude  ?? stream.location.latitude;
    stream.location.longitude = loc.longitude ?? stream.location.longitude;
    stream.location.county    = loc.county    ?? stream.location.county;
    stream.location.state     = loc.state     ?? stream.location.state;

    // Broadcast location update to web clients
    if (io) {
      io.emit('stream:locationUpdate', {
        streamId: stream.id,
        location: stream.location,
      });
    }
  }

  res.json({ ok: true });
});

// MARK: - DELETE /streams/:id/end — end a stream
router.delete('/:id/end', authenticate, (req, res) => {
  const stream = activeStreams.get(req.params.id);
  if (!stream) return res.status(404).json({ error: 'Stream not found' });
  if (stream.userId !== req.user.userId) return res.status(403).json({ error: 'Forbidden' });

  stream.isLive = false;
  streamsByKey.delete(stream.streamKey);

  if (io) {
    io.emit('stream:ended', { streamId: stream.id });
  }

  res.json({ ok: true });
});

// MARK: - POST /streams/:id/view — increment viewer count (anonymous)
router.post('/:id/view', (req, res) => {
  const stream = activeStreams.get(req.params.id);
  if (!stream || !stream.isLive) return res.status(404).json({ error: 'Stream not found' });
  stream.viewerCount++;
  res.json({ viewerCount: stream.viewerCount });
});

// MARK: - Internal: called by RTMP server on publish/unpublish
function onRTMPPublish(streamKey) {
  // Called when RTMP client starts publishing
  console.log(`[RTMP] Publish: ${streamKey}`);
}

function onRTMPUnpublish(streamKey) {
  // Called when RTMP client stops publishing
  console.log(`[RTMP] Unpublish: ${streamKey}`);
  const streamId = streamsByKey.get(streamKey);
  if (streamId) {
    const stream = activeStreams.get(streamId);
    if (stream) {
      stream.isLive = false;
      if (io) io.emit('stream:ended', { streamId });
    }
    streamsByKey.delete(streamKey);
  }
}

// MARK: - Cleanup stale streams (no heartbeat in 90 seconds)
setInterval(() => {
  const staleThreshold = Date.now() - 90_000;
  for (const [id, stream] of activeStreams.entries()) {
    if (stream.isLive && stream.lastHeartbeat < staleThreshold) {
      stream.isLive = false;
      streamsByKey.delete(stream.streamKey);
      console.log(`[Streams] Removed stale stream ${id}`);
      if (io) io.emit('stream:ended', { streamId: id });
    }
  }
}, 30_000);

module.exports = { router, setSocketIO, onRTMPPublish, onRTMPUnpublish, activeStreams };
