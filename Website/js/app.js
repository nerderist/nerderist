/**
 * StormCaster Website — Live Stream Listing + Map
 * Uses Leaflet.js for the map and Socket.IO for real-time updates.
 */

'use strict';

// ── Config ────────────────────────────────────────────────────
const API_BASE = window.location.hostname === 'localhost'
  ? 'http://localhost:3000/v1'
  : 'https://api.stormcaster.live/v1';

const WS_URL = window.location.hostname === 'localhost'
  ? 'http://localhost:3000'
  : 'https://api.stormcaster.live';

// ── State ─────────────────────────────────────────────────────
let map = null;
let markers = {};        // streamId -> Leaflet marker
let streams = {};        // streamId -> stream record
let socket = null;
let streamStartTimes = {}; // streamId -> Date

// ── DOM References ────────────────────────────────────────────
const grid          = document.getElementById('streams-grid');
const liveCountEl   = document.getElementById('live-count');
const totalCountEl  = document.getElementById('total-count');
const toastContainer = document.getElementById('toast-container');

// ── Init ──────────────────────────────────────────────────────
document.addEventListener('DOMContentLoaded', () => {
  initMap();
  connectWebSocket();
  fetchInitialStreams();
  startDurationUpdater();
});

// ── Map Setup ─────────────────────────────────────────────────
function initMap() {
  map = L.map('map', {
    center: [38.5, -98.0],  // Center of USA (good for storm chasers)
    zoom: 4,
    zoomControl: true,
    attributionControl: false,
  });

  // Dark tile layer (CartoDB Dark Matter)
  L.tileLayer('https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png', {
    attribution: '© OpenStreetMap contributors © CartoDB',
    subdomains: 'abcd',
    maxZoom: 20,
  }).addTo(map);

  // Attribution
  L.control.attribution({ position: 'bottomright' })
    .addAttribution('© <a href="https://www.openstreetmap.org/copyright" style="color:#888">OpenStreetMap</a> © <a href="https://carto.com" style="color:#888">CartoDB</a>')
    .addTo(map);
}

// ── WebSocket ─────────────────────────────────────────────────
function connectWebSocket() {
  socket = io(WS_URL, {
    transports: ['websocket'],
    reconnectionAttempts: 10,
    reconnectionDelay: 2000,
  });

  socket.on('connect', () => {
    console.log('[WS] Connected');
  });

  socket.on('streams:initial', ({ streams: initialStreams }) => {
    initialStreams.forEach(addOrUpdateStream);
    updateCounts();
  });

  socket.on('stream:started', (stream) => {
    addOrUpdateStream(stream);
    updateCounts();
    showToast(`⚡ ${stream.username || 'Unknown'} started streaming`, 'live');
  });

  socket.on('stream:locationUpdate', ({ streamId, location }) => {
    if (streams[streamId]) {
      streams[streamId].location = location;
      updateMarkerPosition(streamId, location);
      updateCard(streamId);
    }
  });

  socket.on('stream:ended', ({ streamId }) => {
    const stream = streams[streamId];
    if (stream) {
      const username = stream.username || 'Unknown';
      removeStream(streamId);
      updateCounts();
      showToast(`${username} ended stream`, 'ended');
    }
  });

  socket.on('disconnect', () => {
    console.log('[WS] Disconnected — reconnecting...');
  });
}

// ── Fetch Initial ─────────────────────────────────────────────
async function fetchInitialStreams() {
  try {
    const res = await fetch(`${API_BASE}/streams`);
    if (!res.ok) throw new Error(res.statusText);
    const data = await res.json();
    (data.streams || []).forEach(addOrUpdateStream);
    updateCounts();
  } catch (err) {
    console.error('[Fetch] Failed to load streams:', err);
    showEmptyState();
  }
}

// ── Stream Management ─────────────────────────────────────────
function addOrUpdateStream(stream) {
  streams[stream.id] = stream;
  streamStartTimes[stream.id] = streamStartTimes[stream.id] || new Date(stream.startedAt || Date.now());

  // Add / update map marker
  addOrUpdateMarker(stream);

  // Add / update grid card
  const existing = document.getElementById(`card-${stream.id}`);
  if (existing) {
    updateCardElement(existing, stream);
  } else {
    const card = createCard(stream);
    // Remove empty state if present
    const empty = document.querySelector('.empty-state');
    if (empty) empty.remove();
    grid.prepend(card);
  }
}

function removeStream(streamId) {
  delete streams[streamId];
  delete streamStartTimes[streamId];

  // Remove marker
  if (markers[streamId]) {
    map.removeLayer(markers[streamId]);
    delete markers[streamId];
  }

  // Remove card
  const card = document.getElementById(`card-${streamId}`);
  if (card) {
    card.style.opacity = '0';
    card.style.transform = 'scale(0.95)';
    card.style.transition = 'all 0.3s ease';
    setTimeout(() => {
      card.remove();
      if (Object.keys(streams).length === 0) showEmptyState();
    }, 300);
  }
}

function updateCard(streamId) {
  const card = document.getElementById(`card-${streamId}`);
  if (card) updateCardElement(card, streams[streamId]);
}

// ── Map Markers ───────────────────────────────────────────────
function createStormIcon() {
  return L.divIcon({
    className: '',
    html: `<div class="storm-marker">⚡</div>`,
    iconSize: [32, 32],
    iconAnchor: [16, 16],
    popupAnchor: [0, -20],
  });
}

function addOrUpdateMarker(stream) {
  const { location } = stream;
  if (!location || location.latitude == null || location.longitude == null) return;

  const latlng = [location.latitude, location.longitude];

  if (markers[stream.id]) {
    markers[stream.id].setLatLng(latlng);
    markers[stream.id].getPopup()?.setContent(buildPopupHTML(stream));
  } else {
    const marker = L.marker(latlng, { icon: createStormIcon() })
      .addTo(map)
      .bindPopup(buildPopupHTML(stream), { maxWidth: 240 });
    markers[stream.id] = marker;
  }
}

function updateMarkerPosition(streamId, location) {
  if (!markers[streamId] || location.latitude == null) return;
  markers[streamId].setLatLng([location.latitude, location.longitude]);
  markers[streamId].getPopup()?.setContent(buildPopupHTML(streams[streamId]));
}

function buildPopupHTML(stream) {
  const loc = stream.location || {};
  const county = loc.county ? `${loc.county}, ${loc.state}` : (loc.state || '');
  return `
    <div class="stream-popup">
      <span class="live-tag">● LIVE</span>
      <h4>${escapeHTML(stream.username || 'Storm Chaser')}</h4>
      ${county ? `<div class="location">📍 ${escapeHTML(county)}</div>` : ''}
      <a href="#card-${stream.id}" onclick="scrollToCard('${stream.id}')">View stream →</a>
    </div>
  `;
}

// ── Grid Cards ────────────────────────────────────────────────
function createCard(stream) {
  const card = document.createElement('a');
  card.className = 'stream-card';
  card.id = `card-${stream.id}`;
  card.href = '#';
  card.setAttribute('aria-label', `Stream by ${stream.username}`);
  updateCardElement(card, stream);
  card.addEventListener('click', (e) => {
    e.preventDefault();
    // Pan map to stream location
    const loc = stream.location;
    if (loc?.latitude != null) {
      map.flyTo([loc.latitude, loc.longitude], 8, { duration: 1.2 });
      markers[stream.id]?.openPopup();
    }
  });
  return card;
}

function updateCardElement(card, stream) {
  const loc = stream.location || {};
  const county = loc.county ? `${loc.county}, ${loc.state}` : (loc.state || '');
  const duration = getStreamDuration(stream.id);

  card.innerHTML = `
    <div class="stream-thumb">
      ${stream.thumbnailUrl
        ? `<img src="${escapeHTML(stream.thumbnailUrl)}" alt="Stream thumbnail" loading="lazy">`
        : `<div class="stream-thumb-placeholder">
             <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5">
               <path d="M15 10l4.553-2.069A1 1 0 0121 8.868v6.264a1 1 0 01-1.447.899L15 14M3 8a2 2 0 012-2h10a2 2 0 012 2v8a2 2 0 01-2 2H5a2 2 0 01-2-2V8z"/>
             </svg>
           </div>`
      }
      <div class="live-badge">● LIVE</div>
      <div class="viewer-count">👁 ${stream.viewerCount || 0}</div>
    </div>
    <div class="stream-info">
      <div class="stream-title">${escapeHTML(stream.title || 'StormCaster Live')}</div>
      <div class="stream-meta">
        <span class="stream-username">@${escapeHTML(stream.username || 'unknown')}</span>
        ${county ? `<span class="stream-location">📍 ${escapeHTML(county)}</span>` : ''}
        <span class="stream-duration" id="dur-${stream.id}">${duration}</span>
      </div>
    </div>
  `;
}

// ── Duration Updater ──────────────────────────────────────────
function getStreamDuration(streamId) {
  const start = streamStartTimes[streamId];
  if (!start) return '--:--';
  const seconds = Math.floor((Date.now() - start.getTime()) / 1000);
  const h = Math.floor(seconds / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  const s = seconds % 60;
  if (h > 0) return `${pad(h)}:${pad(m)}:${pad(s)}`;
  return `${pad(m)}:${pad(s)}`;
}

function startDurationUpdater() {
  setInterval(() => {
    Object.keys(streams).forEach(id => {
      const el = document.getElementById(`dur-${id}`);
      if (el) el.textContent = getStreamDuration(id);
    });
  }, 1000);
}

// ── UI Helpers ────────────────────────────────────────────────
function showEmptyState() {
  if (!document.querySelector('.empty-state')) {
    grid.innerHTML = `
      <div class="empty-state">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5">
          <path d="M12 3l9 18H3L12 3z"/>
          <line x1="12" y1="9" x2="12" y2="13"/>
          <line x1="12" y1="17" x2="12.01" y2="17"/>
        </svg>
        <h3>No Active Streams</h3>
        <p>When storm chasers go live, their streams appear here. Check back soon!</p>
      </div>
    `;
  }
}

function updateCounts() {
  const count = Object.keys(streams).length;
  if (liveCountEl) liveCountEl.textContent = count;
  if (totalCountEl) totalCountEl.textContent = count;
}

function showToast(message, type = 'live') {
  const toast = document.createElement('div');
  toast.className = `toast ${type}`;
  toast.textContent = message;
  toastContainer.appendChild(toast);
  setTimeout(() => {
    toast.style.opacity = '0';
    toast.style.transform = 'translateX(100%)';
    toast.style.transition = 'all 0.3s ease';
    setTimeout(() => toast.remove(), 300);
  }, 4000);
}

function scrollToCard(streamId) {
  const card = document.getElementById(`card-${streamId}`);
  card?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  card?.classList.add('highlight');
  setTimeout(() => card?.classList.remove('highlight'), 2000);
}

function escapeHTML(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function pad(n) { return String(n).padStart(2, '0'); }
