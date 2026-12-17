// A sync code, and what is worked out from it. The macOS app does exactly the same
// (mac/Sources/DeskCore/SyncCode.swift): a save locked on one opens on the other.
//
//   code  20 letters and digits (no 0 1 I O), shown as XXXXX-XXXXX-XXXXX-XXXXX: 100 bits of chance
//   pass  HMAC-SHA256(code, "deskmates-sync-pass-v1"), in hex: sent with every request, kept nowhere
//   id    the first 16 bytes of SHA-256("deskmates-sync-id-v1:" + pass), in hex: names the save on the server,
//         which checks that the pass hashes to it (so an id alone opens, replaces and reserves nothing)
//   key   HMAC-SHA256(code, "deskmates-sync-key-v1"): never leaves the computer
//   blob  base64(nonce 12 bytes | AES-256-GCM ciphertext | tag 16 bytes) of the save as UTF-8 JSON
const crypto = require('crypto');

const ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
const LENGTH = 20;

function create() {
  const bytes = crypto.randomBytes(LENGTH);
  let out = '';
  for (const b of bytes) out += ALPHABET[b & 31];
  return out;
}

// What someone typed or pasted: any case, with or without dashes and spaces. null if it isn't a code.
function normalize(text) {
  const s = String(text || '').toUpperCase().replace(/[\s-]/g, '');
  return s.length === LENGTH && [...s].every((c) => ALPHABET.includes(c)) ? s : null;
}

const pretty = (code) => code.replace(/(.{5})(?=.)/g, '$1-');

const mac = (code, label) => crypto.createHmac('sha256', Buffer.from(code, 'utf8')).update(label).digest();
const passOf = (code) => mac(code, 'deskmates-sync-pass-v1').toString('hex');
const idOf = (code) => crypto.createHash('sha256').update(`deskmates-sync-id-v1:${passOf(code)}`).digest().subarray(0, 16).toString('hex');
const keyOf = (code) => mac(code, 'deskmates-sync-key-v1');

function seal(code, doc) {
  const nonce = crypto.randomBytes(12);
  const c = crypto.createCipheriv('aes-256-gcm', keyOf(code), nonce);
  const body = Buffer.concat([c.update(JSON.stringify(doc), 'utf8'), c.final()]);
  return Buffer.concat([nonce, body, c.getAuthTag()]).toString('base64');
}

// Throws when the blob was not locked with this code or has been changed on the way.
function open(code, blob) {
  const raw = Buffer.from(blob, 'base64');
  if (raw.length < 12 + 16) throw new Error('too short');
  const d = crypto.createDecipheriv('aes-256-gcm', keyOf(code), raw.subarray(0, 12));
  d.setAuthTag(raw.subarray(raw.length - 16));
  return JSON.parse(Buffer.concat([d.update(raw.subarray(12, raw.length - 16)), d.final()]).toString('utf8'));
}

module.exports = { create, normalize, pretty, idOf, passOf, seal, open };
