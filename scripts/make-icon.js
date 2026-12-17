#!/usr/bin/env node
// Writes build/icon.ico (Windows) and build/icon.png (macOS) from the app icon drawing in
// src/main/icon.js: `npm run icon`. Every size is drawn at its own size, so nothing gets blurred.
const fs = require('fs');
const path = require('path');
const { png } = require('../src/main/icon');

const SIZES = [16, 24, 32, 48, 64, 128, 256];

// An .ico is a small directory followed by the images; PNG images are fine since Vista.
const images = SIZES.map(png);
const header = Buffer.alloc(6 + 16 * images.length);
header.writeUInt16LE(1, 2);
header.writeUInt16LE(images.length, 4);
let offset = header.length;
images.forEach((img, i) => {
  const size = SIZES[i];
  const e = 6 + 16 * i;
  header[e] = size % 256; // 0 means 256
  header[e + 1] = size % 256;
  header.writeUInt16LE(1, e + 4);
  header.writeUInt16LE(32, e + 6);
  header.writeUInt32LE(img.length, e + 8);
  header.writeUInt32LE(offset, e + 12);
  offset += img.length;
});

const out = path.join(__dirname, '..', 'build', 'icon.ico');
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, Buffer.concat([header, ...images]));
console.log(`Wrote ${out}`);

// macOS: electron-builder makes the .icns from one big PNG.
const mac = path.join(__dirname, '..', 'build', 'icon.png');
fs.writeFileSync(mac, png(1024));
console.log(`Wrote ${mac}`);
