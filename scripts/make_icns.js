const fs = require("fs");
const path = require("path");

if (process.argv.length !== 4) {
  console.error("Usage: make_icns.js <iconset-dir> <output.icns>");
  process.exit(2);
}

const iconsetDir = process.argv[2];
const outputPath = process.argv[3];

const entries = [
  ["icp4", "icon_16x16.png"],
  ["ic11", "icon_16x16@2x.png"],
  ["icp5", "icon_32x32.png"],
  ["icp6", "icon_32x32@2x.png"],
  ["ic12", "icon_32x32@2x.png"],
  ["ic07", "icon_128x128.png"],
  ["ic13", "icon_128x128@2x.png"],
  ["ic08", "icon_256x256.png"],
  ["ic14", "icon_256x256@2x.png"],
  ["ic09", "icon_512x512.png"],
  ["ic10", "icon_512x512@2x.png"],
];

const chunks = entries.map(([type, filename]) => {
  const data = fs.readFileSync(path.join(iconsetDir, filename));
  const header = Buffer.alloc(8);
  header.write(type, 0, 4, "ascii");
  header.writeUInt32BE(data.length + 8, 4);
  return Buffer.concat([header, data]);
});

const body = Buffer.concat(chunks);
const header = Buffer.alloc(8);
header.write("icns", 0, 4, "ascii");
header.writeUInt32BE(body.length + 8, 4);
fs.writeFileSync(outputPath, Buffer.concat([header, body]));
