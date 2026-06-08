const fs = require("fs");
const zlib = require("zlib");

if (process.argv.length !== 4) {
  console.error("Usage: make_app_icon.js <input.png> <output.png>");
  process.exit(2);
}

const inputPath = process.argv[2];
const outputPath = process.argv[3];
const input = fs.readFileSync(inputPath);

const signature = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
if (!input.subarray(0, 8).equals(signature)) {
  throw new Error("Input is not a PNG");
}

let offset = 8;
let width = 0;
let height = 0;
let colorType = 0;
const idatParts = [];

while (offset < input.length) {
  const length = input.readUInt32BE(offset);
  const type = input.subarray(offset + 4, offset + 8).toString("ascii");
  const data = input.subarray(offset + 8, offset + 8 + length);
  if (type === "IHDR") {
    width = data.readUInt32BE(0);
    height = data.readUInt32BE(4);
    const bitDepth = data[8];
    colorType = data[9];
    const interlace = data[12];
    if (bitDepth !== 8 || colorType !== 6 || interlace !== 0) {
      throw new Error("Expected non-interlaced 8-bit RGBA PNG");
    }
  } else if (type === "IDAT") {
    idatParts.push(data);
  } else if (type === "IEND") {
    break;
  }
  offset += 12 + length;
}

const bytesPerPixel = 4;
const stride = width * bytesPerPixel;
const inflated = zlib.inflateSync(Buffer.concat(idatParts));
const pixels = Buffer.alloc(width * height * bytesPerPixel);

function paeth(a, b, c) {
  const p = a + b - c;
  const pa = Math.abs(p - a);
  const pb = Math.abs(p - b);
  const pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

let inOffset = 0;
for (let y = 0; y < height; y++) {
  const filter = inflated[inOffset++];
  const rowOffset = y * stride;
  const prevOffset = (y - 1) * stride;
  for (let x = 0; x < stride; x++) {
    const raw = inflated[inOffset++];
    const left = x >= bytesPerPixel ? pixels[rowOffset + x - bytesPerPixel] : 0;
    const up = y > 0 ? pixels[prevOffset + x] : 0;
    const upLeft = y > 0 && x >= bytesPerPixel ? pixels[prevOffset + x - bytesPerPixel] : 0;
    let value;
    switch (filter) {
      case 0: value = raw; break;
      case 1: value = raw + left; break;
      case 2: value = raw + up; break;
      case 3: value = raw + Math.floor((left + up) / 2); break;
      case 4: value = raw + paeth(left, up, upLeft); break;
      default: throw new Error(`Unsupported PNG filter ${filter}`);
    }
    pixels[rowOffset + x] = value & 255;
  }
}

const outputSize = 1024;
const output = Buffer.alloc(outputSize * outputSize * 4);
const crop = { x: 16, y: 31, size: 112 };
const cornerRadius = outputSize * 0.205;

function sample(sourceX, sourceY, channel) {
  const x0 = Math.max(0, Math.min(width - 1, Math.floor(sourceX)));
  const y0 = Math.max(0, Math.min(height - 1, Math.floor(sourceY)));
  const x1 = Math.max(0, Math.min(width - 1, x0 + 1));
  const y1 = Math.max(0, Math.min(height - 1, y0 + 1));
  const tx = sourceX - x0;
  const ty = sourceY - y0;
  const i00 = (y0 * width + x0) * 4 + channel;
  const i10 = (y0 * width + x1) * 4 + channel;
  const i01 = (y1 * width + x0) * 4 + channel;
  const i11 = (y1 * width + x1) * 4 + channel;
  const top = pixels[i00] * (1 - tx) + pixels[i10] * tx;
  const bottom = pixels[i01] * (1 - tx) + pixels[i11] * tx;
  return top * (1 - ty) + bottom * ty;
}

function roundedAlpha(x, y) {
  const r = cornerRadius;
  const max = outputSize - 1;
  let cx = x;
  let cy = y;
  if (x < r) cx = r;
  else if (x > max - r) cx = max - r;
  if (y < r) cy = r;
  else if (y > max - r) cy = max - r;
  const distance = Math.hypot(x - cx, y - cy);
  if (distance <= r - 1) return 1;
  if (distance >= r + 1) return 0;
  return (r + 1 - distance) / 2;
}

for (let y = 0; y < outputSize; y++) {
  for (let x = 0; x < outputSize; x++) {
    const sourceX = crop.x + (x + 0.5) * crop.size / outputSize - 0.5;
    const sourceY = crop.y + (y + 0.5) * crop.size / outputSize - 0.5;
    const outIndex = (y * outputSize + x) * 4;
    output[outIndex] = Math.round(sample(sourceX, sourceY, 0));
    output[outIndex + 1] = Math.round(sample(sourceX, sourceY, 1));
    output[outIndex + 2] = Math.round(sample(sourceX, sourceY, 2));
    output[outIndex + 3] = Math.round(sample(sourceX, sourceY, 3) * roundedAlpha(x, y));
  }
}

const raw = Buffer.alloc((outputSize * 4 + 1) * outputSize);
for (let y = 0; y < outputSize; y++) {
  const row = y * (outputSize * 4 + 1);
  raw[row] = 0;
  output.copy(raw, row + 1, y * outputSize * 4, (y + 1) * outputSize * 4);
}

const crcTable = new Uint32Array(256);
for (let n = 0; n < 256; n++) {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  crcTable[n] = c >>> 0;
}

function crc32(buffer) {
  let c = 0xffffffff;
  for (const byte of buffer) c = crcTable[(c ^ byte) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const typeBuffer = Buffer.from(type, "ascii");
  const lengthBuffer = Buffer.alloc(4);
  lengthBuffer.writeUInt32BE(data.length, 0);
  const crcBuffer = Buffer.alloc(4);
  crcBuffer.writeUInt32BE(crc32(Buffer.concat([typeBuffer, data])), 0);
  return Buffer.concat([lengthBuffer, typeBuffer, data, crcBuffer]);
}

const ihdr = Buffer.alloc(13);
ihdr.writeUInt32BE(outputSize, 0);
ihdr.writeUInt32BE(outputSize, 4);
ihdr[8] = 8;
ihdr[9] = 6;
ihdr[10] = 0;
ihdr[11] = 0;
ihdr[12] = 0;

const png = Buffer.concat([
  signature,
  chunk("IHDR", ihdr),
  chunk("IDAT", zlib.deflateSync(raw, { level: 9 })),
  chunk("IEND", Buffer.alloc(0)),
]);

fs.writeFileSync(outputPath, png);
