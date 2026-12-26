// Runs the real Scanner and Playback code against a pretend phone: real files on disk, and a player that
// follows AVPlayer's documented states, with the real decoder.
// node tests/player.mjs <folder of the "typescript" package> <codecs-test made by native/build.sh>
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { execFile, execFileSync } from 'node:child_process';
import { promisify } from 'node:util';

const tool = path.resolve(process.argv[3]);
const decoder = async (...args) => (await promisify(execFile)(tool, args.map(String))).stdout;
const ts = createRequire(import.meta.url)(path.resolve(process.argv[2]));
const root = path.resolve(import.meta.dirname, '../entry/src/main/ets');
const out = fs.mkdtempSync(path.join(os.tmpdir(), 'isle-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const store = new Map();
const opened = new Map();

class FakePlayer {
  state = 'idle'; handlers = {}; duration = 0; time = 0; log = [];
  constructor() { setInterval(() => { if (this.state === 'playing') { this.time += 50; if (this.time >= this.duration) { this.time = this.duration; this.set('completed'); } else this.fire('timeUpdate', this.time); } }, 50).unref(); }
  on(t, f) { this.handlers[t] = f; }
  fire(t, ...a) { this.handlers[t]?.(...a); }
  set(s) { this.state = s; this.fire('stateChange', s); }
  need(...s) { if (!s.includes(this.state)) throw new Error('not allowed in ' + this.state); }
  set fdSrc(v) { this.need('idle'); this.path = opened.get(v.fd); this.log.push(path.basename(this.path)); this.bad = /broken|refuse|\.(wv|wma|ape)$/.test(this.path); setTimeout(() => this.bad ? (this.set('error'), this.fire('error', {})) : this.set('initialized'), 5); }
  async prepare() { this.need('initialized'); await sleep(20); this.duration = Math.round(tagsOf(this.path).duration * 1000); this.time = 0; this.set('prepared'); }
  async play() { this.need('prepared', 'paused', 'completed'); if (this.state === 'completed' && !this.sought) this.time = 0; this.sought = false; await sleep(5); this.set('playing'); }
  async pause() { this.need('playing'); await sleep(5); this.set('paused'); }
  async reset() { this.need('initialized', 'prepared', 'playing', 'paused', 'completed', 'stopped', 'error'); await sleep(5); this.set('idle'); }
  seek(t) { this.need('prepared', 'playing', 'paused', 'completed'); this.sought = true; setTimeout(() => { this.time = t; this.fire('seekDone', t); }, 10); }
}
let player;
const tagsOf = (file) => JSON.parse(execFileSync('ffprobe', ['-v', 'error', '-show_format', '-of', 'json', file])).format;
const fileIo = {
  OpenMode: { READ_ONLY: 0, WRITE_ONLY: 1, READ_WRITE: 2, CREATE: 64, TRUNC: 512 },
  openSync: (p, m = 0) => { const fd = fs.openSync(p, m & 64 ? 'w+' : 'r'); opened.set(fd, p); return { fd }; },
  closeSync: (f) => fs.closeSync(f.fd), accessSync: (p) => fs.existsSync(p), mkdirSync: (p) => fs.mkdirSync(p, { recursive: true }),
  unlinkSync: fs.unlinkSync, renameSync: fs.renameSync, readTextSync: (p) => fs.readFileSync(p, 'utf8'),
  statSync: (x) => typeof x === 'number' ? fs.fstatSync(x) : fs.statSync(x), stat: async (p) => { const s = fs.statSync(p); return { size: s.size, mtime: Math.floor(s.mtimeMs / 1000), isDirectory: () => s.isDirectory() }; },
  readSync: (fd, b, o) => fs.readSync(fd, new Uint8Array(b), 0, o.length, o.offset), writeSync: (fd, t) => fs.writeSync(fd, t), listFile: async (p) => fs.readdirSync(p), listFileSync: (p) => fs.readdirSync(p), rmdirSync: (p) => fs.rmSync(p, { recursive: true }),
};
const cards = [];
const session = { on() {}, activate: async () => {}, setLaunchAbility() {}, setAVMetadata: async (m) => { session.meta = m; }, setAVPlaybackState: async (s) => { session.state = s; } };
globalThis.ObservedV2 = (c) => c;
globalThis.Trace = () => {};
globalThis.kits = {
  codecs: { probe: (p) => decoder('probe', p), cover: async () => false, convert: (p, t, a, b, tags, art) => decoder('convert', p, t, a, b, art, ...tags) },
  '@kit.FormKit': { formBindingData: { createFormBindingData: (v) => v }, formProvider: { updateForm: async (id, v) => { cards.push([id, v]); } } },
  '@kit.ArkTS': { util: { TextDecoder: { create: (e, o) => ({ decodeToString: (d) => new TextDecoder(e, o).decode(d) }) } } },
  '@kit.LocalizationKit': { i18n: { Transliterator: { getInstance: () => ({ transform: (s) => s }) } } },
  '@kit.CoreFileKit': { fileIo, fileUri: {}, picker: {} },
  '@kit.ImageKit': { image: {} },
  '@kit.NetworkKit': { http: { HttpDataType: {}, RequestMethod: {}, createHttp: () => ({ request: async () => { throw new Error('offline'); }, destroy() {} }) } },
  '@kit.ArkData': { preferences: { getPreferencesSync: () => ({ getSync: (k, d) => store.has(k) ? store.get(k) : d, putSync: (k, v) => store.set(k, v), flush: async () => {} }) } },
  '@kit.AbilityKit': { common: {}, wantAgent: { getWantAgent: async () => ({}), OperationType: {}, WantAgentFlags: {} } },
  '@kit.AudioKit': { audio: { StreamUsage: {}, InterruptHint: { INTERRUPT_HINT_RESUME: 1, INTERRUPT_HINT_PAUSE: 2, INTERRUPT_HINT_STOP: 3 }, AudioStreamDeviceChangeReason: { REASON_OLD_DEVICE_UNAVAILABLE: 2 } } },
  '@kit.AVSessionKit': { avSession: { createAVSession: async () => session, LoopMode: {}, PlaybackState: { PLAYBACK_STATE_PLAY: 2, PLAYBACK_STATE_PAUSE: 3 } } },
  '@kit.BackgroundTasksKit': { backgroundTaskManager: { BackgroundMode: {}, startBackgroundRunning: async () => {} } },
  '@kit.MediaKit': { media: {
    createAVPlayer: async () => (player = new FakePlayer()),
    createAVMetadataExtractor: async () => ({
      set fdSrc(v) { this.p = opened.get(v.fd); },
      async fetchMetadata() { const f = tagsOf(this.p); return { title: f.tags?.title, artist: f.tags?.artist, album: f.tags?.album, duration: String(Math.round(f.duration * 1000)) }; },
      async fetchAlbumCover() { throw new Error('none'); }, async release() {},
    }),
  } },
};
for (const file of fs.readdirSync(root, { recursive: true }).filter((f) => f.endsWith('.ets') && !/^(ui|pages|entry|card|Haptics|library.Share)/.test(f))) {
  let text = ts.transpileModule(fs.readFileSync(`${root}/${file}`, 'utf8'), { compilerOptions: { target: 'ES2021', module: 'ESNext', experimentalDecorators: true } }).outputText;
  text = text.replace("import codecs from 'libisle_codecs.so';", 'const codecs = globalThis.kits.codecs;');
  text = text.replace(/import \{([^}]*)\} from '(@kit\..*?)';/g, (_, names, kit) => `const {${names.replace(/ as /g, ': ')}} = globalThis.kits['${kit}'];`).replace(/from '(\.[^']*)'/g, "from '$1.mjs'");
  const to = `${out}/${file.replace('.ets', '.mjs')}`;
  fs.mkdirSync(path.dirname(to), { recursive: true });
  fs.writeFileSync(to, text);
}

// A music folder: a CUE album in GBK with songs of one second, two songs with lyrics and subfolders, a broken file.
const music = `${out}/music`;
fs.mkdirSync(`${music}/整轨 CD2`, { recursive: true });
fs.mkdirSync(`${out}/files`);
const sine = (file, seconds, ...meta) => execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'lavfi', '-i', `sine=d=${seconds}`, ...meta.flatMap((m) => ['-metadata', m]), file]);
sine(`${music}/整轨 CD2/album.flac`, 3);
const cue = '  TRACK 0# AUDIO\n    TITLE "歌#"\n    INDEX 01 00:0@:00\n';
fs.writeFileSync(`${music}/整轨 CD2/album.cue`, execFileSync('iconv', ['-f', 'utf-8', '-t', 'gbk'], { input: 'PERFORMER "陈奕迅"\nTITLE "准备中"\nFILE "album.wav" WAVE\n' + [1, 2, 3].map((n) => cue.replaceAll('#', n).replace('@', n - 1)).join('') }));
sine(`${music}/a.mp3`, 1.5, 'title=甲', 'artist=某人', 'album=单曲', 'track=2');
sine(`${music}/b.mp3`, 1.5, 'title=乙', 'artist=某人', 'album=单曲', 'track=1');
fs.writeFileSync(`${music}/a.lrc`, '[00:00.50]第一行\n[00:01.00]第二行');
fs.writeFileSync(`${music}/broken.mp3`, 'not music');
// Formats only the decoder knows: a CUE album in one WavPack file, a WMA without tags, and a FLAC the system refuses.
fs.mkdirSync(`${music}/解码`);
sine(`${music}/解码/whole.wv`, 2);
fs.writeFileSync(`${music}/解码/whole.cue`, 'PERFORMER "孙燕姿"\nTITLE "遇见"\nFILE "whole.wv" WAVE\n' + [1, 2].map((n) => cue.replaceAll('#', n).replace('@', n - 1)).join(''));
sine(`${music}/解码/林俊杰 - 江南.wma`, 1.5);
sine(`${music}/解码/refuse.flac`, 1.5, 'title=丙', 'album=丙');

const { App } = await import(`${out}/App.mjs`);
App.context = { filesDir: `${out}/files`, cacheDir: `${out}/files`, abilityInfo: {} };
fs.writeFileSync(`${out}/files/cards.json`, '["card1"]');
store.set('musicFolder', music);
const { Prefs } = await import(`${out}/Prefs.mjs`);
const { Library } = await import(`${out}/library/Library.mjs`);
const { Playback } = await import(`${out}/playback/Playback.mjs`);
fs.writeFileSync(`${out}/files/playing-old.wav`, 'left over');
Prefs.init();
Prefs.albumYearsOnline = Prefs.albumCoversOnline = Prefs.artistPhotosOnline = Prefs.autoLyrics = false;
Library.init();
while (Library.scanning >= 0) await sleep(20);

const snap = Library.snapshot;
assert.equal(snap.tracks.length, 10);
const album = snap.albums.find((a) => a.name === '准备中');
assert.deepEqual(album.tracks.map((t) => [t.title, t.data.start, t.duration, t.data.disc]), [['歌1', 0, 1000, 2], ['歌2', 1000, 1000, 2], ['歌3', 2000, 1000, 2]]);
const singles = snap.albums.find((a) => a.name === '单曲');
assert.deepEqual(singles.tracks.map((t) => t.title), ['乙', '甲']);
assert.ok(singles.tracks[1].data.lrc.endsWith('a.lrc'));

// The CUE album plays through without opening the file again, then stops at the end.
Playback.init();
assert.ok(!fs.existsSync(`${out}/files/playing-old.wav`));
Playback.play(album.tracks);
await sleep(700);
assert.equal(Playback.current.title, '歌1');
await sleep(900);
assert.equal(Playback.current.title, '歌2');
assert.ok(Playback.positionNow() < 900, 'position counts from the start of the song');
Playback.next();
await sleep(300);
assert.equal(Playback.current.title, '歌3');
assert.ok(player.time >= 2000 && player.time < 2600);
await sleep(1300);
assert.equal(Playback.isPlaying, false);
assert.ok(player.log.length <= 2, 'gapless: ' + player.log);

// After the end, play starts the same song again from its own beginning.
Playback.resume();
await sleep(300);
assert.ok(Playback.isPlaying && Playback.positionNow() < 700 && player.time >= 2000);

// Pause pressed while a song is still opening; seeking then too.
Playback.play(singles.tracks, 1);
Playback.pause();
await sleep(200);
assert.notEqual(player.state, 'playing');
assert.equal(Playback.lyrics.lines[1].text, '第二行');
Playback.resume();
Playback.seek(800);
await sleep(200);
assert.ok(player.state === 'playing' && Playback.positionNow() >= 800 && Playback.positionNow() < 1300);

// Quick skipping lands on the last one asked for.
Playback.play(singles.tracks, 0);
Playback.next();
Playback.previous();
Playback.next();
await sleep(200);
assert.equal(Playback.current.title, '甲');
assert.equal(path.basename(player.path), 'a.mp3');

// A call comes in and ends.
player.fire('audioInterrupt', { hintType: 2 });
player.set('paused');
assert.equal(Playback.isPlaying, false);
player.fire('audioInterrupt', { hintType: 1 });
await sleep(50);
assert.ok(Playback.isPlaying);

// A manual pause during an interruption must override the pending resume.
player.fire('audioInterrupt', { hintType: 2 });
player.set('paused');
Playback.pause();
player.fire('audioInterrupt', { hintType: 1 });
await sleep(50);
assert.equal(Playback.isPlaying, false);

// A file that can't be played is skipped; a queue with only that file stops.
const broken = snap.tracks.find((t) => t.data.file === 'broken.mp3');
Playback.play([broken, singles.tracks[0]]);
await sleep(300);
assert.ok(Playback.problem.includes('无法播放'));
assert.equal(Playback.current.title, '乙');
assert.ok(Playback.isPlaying);
Playback.play([broken]);
await sleep(300);
assert.equal(Playback.isPlaying, false);

// Decoded formats: each song of the WavPack album gets a file of its own, of the right length.
const met = snap.albums.find((a) => a.name === '遇见');
Playback.play(met.tracks, 1);
await sleep(600);
assert.ok(Playback.isPlaying, 'decoded song plays');
assert.equal(player.duration, 1000);
assert.ok(path.basename(player.path).startsWith('playing-'));
assert.ok(Playback.positionNow() < 700);
const nameless = snap.tracks.find((t) => t.data.format === 'WMA');
assert.deepEqual([nameless.artist, nameless.title], ['林俊杰', '江南']);
Playback.play([snap.tracks.find((t) => t.title === '丙')]);
await sleep(700);
assert.ok(Playback.isPlaying && path.basename(player.path).startsWith('playing-'), 'refused by the system, decoded instead');
assert.equal(fs.readdirSync(`${out}/files`).filter((f) => f.startsWith('playing-')).length, 1);

// The queue: no doubles, dragging, clearing.
Playback.play([...album.tracks, ...singles.tracks]);
Playback.playNext([singles.tracks[1], singles.tracks[0]]);
const names = () => Playback.upNext.map((i) => Playback.queue[i].title);
assert.deepEqual(names(), ['甲', '乙', '歌2', '歌3']);
Playback.moveUpcoming(3, 0);
assert.deepEqual(names(), ['歌3', '甲', '乙', '歌2']);
Playback.addToQueue([singles.tracks[1]]);
assert.deepEqual(names(), ['歌3', '乙', '歌2', '甲']);
Playback.next();
assert.equal(Playback.current.title, '歌3');
Playback.clearUpcoming();
assert.deepEqual(Playback.queue.map(t => t.title), [album.tracks[0].title, '歌3']);
assert.equal(Playback.index, 1);
assert.deepEqual(names(), []);
assert.equal(Playback.current.title, '歌3');

// Lyric timing: half a second later, kept for the song, also in what the lock screen gets.
Playback.play([singles.tracks[1]]);
await sleep(200);
Playback.adjustLyrics(0.5);
Playback.seek(800);
await sleep(60);
assert.equal(Playback.activeLine(), -1);
await sleep(400);
assert.equal(Playback.activeLine(), 0);
await sleep(250);
assert.equal(Playback.line, '第一行');
assert.ok(session.meta.lyric.startsWith('[00:01.00]第一行'));
assert.equal(cards.at(-1)[1].line, '第一行');
assert.equal(cards.at(-1)[1].title, '甲');
Playback.play([singles.tracks[0]]);
await sleep(100);
assert.equal(Playback.lyricOffset, 0);
Playback.play([singles.tracks[1]]);
await sleep(100);
assert.equal(Playback.lyricOffset, 0.5);

await Playback.retryLyrics();
assert.equal(Playback.lyricOffset, 0.5);
assert.ok(Playback.lyrics !== null);

// Taken out and brought back.
Library.hide(singles.tracks[0].id);
assert.equal(Library.snapshot.tracks.length, 9);
Library.showHidden();
assert.equal(Library.snapshot.tracks.length, 10);

// Repeat one.
Playback.repeat = 2;
Playback.play([singles.tracks[0]]);
await sleep(1900);
assert.ok(Playback.isPlaying && Playback.positionNow() < 700, 'repeat one');
assert.equal(session.meta.title, '乙');

fs.rmSync(out, { recursive: true });
console.log('scanner and player tests passed');
process.exit(0);
