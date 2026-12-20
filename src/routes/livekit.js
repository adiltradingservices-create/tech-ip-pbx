const express = require('express');
const { AccessToken } = require('livekit-server-sdk');
const { requireAuth } = require('../middleware/auth');

const router = express.Router();

// POST /v1/livekit/token
// Mints a short-lived LiveKit room JWT for 1-on-1 or multi-party HD video calls
router.post('/token', requireAuth, async (req, res) => {
  try {
    const apiKey = (process.env.LIVEKIT_API_KEY || '').trim();
    const apiSecret = (process.env.LIVEKIT_API_SECRET || '').trim();
    const livekitUrl = (process.env.LIVEKIT_URL || 'wss://livekit.techskoop.my').trim();

    if (!apiKey || !apiSecret) {
      return res.status(500).json({ message: 'LiveKit credentials are not configured on the server.' });
    }

    const { room_name, participant_identity, participant_name } = req.body || {};
    const cleanRoom = String(room_name || '')
      .trim()
      .replace(/[^a-zA-Z0-9_-]/g, '')
      .slice(0, 64);

    if (!cleanRoom) {
      return res.status(400).json({ message: 'room_name is required.' });
    }

    const fallbackId = req.user?.email || `user_${req.user?.sub || Date.now()}`;
    const identity = String(participant_identity || fallbackId)
      .trim()
      .replace(/[^a-zA-Z0-9_@.-]/g, '')
      .slice(0, 64);
    const displayName = String(participant_name || identity).trim().slice(0, 64);

    const at = new AccessToken(apiKey, apiSecret, {
      identity,
      name: displayName,
      ttl: '2h',
    });

    at.addGrant({
      roomJoin: true,
      room: cleanRoom,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    });

    const token = await at.toJwt();
    return res.json({
      ok: true,
      url: livekitUrl,
      room_name: cleanRoom,
      identity,
      token,
    });
  } catch (err) {
    console.error('POST /v1/livekit/token error:', err);
    return res.status(500).json({ message: 'Failed to generate LiveKit room token.' });
  }
});

module.exports = router;
