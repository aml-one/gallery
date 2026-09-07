import { createServer } from 'node:http';
import { randomBytes } from 'node:crypto';
import { mkdir, readFile, writeFile, rm, stat } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import express from 'express';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');
const DATA = process.env.GALLERY_DATA_DIR || path.join(ROOT, 'data', 'albums');
const PORT = Number(process.env.PORT || 4070);
const MAX_MEMBERS = 50;
const MAX_BLOB = 80 * 1024 * 1024;
const TTL_MS = 7 * 24 * 60 * 60 * 1000;

await mkdir(DATA, { recursive: true });

function newId() {
  return randomBytes(12).toString('hex');
}

function albumDir(id) {
  return path.join(DATA, id);
}

function metaPath(id) {
  return path.join(albumDir(id), 'meta.json');
}

function memberPath(id, index) {
  return path.join(albumDir(id), `${index}.bin`);
}

async function loadMeta(id) {
  const file = metaPath(id);
  if (!existsSync(file)) return null;
  const raw = JSON.parse(await readFile(file, 'utf8'));
  if (Date.now() > Date.parse(raw.expiresAt)) {
    await rm(albumDir(id), { recursive: true, force: true });
    return null;
  }
  return raw;
}

async function saveMeta(meta) {
  await mkdir(albumDir(meta.id), { recursive: true });
  await writeFile(metaPath(meta.id), JSON.stringify(meta));
}

function tokenOk(meta, token) {
  return typeof token === 'string' && token.length >= 16 && token === meta.token;
}

const app = express();
app.disable('x-powered-by');
app.use(express.json({ limit: '32kb' }));

app.get('/health', (_req, res) => {
  res.json({ ok: true, service: 'gallery' });
});

app.post('/api/albums', async (req, res) => {
  const title = String(req.body?.title || 'Album').slice(0, 80);
  const memberCount = Math.min(
    MAX_MEMBERS,
    Math.max(1, Number(req.body?.memberCount) || 1),
  );
  const id = newId();
  const token = randomBytes(18).toString('base64url');
  const meta = {
    id,
    title,
    token,
    memberCount,
    members: [],
    createdAt: new Date().toISOString(),
    expiresAt: new Date(Date.now() + TTL_MS).toISOString(),
  };
  await saveMeta(meta);
  res.status(201).json({
    id,
    token,
    title,
    memberCount,
    expiresAt: meta.expiresAt,
  });
});

app.put('/api/albums/:id/members/:index', express.raw({ limit: MAX_BLOB, type: () => true }), async (req, res) => {
  const meta = await loadMeta(req.params.id);
  if (!meta || !tokenOk(meta, req.query.token)) {
    res.status(404).json({ error: 'album_not_found' });
    return;
  }
  const index = Number(req.params.index);
  if (!Number.isInteger(index) || index < 0 || index >= MAX_MEMBERS) {
    res.status(400).json({ error: 'bad_index' });
    return;
  }
  const body = Buffer.isBuffer(req.body) ? req.body : Buffer.from(req.body || []);
  if (body.length < 16 || body.length > MAX_BLOB) {
    res.status(400).json({ error: 'bad_blob' });
    return;
  }
  await writeFile(memberPath(meta.id, index), body);
  const kind = String(req.get('x-kind') || 'image').slice(0, 16);
  const name = String(req.get('x-name') || `item-${index}`).slice(0, 180);
  const mime = String(req.get('x-mime') || 'application/octet-stream').slice(0, 80);
  const next = meta.members.filter((m) => m.index !== index);
  next.push({ index, kind, name, mime, size: body.length });
  next.sort((a, b) => a.index - b.index);
  meta.members = next;
  await saveMeta(meta);
  res.json({ ok: true, index, size: body.length });
});

app.get('/api/albums/:id', async (req, res) => {
  const meta = await loadMeta(req.params.id);
  if (!meta || !tokenOk(meta, req.query.token)) {
    res.status(404).json({ error: 'album_not_found' });
    return;
  }
  res.json({
    id: meta.id,
    title: meta.title,
    count: meta.members.length,
    members: meta.members,
    expiresAt: meta.expiresAt,
  });
});

app.get('/api/albums/:id/members/:index', async (req, res) => {
  const meta = await loadMeta(req.params.id);
  if (!meta || !tokenOk(meta, req.query.token)) {
    res.status(404).json({ error: 'album_not_found' });
    return;
  }
  const index = Number(req.params.index);
  const file = memberPath(meta.id, index);
  if (!existsSync(file)) {
    res.status(404).json({ error: 'member_not_found' });
    return;
  }
  const info = await stat(file);
  res.setHeader('Content-Type', 'application/octet-stream');
  res.setHeader('Content-Length', String(info.size));
  res.sendFile(file);
});

app.get('/a/:id', (_req, res) => {
  res
    .type('html')
    .send(
      `<!doctype html><meta charset="utf-8"><title>Gallery album</title>
<p>Open this link in MessageMe to view the shared album.</p>`,
    );
});

const server = createServer(app);
server.listen(PORT, '0.0.0.0', () => {
  const addr = server.address();
  const port = typeof addr === 'object' && addr ? addr.port : PORT;
  console.log(`gallery album api on :${port}`);
});

export { app, loadMeta, DATA };
