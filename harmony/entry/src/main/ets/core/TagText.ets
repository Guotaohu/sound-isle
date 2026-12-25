import { decodeAs } from './CueSheet';

/** True when a tag was mangled by a wrong text encoding, e.g. "????????" or U+FFFD marks. */
export function looksBroken(value: string): boolean {
  const text = value.trim();
  if (text.length === 0 || text.includes('\uFFFD') || text.includes('??')) {
    return true;
  }
  const questions = text.split('?').length - 1;
  return questions >= 2 && questions * 2 >= text.length;
}

/** Chinese tags saved in GBK but read as Latin-1 look like "Ô­À´ÄãÊ²Ã´". Turns them back into Chinese; "" when it isn't one. */
export function repairMojibake(value: string): string {
  let high = 0;
  const bytes = new Uint8Array(value.length);
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code > 0xFF) {
      return '';
    }
    high += code >= 0x80 ? 1 : 0;
    bytes[i] = code;
  }
  if (high < 2) {
    return '';
  }
  const text = decodeAs(bytes, 'gb18030', true) ?? '';
  // Every high byte must have become part of a Chinese character; "Beyoncé Ü" stays as it is.
  return !text.includes('\uFFFD') && /[\u3400-\u9FFF]/.test(text) && !/[\u0080-\u00FF]/.test(text) ? text : '';
}

/** A usable tag value, or "" when it is empty or broken. */
export function cleanTag(value: string | undefined): string {
  const text = (value ?? '').replace(/\0/g, '').trim();
  return repairMojibake(text) || (looksBroken(text) ? '' : text);
}

/**
 * How likely a picture next to the music is the front cover: "专辑 封面", "cover", "folder" and "front" count;
 * the back, the disc and booklet pages do not. 0 means no.
 */
export function coverScore(stem: string, songs: string[], onlyPicture: boolean): number {
  const name = stem.trim().toLowerCase();
  if (songs.includes(name)) {
    return 100;
  }
  if (['cover', 'folder', 'front', '封面', '正面', 'album', 'albumart', 'albumartlarge'].includes(name)) {
    return 90;
  }
  if (['封底', '背面', 'back', 'inlay', 'inside', 'booklet', '内页', 'tray', 'disc', 'cd', '碟'].some((w: string) => name.includes(w))) {
    return 0;
  }
  if (['封面', 'cover', 'front', 'folder', '正面'].some((w: string) => name.includes(w))) {
    return 80;
  }
  return onlyPicture ? 50 : 0;
}

/** "03 稳稳的幸福.flac", safe as a file name. */
export function exportName(track: number, title: string, ext: string): string {
  const safe = title.replace(/[\/\\:*?"<>|\n\r]/g, ' ').trim().substring(0, 80) || '未命名';
  return (track > 0 ? ('' + track).padStart(2, '0') + ' ' : '') + safe + '.' + ext;
}
