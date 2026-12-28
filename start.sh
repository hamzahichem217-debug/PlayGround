#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
STATIC_DIR="$PROJECT_DIR/dist"
export PROJECT_DIR PORT STATIC_DIR

/usr/bin/time -p npm install --no-audit --no-fund
/usr/bin/time -p mkdir -p "$STATIC_DIR"
/usr/bin/time -p cp "$PROJECT_DIR/index.html" "$STATIC_DIR/index.html"
/usr/bin/time -p node -e 'const fs=require("node:fs");const path=require("node:path");const dir=process.env.OPENCODE_WEB_DIR||"/home/runner/work/_temp/omgithub-web";fs.mkdirSync(dir,{recursive:true});fs.writeFileSync(path.join(dir,"deployment-output.json"),JSON.stringify({project:process.env.PROJECT_DIR,directory:process.env.STATIC_DIR})+"\n")'

/usr/bin/time -p node <<'NODE'
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(process.env.STATIC_DIR);
const port = Number(process.env.PORT);
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.png': 'image/png', '.svg': 'image/svg+xml', '.json': 'application/json' };
http.createServer((req, res) => {
  let pathname;
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname); }
  catch { res.writeHead(400).end('Bad request'); return; }
  const file = path.resolve(root, '.' + pathname);
  if (file !== root && !file.startsWith(root + path.sep)) { res.writeHead(403).end('Forbidden'); return; }
  fs.stat(file, (err, stat) => {
    const target = !err && stat.isDirectory() ? path.join(file, 'index.html') : file;
    fs.readFile(target, (readErr, data) => {
      if (readErr) { res.writeHead(404).end('Not found'); return; }
      res.writeHead(200, { 'Content-Type': types[path.extname(target)] || 'application/octet-stream', 'Content-Length': data.length, 'Cache-Control': 'no-cache' });
      if (req.method === 'HEAD') res.end(); else res.end(data);
    });
  });
}).listen(port, '0.0.0.0', () => console.log(`Serving ${root} on port ${port}`));
NODE
