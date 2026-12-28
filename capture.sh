#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence output directory}"

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node <<'NODE'
const { createRequire } = require('node:module');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright');
const requireFromRuntime = createRequire(join(runtime, 'package.json'));
const { chromium } = requireFromRuntime('playwright');
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'));
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim();
const url = process.env.CAPTURE_URL;
const output = process.env.CAPTURE_DIR;
const transient = error => Object.assign(error, { exitCode: 75 });
let browser;
(async () => {
  try {
    try { browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }); }
    catch (error) { throw transient(error); }
    for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
      let page;
      try { page = await browser.newPage({ viewport: { width, height } }); }
      catch (error) { throw transient(error); }
      page.setDefaultTimeout(45000);
      const failures = [];
      page.on('pageerror', error => failures.push(error.message));
      page.on('response', response => {
        if (response.status() >= 400 && new URL(response.url()).origin === new URL(url).origin) failures.push(`HTTP ${response.status()} ${response.url()}`);
      });
      let response;
      try { response = await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 }); }
      catch (error) { await page.close().catch(() => {}); throw transient(error); }
      if (!response || !response.ok()) {
        const status = response?.status();
        await page.close().catch(() => {});
        throw Object.assign(new Error(`Preview navigation returned HTTP ${status || 'no response'}`), { exitCode: !status || [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1 });
      }
      await page.locator('#game canvas').waitFor({ state: 'visible', timeout: 45000 }).catch(async error => {
        await page.close().catch(() => {});
        throw Object.assign(new Error(`Game did not render a visible WebGL canvas: ${error.message}`), { exitCode: 1 });
      });
      await page.locator('#menu:not(.hidden)').waitFor({ state: 'visible', timeout: 10000 }).catch(async error => {
        await page.close().catch(() => {});
        throw Object.assign(new Error(`Game menu did not render: ${error.message}`), { exitCode: 1 });
      });
      const rendered = await page.locator('#game canvas').evaluate(canvas => ({ width: canvas.width, height: canvas.height, gl: !!(canvas.getContext('webgl2') || canvas.getContext('webgl')) }));
      if (rendered.width < 1 || rendered.height < 1 || !rendered.gl) failures.push('WebGL canvas has no rendered dimensions or context');
      await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 }).catch(error => { throw transient(error); });
      await page.close();
      if (failures.length) throw Object.assign(new Error(`Rendering defects on ${name}: ${failures.join('; ')}`), { exitCode: 1 });
      console.log(`Captured ${name} (${width}x${height}) from ${url}`);
    }
  } catch (error) {
    console.error(error);
    process.exitCode = error.exitCode || 1;
  } finally {
    if (browser) {
      try { await browser.close(); }
      catch (error) { console.error(error); process.exitCode ||= 75; }
    }
  }
})();
NODE
