// Checks the decoder with real files. node tests/codecs.mjs <codecs-test made by native/build.sh> [an .ape file]
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';

const tool = path.resolve(process.argv[2]);
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'isle-'));
const at = (name) => path.join(dir, name);
const ffmpeg = (...args) => execFileSync('ffmpeg', ['-loglevel', 'error', '-y', ...args]);
const run = (...args) => execFileSync(tool, args.map(String), { encoding: 'utf8' });
const samples = (file, ...cut) => execFileSync('ffmpeg', ['-loglevel', 'error', '-i', file, ...cut, '-map', '0:a', '-f', 's32le', '-c:a', 'pcm_s32le', '-'], { maxBuffer: 1 << 28 });

// Noise, so that a cut one sample off is noticed.
ffmpeg('-f', 'lavfi', '-i', 'anoisesrc=d=12:r=44100:c=pink:a=0.3:s=7', '-ac', '2', '-c:a', 'pcm_s16le', at('source.wav'));
ffmpeg('-f', 'lavfi', '-i', 'anoisesrc=d=6:r=96000:c=pink:a=0.3:s=7', '-ac', '2', '-c:a', 'pcm_s24le', at('deep.wav'));
ffmpeg('-f', 'lavfi', '-i', 'testsrc=size=120x80:d=1', '-frames:v', '1', at('art.jpg'));

for (const [file, ...codec] of [['a.wv', '-c:a', 'wavpack'], ['a.flac'], ['a.m4a', '-c:a', 'alac'], ['a.aiff'], ['a.caf', '-c:a', 'pcm_s16le']]) {
  ffmpeg('-i', at('source.wav'), ...codec, at(file));
  run('convert', at(file), at('whole.wav'), 0, 0, '');
  assert.ok(samples(at('whole.wav')).equals(samples(at('source.wav'))), file + ': whole file is exact');
  run('convert', at(file), at('cut.flac'), 3.5, 7.25, '', 'title', '歌');
  assert.ok(samples(at('cut.flac')).equals(samples(at('source.wav')).subarray(3.5 * 44100 * 8, 7.25 * 44100 * 8)), file + ': cut is exact');
}
ffmpeg('-i', at('deep.wav'), '-c:a', 'flac', '-bits_per_raw_sample', '24', at('deep.flac'));
for (const target of ['deepcut.flac', 'deepcut.wav']) {
  run('convert', at('deep.flac'), at(target), 1, 2, '');
  assert.ok(samples(at(target)).equals(samples(at('deep.wav')).subarray(96000 * 8, 96000 * 16)), '24 bit is kept: ' + target);
}
assert.deepEqual((({ codec, sampleRate, channels, bits }) => [codec, sampleRate, channels, bits])(JSON.parse(run('probe', at('deepcut.flac')))), ['flac', 96000, 2, 24]);

for (const [file, codec] of [['a.wma', 'wmav2'], ['a.mp3', 'libmp3lame'], ['a.opus', 'libopus'], ['a.ogg', 'libvorbis']]) {
  ffmpeg('-i', at('source.wav'), '-c:a', codec, '-metadata', 'title=引号"和\\', at(file));
  run('convert', at(file), at('lossy.wav'), 0, 0, '');
  const length = samples(at('lossy.wav')).length / 8 / (file === 'a.opus' ? 48000 : 44100);
  assert.ok(Math.abs(length - 12) < 0.1, `${file}: ${length} s`);
  const info = JSON.parse(run('probe', at(file)));
  assert.equal(Object.entries(info.tags).find(([k]) => k.toLowerCase() === 'title')[1], '引号"和\\', file);
}

// Exported songs carry their tags and cover, and both can be read back.
run('convert', at('a.flac'), at('song.flac'), 1, 2, at('art.jpg'), 'title', '稳稳的幸福', 'artist', '陈奕迅');
assert.equal(JSON.parse(run('probe', at('song.flac'))).tags.title, '稳稳的幸福');
run('cover', at('song.flac'), at('back.jpg'));
assert.ok(fs.readFileSync(at('back.jpg')).equals(fs.readFileSync(at('art.jpg'))));
assert.equal(spawnSync(tool, ['cover', at('a.flac'), at('none.jpg')]).status, 2);
fs.writeFileSync(at('bad.ape'), 'not music');
assert.equal(spawnSync(tool, ['probe', at('bad.ape')]).status, 1);

if (process.argv[3]) {
  const ape = path.resolve(process.argv[3]);
  run('convert', ape, at('ape.wav'), 0, 0, '');
  assert.ok(samples(at('ape.wav')).equals(samples(ape)), 'APE is exact');
  console.log('APE:', run('probe', ape).trim());
}
fs.rmSync(dir, { recursive: true });
console.log('decoder tests passed');
