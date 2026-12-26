// Tests for the parts without screens: lyrics, CUE sheets, names, tags and play order.
// node tests/run.mjs <folder of the "typescript" package>   (ffmpeg makes the tagged sample files)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { execFileSync } from 'node:child_process';

const require = createRequire(import.meta.url);
const ts = require(path.resolve(process.argv[2]));
const root = path.resolve(import.meta.dirname, '../entry/src/main/ets');
const out = fs.mkdtempSync(path.join(os.tmpdir(), 'isle-'));

// Stand-ins for the two system modules, with a handful of characters.
const hans = { 孫: '孙', 陳: '陈', 樂: '乐' };
const latin = { 孙: 'sūn', 燕: 'yàn', 姿: 'zī', 陈: 'chén', 奕: 'yì', 迅: 'xùn' };
const table = { 'Hant-Hans': hans, 'Any-Latn': latin };
globalThis.stubs = {
  util: { TextDecoder: { create: (e, o) => ({ decodeToString: (d) => new TextDecoder(e, o).decode(d) }) } },
  i18n: { Transliterator: { getInstance: (id) => ({ transform: (s) => [...s].map((c) => table[id]?.[c] ?? c).join('') }) } },
};
for (const name of ['CoverMotion', 'Lyrics', 'CueSheet', 'TextKeys', 'Tags', 'TagText', 'PlayOrder']) {
  let text = ts.transpileModule(fs.readFileSync(`${root}/core/${name}.ets`, 'utf8'),
    { compilerOptions: { target: 'ES2021', module: 'ESNext' } }).outputText;
  text = text.replace(/import \{(.*?)\} from '@kit\..*?';/g, 'const {$1} = globalThis.stubs;').replace(/from '\.\/(\w+)'/g, "from './$1.mjs'");
  fs.writeFileSync(`${out}/${name}.mjs`, text);
}
const { Lyrics, clock } = await import(`${out}/Lyrics.mjs`);
const { CueSheet, decodeText } = await import(`${out}/CueSheet.mjs`);
const { TextKeys, SearchKey, SearchQuery } = await import(`${out}/TextKeys.mjs`);
const { readTags } = await import(`${out}/Tags.mjs`);
const { cleanTag, coverScore, exportName } = await import(`${out}/TagText.mjs`);
const { PlayOrder } = await import(`${out}/PlayOrder.mjs`);

const { discFocus, nearestAlbum, shouldCollapse } = await import(`${out}/CoverMotion.mjs`);
assert.equal(shouldCollapse(120, 0), true);
assert.equal(shouldCollapse(30, 900), true);
assert.equal(shouldCollapse(5, 900), false);
assert.equal(shouldCollapse(60, 100), false);
assert.equal(shouldCollapse(160, -900), false);
assert.equal(discFocus(2, 2), 1);
assert.equal(discFocus(2.25, 2), 0.5);
assert.equal(discFocus(1.75, 2), 0.5);
assert.equal(discFocus(2.5, 2), 0);
assert.equal(discFocus(2.5, 3), 0);
assert.equal(discFocus(10, 2), 0);
assert.equal(nearestAlbum(-3, 5), 0);
assert.equal(nearestAlbum(8, 3), 2);
assert.equal(nearestAlbum(2.5, 5), 3);
assert.equal(nearestAlbum(5, 0), 0);

// Lyrics
const lyrics = Lyrics.parse('[ti:测试]\n[offset:100]\n[00:01.20][00:03.02]第一句\n[00:02.30]第二句\n[00:03.02]下一行\n[00:04.00]', 't');
assert.equal(lyrics.lines.length, 4);
assert.ok(Math.abs(lyrics.lines[0].time - 1.3) < 1e-4);
assert.equal(lyrics.lines[2].text, '第一句\n下一行');
assert.equal(lyrics.index(1.0), -1);
assert.equal(lyrics.index(2.5), 1);
assert.equal(Lyrics.parse('只是一行\n第三行', 't').plain, '只是一行\n第三行');
assert.equal(Lyrics.parse('[ar:演唱者]', 't'), null);
assert.deepEqual(Lyrics.parse(lyrics.toLrc(), 't').lines.map((l) => l.text), lyrics.lines.map((l) => l.text));
assert.equal(clock(3661), '1:01:01');
assert.equal(clock(187), '3:07');

// CUE, in UTF-8 and GBK
const cue = 'REM GENRE Pop\nREM DATE 2015\nPERFORMER "陈奕迅"\nTITLE "准备中"\nFILE "陈奕迅.准备中.wav" WAVE\n  TRACK 01 AUDIO\n    TITLE "第一首"\n' +
  '    INDEX 01 00:00:00\n  TRACK 02 AUDIO\n    TITLE "第二首"\n    PERFORMER "陈奕迅 & 嘉宾"\n    INDEX 00 03:58:10\n    INDEX 01 04:00:37\n' +
  '  TRACK 03 AUDIO\n    TITLE "第三首"\n    INDEX 01 08:12:00\n';
const gbk = execFileSync('iconv', ['-f', 'utf-8', '-t', 'gbk'], { input: cue });
for (const data of [Buffer.from(cue), gbk]) {
  const sheet = CueSheet.parse(decodeText(new Uint8Array(data)));
  assert.equal(sheet.title, '准备中');
  assert.equal(sheet.performer, '陈奕迅');
  assert.equal(sheet.date, '2015');
  assert.equal(sheet.files[0].name, '陈奕迅.准备中.wav');
  assert.deepEqual(sheet.files[0].entries.map((e) => e.title), ['第一首', '第二首', '第三首']);
  assert.equal(sheet.files[0].entries[1].performer, '陈奕迅 & 嘉宾');
  assert.ok(Math.abs(sheet.files[0].entries[1].start - (240 + 37 / 75)) < 1e-4);
}
assert.deepEqual(['准备中 CD2', 'Disc 1', '第二张', '准备中'].map((n) => CueSheet.discNumber(n)), [2, 1, 2, 0]);

// Names and search
assert.equal(TextKeys.identity('孫燕姿'), TextKeys.identity('孙燕姿'));
assert.equal(TextKeys.pinyin('陳奕迅').full, 'chenyixun');
assert.ok(TextKeys.sameName('Album (Deluxe)', 'album'));
const key = new SearchKey(['遇见', '孫燕姿'], 'FLAC');
for (const [q, hit] of [['syz', true], ['sunyan', true], ['孙燕', true], ['flac', true], ['zjl', false]]) {
  assert.equal(key.matches(new SearchQuery(q)), hit, q);
}

// Tags inside real files
const words = '[00:01.00]你好\n[00:02.00]世界';
for (const [ext, codec, extra] of [['mp3', 'libmp3lame', []], ['mp3', 'libmp3lame', ['-id3v2_version', '3']], ['flac', 'flac', []], ['m4a', 'aac', []]]) {
  const file = `${out}/a.${ext}`;
  execFileSync('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'sine=d=1', '-c:a', codec, ...extra, '-metadata', `lyrics=${words}`,
    '-metadata', 'disc=2/3', '-metadata', 'track=5/9', '-metadata', 'date=2015', '-metadata', 'album_artist=孫燕姿', file]);
  const data = fs.readFileSync(file);
  const tags = readTags((o, n) => new Uint8Array(data.subarray(o, o + n)), data.length);
  const label = ext + extra.join(' ');
  if (ext !== 'mp3') assert.equal(tags.lyrics, words, label);
  assert.equal(parseInt(tags.disc), 2, label);
  assert.equal(parseInt(tags.track), 5, label);
  assert.equal(tags.year, '2015', label);
  assert.equal(tags.albumArtist, '孫燕姿', label);
}
// ffmpeg can't write USLT, so build one: UTF-16 with a BOM, as iTunes and most taggers do.
const wide = (s) => Buffer.concat([Buffer.from([0xff, 0xfe]), Buffer.from(s, 'utf16le')]);
const body = Buffer.concat([Buffer.from([1]), Buffer.from('chi'), wide(''), Buffer.from([0, 0]), wide(words)]);
const frame = Buffer.concat([Buffer.from('USLT'), Buffer.from([0, 0, body.length >> 8, body.length & 255, 0, 0]), body]);
const tag = Buffer.concat([Buffer.from('ID3'), Buffer.from([3, 0, 0, 0, 0, frame.length >> 7, frame.length & 127]), frame]);
assert.equal(readTags((o, n) => new Uint8Array(tag.subarray(o, o + n)), tag.length).lyrics, words);

// Play order
const order = new PlayOrder();
order.build(4, 1, false);
assert.deepEqual([order.next(1, false), order.next(3, false), order.next(3, true), order.previous(0, false)], [2, -1, 0, -1]);
order.insert(2, 1, false);
assert.deepEqual(order.upNext(1), [2, 3, 4]);
order.remove(2);
assert.deepEqual(order.upNext(1), [2, 3]);
order.build(20, 7, true);
const rest = order.upNext(7);
assert.equal(rest.length, 19);
assert.equal(new Set(rest).size, 19);
order.insert(8, 7, false);
assert.equal(order.next(7, false), 8);
order.insert(21, 7, true);
assert.equal(order.upNext(7).at(-1), 21);

order.build(5, 1, false);
order.move(1, 2, 0);
assert.deepEqual(order.upNext(1), [4, 2, 3]);

// Garbled tags: GBK read as Latin-1 comes back; real accents and question marks stay.
const garbled = Buffer.from(execFileSync('iconv', ['-f', 'utf-8', '-t', 'gbk'], { input: '原来你什么都不想要' })).toString('latin1');
assert.equal(cleanTag(garbled), '原来你什么都不想要');
for (const fine of ['Beyoncé', 'Sigur Rós – Ágætis byrjun', 'Why?', '周杰伦', 'Motörhead', 'Café Déjà Vu']) assert.equal(cleanTag(fine), fine);
assert.deepEqual(['????????', '  ', '\uFFFD\uFFFD'].map((v) => cleanTag(v)), ['', '', '']);
assert.ok(coverScore('陈奕迅 封面', [], false) > 0 && coverScore('封底', [], true) === 0 && coverScore('CD', [], true) === 0);
assert.ok(coverScore('cover', [], false) > coverScore('scan front', [], false) && coverScore('IMG_1', [], true) > 0 && coverScore('IMG_1', [], false) === 0);
assert.equal(exportName(3, 'A/B: 歌?', 'flac'), '03 A B  歌.flac');
const shifted = Lyrics.parse(new Lyrics(lyrics.lines, '', 't').toLrc(0.5), 't');
assert.ok(Math.abs(shifted.lines[0].time - 1.8) < 0.011);

fs.rmSync(out, { recursive: true });
console.log('all core tests passed');
