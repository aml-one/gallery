import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';

test('album create, upload, list, download', async (t) => {
  const dir = await mkdtemp(path.join(tmpdir(), 'gallery-albums-'));
  t.after(async () => {
    child.kill();
    await rm(dir, { recursive: true, force: true });
  });
  const child = spawn(process.execPath, ['src/index.js'], {
    cwd: path.resolve(import.meta.dirname, '..'),
    env: { ...process.env, PORT: '0', GALLERY_DATA_DIR: dir },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  const port = await new Promise((resolve, reject) => {
    const onData = (buf) => {
      const text = buf.toString();
      const match = text.match(/:(\d+)/);
      if (match) resolve(Number(match[1]));
    };
    child.stdout.on('data', onData);
    child.stderr.on('data', (buf) => process.stderr.write(buf));
    child.on('exit', (code) => reject(new Error(`server exited ${code}`)));
    setTimeout(() => reject(new Error('server start timeout')), 5000);
  });
  const origin = `http://127.0.0.1:${port}`;
  const created = await fetch(`${origin}/api/albums`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ title: 'Trip', memberCount: 1 }),
  });
  assert.equal(created.status, 201);
  const album = await created.json();
  const blob = Buffer.from('x'.repeat(32));
  const put = await fetch(
    `${origin}/api/albums/${album.id}/members/0?token=${album.token}`,
    {
      method: 'PUT',
      headers: {
          'content-type': 'application/octet-stream',
          'x-kind': 'image',
          'x-name': 'a.jpg',
          'x-mime': 'image/jpeg',
        },
      body: blob,
    },
  );
  assert.equal(put.status, 200);
  const listed = await fetch(`${origin}/api/albums/${album.id}?token=${album.token}`);
  const json = await listed.json();
  assert.equal(json.count, 1);
  const got = await fetch(
    `${origin}/api/albums/${album.id}/members/0?token=${album.token}`,
  );
  assert.equal(got.status, 200);
  const body = Buffer.from(await got.arrayBuffer());
  assert.equal(body.length, blob.length);
});
