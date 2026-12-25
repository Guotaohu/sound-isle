import { http } from '@kit.NetworkKit';
import { App } from '../App';
import { Lyrics } from '../core/Lyrics';
import { TextKeys, UNKNOWN_ARTIST } from '../core/TextKeys';

/** One result of a lyrics search, from LRCLIB or NetEase. */
export class LyricCandidate {
  title: string = '';
  artist: string = '';
  album: string = '';
  /** Seconds; 0 when not known. */
  duration: number = 0;
  source: string = '';
  synced: boolean = true;
  /** Ready lyrics (LRCLIB), or null when they still have to be fetched (NetEase). */
  lyrics: Lyrics | null = null;
  neteaseId: number = 0;
}

/** An encyclopedia article picked for an album or a singer. */
export interface WikiProfile {
  title: string;
  extract: string;
  link: string;
}

export interface WikiResult {
  pageid: number;
  title: string;
}

// The parts of each service's answers that are used.
interface LrclibItem { trackName?: string; artistName?: string; albumName?: string; duration?: number; syncedLyrics?: string; plainLyrics?: string; }
interface Named { name?: string; }
interface NeteaseSong { id: number; name?: string; artists?: Named[]; album?: Named; duration?: number; }
interface NeteaseAlbum { name?: string; artist?: Named; picUrl?: string; }
interface NeteaseArtist { name?: string; img1v1Url?: string; picUrl?: string; }
interface NeteaseResult { songs?: NeteaseSong[]; albums?: NeteaseAlbum[]; artists?: NeteaseArtist[]; }
interface NeteaseSearch { result?: NeteaseResult; }
interface NeteaseText { lyric?: string; }
interface NeteaseLyric { lrc?: NeteaseText; }
interface ITunesAlbum { collectionName?: string; artistName?: string; releaseDate?: string; artworkUrl100?: string; }
interface ITunesSearch { results?: ITunesAlbum[]; }
interface ReleaseGroup { id: string; title?: string; score?: number; }
interface WikiThumb { source?: string; }
interface WikiPage { title?: string; index?: number; description?: string; thumbnail?: WikiThumb; extract?: string; }
interface WikiQuery { pages?: WikiPage[]; search?: WikiResult[]; }
interface WikiSearch { query?: WikiQuery; }

class Scored {
  readonly item: LyricCandidate;
  readonly score: number;

  constructor(item: LyricCandidate, score: number) {
    this.item = item;
    this.score = score;
  }
}

const NETEASE_BROWSER = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36';
const MUSICIAN = /歌手|音乐|音樂|乐队|樂隊|乐团|樂團|组合|組合|艺人|藝人|唱作|作曲|说唱|說唱|偶像|演员|演員|singer|musician|band|rapper|songwriter|composer|vocalist|duo|group|producer|actor|actress/i;

/**
 * Online lookups, with the same matching rules as the Mac and Android apps: a result counts only when the title
 * matches and the length is close, so a song is rather left without lyrics than given someone else's.
 * Every function throws only when no service could be reached.
 */
export class MusicServices {
  private static lastMusicBrainz: number = 0;

  private static query(pairs: string[][]): string {
    return pairs.map((p: string[]) => p[0] + '=' + encodeURIComponent(p[1])).join('&');
  }

  private static async request(address: string, netease: boolean, type: http.HttpDataType): Promise<http.HttpResponse> {
    const client = http.createHttp();
    const header: Record<string, string> = {
      'User-Agent': netease ? NETEASE_BROWSER : 'SoundIsle-HarmonyOS/' + App.version + ' (https://github.com/Guotaohu/sound-isle)'
    };
    if (netease) {
      header['Referer'] = 'https://music.163.com/';
    }
    try {
      return await client.request(address, {
        method: http.RequestMethod.GET, header: header, expectDataType: type,
        connectTimeout: 12000, readTimeout: 20000, maxLimit: 15 * 1024 * 1024
      });
    } finally {
      client.destroy();
    }
  }

  /** The body of a good answer; throws for everything else. */
  private static async get(address: string, netease: boolean = false): Promise<string> {
    const answer = await MusicServices.request(address, netease, http.HttpDataType.STRING);
    if (answer.responseCode !== 200) {
      throw new Error('HTTP ' + answer.responseCode);
    }
    return answer.result as string;
  }

  /** The bytes of a picture, or null when it can't be had. */
  static async download(address: string): Promise<ArrayBuffer | null> {
    const answer = await MusicServices.request(address, address.includes('music.126.net'), http.HttpDataType.ARRAY_BUFFER);
    const data = answer.result as ArrayBuffer;
    return answer.responseCode === 200 && data.byteLength > 0 ? data : null;
  }

  /** Tries the sources in order until one has an answer; throws when none could be reached. */
  private static async first<T>(sources: (() => Promise<T | null>)[]): Promise<T | null> {
    let reached = false;
    for (const source of sources) {
      try {
        const found = await source();
        reached = true;
        if (found !== null) {
          return found;
        }
      } catch (_) {
        // This one is unreachable; the next may not be.
      }
    }
    if (!reached) {
      throw new Error('offline');
    }
    return null;
  }

  // Lyrics

  static async searchLrclib(term: string): Promise<LyricCandidate[]> {
    const items = JSON.parse(await MusicServices.get('https://lrclib.net/api/search?' + MusicServices.query([['q', term]]))) as LrclibItem[];
    const result: LyricCandidate[] = [];
    for (const item of items) {
      const lyrics = Lyrics.parse(item.syncedLyrics || item.plainLyrics || '', 'LRCLIB');
      if (lyrics === null) {
        continue;
      }
      const c = new LyricCandidate();
      c.title = item.trackName ?? '';
      c.artist = item.artistName ?? '';
      c.album = item.albumName ?? '';
      c.duration = item.duration ?? 0;
      c.source = 'LRCLIB';
      c.synced = lyrics.synced;
      c.lyrics = lyrics;
      result.push(c);
    }
    return result;
  }

  private static async netease(term: string, type: string): Promise<NeteaseResult> {
    const body = await MusicServices.get('https://music.163.com/api/search/get/web?' +
      MusicServices.query([['s', term], ['type', type], ['limit', '20'], ['offset', '0']]), true);
    return (JSON.parse(body) as NeteaseSearch).result ?? {};
  }

  static async searchNetease(term: string): Promise<LyricCandidate[]> {
    const songs = (await MusicServices.netease(term, '1')).songs ?? [];
    return songs.map((s: NeteaseSong) => {
      const c = new LyricCandidate();
      c.title = s.name ?? '';
      c.artist = (s.artists ?? []).map((a: Named) => a.name ?? '').join(' / ');
      c.album = s.album?.name ?? '';
      c.duration = (s.duration ?? 0) / 1000;
      c.source = '网易云音乐';
      c.neteaseId = s.id;
      return c;
    });
  }

  /** The lyrics of a candidate; null when it has none. */
  static async resolve(candidate: LyricCandidate): Promise<Lyrics | null> {
    if (candidate.lyrics !== null) {
      return candidate.lyrics;
    }
    const body = await MusicServices.get('https://music.163.com/api/song/lyric?' +
      MusicServices.query([['id', '' + candidate.neteaseId], ['lv', '-1'], ['kv', '-1'], ['tv', '-1']]), true);
    return Lyrics.parse((JSON.parse(body) as NeteaseLyric).lrc?.lyric ?? '', '网易云音乐');
  }

  /** Lyrics without asking: LRCLIB under the original and the other script, then NetEase. */
  static async autoLyrics(title: string, artist: string, album: string, duration: number): Promise<Lyrics | null> {
    const known = artist === UNKNOWN_ARTIST ? '' : artist;
    const term = (title + ' ' + known).trim();
    let plain: Lyrics | null = null;
    const synced = await MusicServices.first<Lyrics>([
      async (): Promise<Lyrics | null> => {
        const best = await MusicServices.bestLrclib(term, title, known, album, duration);
        const lyrics = best?.lyrics?.withSource('LRCLIB · 自动匹配') ?? null;
        if (lyrics !== null && !lyrics.synced) {
          plain = lyrics;
          return null;
        }
        return lyrics;
      },
      async (): Promise<Lyrics | null> => {
        const best = MusicServices.best(await MusicServices.searchNetease(term), title, known, '', duration);
        const lyrics = best === null ? null : await MusicServices.resolve(best.item);
        return lyrics !== null && lyrics.synced ? lyrics.withSource('网易云音乐 · 自动匹配') : null;
      }
    ]);
    return synced ?? plain;
  }

  private static async bestLrclib(term: string, title: string, artist: string, album: string, duration: number): Promise<LyricCandidate | null> {
    const terms = new Set([term, TextKeys.simplified(term), TextKeys.traditional(term)]);
    let best: Scored | null = null;
    let reached = false;
    for (const t of Array.from(terms)) {
      try {
        const found = MusicServices.best(await MusicServices.searchLrclib(t), title, artist, album, duration);
        reached = true;
        if (found !== null && (best === null || found.score > best.score)) {
          best = found;
        }
      } catch (_) {
        continue;
      }
      if (best !== null && best.score >= 18) {
        break;
      }
    }
    if (!reached) {
      throw new Error('offline');
    }
    return best?.item ?? null;
  }

  private static best(list: LyricCandidate[], title: string, artist: string, album: string, duration: number): Scored | null {
    let best: Scored | null = null;
    for (const c of list) {
      const timed = duration > 0 && c.duration > 0;
      const off = Math.abs(c.duration - duration);
      if (!TextKeys.sameName(c.title, title) || (timed && off > 4)) {
        continue;
      }
      const artistFits = artist.length > 0 && c.artist.split(' / ').some((a: string) => TextKeys.sameArtist(a, artist));
      // Another singer's song of the same name counts only when its length is (almost) the same.
      if (!artistFits && (!timed || off > 2)) {
        continue;
      }
      const score = (artistFits ? 8 : 0) + (timed ? 4 - off : 0) + (c.synced ? 10 : 0) +
        (album.length > 0 && TextKeys.sameName(c.album, album) ? 3 : 0);
      if (best === null || score > best.score) {
        best = new Scored(c, score);
      }
    }
    return best;
  }

  // Album years and covers

  private static countries(text: string): string[] {
    return TextKeys.hasHan(text) ? ['tw', 'cn'] : ['us'];
  }

  private static async iTunes(album: string, artist: string, country: string): Promise<ITunesAlbum[]> {
    const term = artist === UNKNOWN_ARTIST ? album : artist + ' ' + album;
    const body = await MusicServices.get('https://itunes.apple.com/search?' +
      MusicServices.query([['term', term], ['entity', 'album'], ['limit', '25'], ['country', country]]));
    return ((JSON.parse(body) as ITunesSearch).results ?? []).filter((a: ITunesAlbum) => {
      return TextKeys.sameName(a.collectionName ?? '', album) && TextKeys.sameArtist(a.artistName ?? '', artist);
    });
  }

  private static async musicBrainz(album: string, artist: string): Promise<Record<string, Object>[]> {
    // MusicBrainz asks for at most one request a second.
    const pause = 1100 - (Date.now() - MusicServices.lastMusicBrainz);
    MusicServices.lastMusicBrainz = Date.now() + Math.max(0, pause);
    if (pause > 0) {
      await new Promise<void>((done: () => void) => {
        setTimeout(done, pause);
      });
    }
    let q = 'releasegroup:"' + album.replace(/"/g, '') + '"';
    if (artist !== UNKNOWN_ARTIST) {
      q += ' AND artist:"' + artist.replace(/"/g, '') + '"';
    }
    const body = await MusicServices.get('https://musicbrainz.org/ws/2/release-group/?' +
      MusicServices.query([['query', q], ['fmt', 'json'], ['limit', '10']]));
    const groups = ((JSON.parse(body) as Record<string, Object>)['release-groups'] ?? []) as Record<string, Object>[];
    return groups.filter((g: Record<string, Object>) => {
      const group = g as Object as ReleaseGroup;
      const credits = (g['artist-credit'] ?? []) as Named[];
      return (group.score ?? 0) >= 80 && TextKeys.sameName(group.title ?? '', album) &&
        (artist === UNKNOWN_ARTIST || credits.some((c: Named) => TextKeys.sameArtist(c.name ?? '', artist)));
    });
  }

  private static earliest(dates: string[]): number | null {
    const years = dates.map((d: string) => parseInt(d.substring(0, 4), 10)).filter((y: number) => y > 1000);
    years.sort((a: number, b: number) => a - b);
    return years.length > 0 ? years[0] : null;
  }

  /** The year an album first came out; 0 when unsure. */
  static async albumYear(album: string, artist: string): Promise<number> {
    const sources: (() => Promise<number | null>)[] = MusicServices.countries(album + artist).map((country: string) => {
      return async (): Promise<number | null> => {
        const albums = await MusicServices.iTunes(album, artist, country);
        return MusicServices.earliest(albums.map((a: ITunesAlbum) => a.releaseDate ?? ''));
      };
    });
    sources.push(async (): Promise<number | null> => {
      const groups = await MusicServices.musicBrainz(album, artist);
      return MusicServices.earliest(groups.map((g: Record<string, Object>) => (g['first-release-date'] ?? '') as string));
    });
    return (await MusicServices.first<number>(sources)) ?? 0;
  }

  /** Where to find the cover of an album; "" when unsure. */
  static async albumCover(album: string, artist: string): Promise<string> {
    const sources: (() => Promise<string | null>)[] = MusicServices.countries(album + artist).map((country: string) => {
      return async (): Promise<string | null> => {
        const found = (await MusicServices.iTunes(album, artist, country)).find((a: ITunesAlbum) => !!a.artworkUrl100);
        return found?.artworkUrl100?.replace('100x100bb', '1000x1000bb') ?? null;
      };
    });
    sources.push(async (): Promise<string | null> => {
      const albums = (await MusicServices.netease(artist === UNKNOWN_ARTIST ? album : album + ' ' + artist, '10')).albums ?? [];
      const found = albums.find((a: NeteaseAlbum) => TextKeys.sameName(a.name ?? '', album) &&
        TextKeys.sameArtist(a.artist?.name ?? '', artist) && (a.picUrl ?? '').startsWith('http'));
      return found ? (found.picUrl as string).replace('http://', 'https://') + '?param=1000y1000' : null;
    });
    sources.push(async (): Promise<string | null> => {
      const groups = await MusicServices.musicBrainz(album, artist);
      return groups.length > 0 ? 'https://coverartarchive.org/release-group/' + (groups[0]['id'] as string) + '/front-500' : null;
    });
    return (await MusicServices.first<string>(sources)) ?? '';
  }

  /** Where to find a photo of a singer or band; "" when unsure. */
  static async artistPhoto(name: string): Promise<string> {
    const locales = TextKeys.hasHan(name) ? ['zh', 'en'] : ['en', 'zh'];
    const sources: (() => Promise<string | null>)[] = locales.map((locale: string) => {
      return (): Promise<string | null> => MusicServices.wikipediaPhoto(name, locale);
    });
    sources.push(async (): Promise<string | null> => {
      for (const a of (await MusicServices.netease(name, '100')).artists ?? []) {
        // 5639395138885805 is NetEase's grey placeholder.
        const picture = [a.img1v1Url ?? '', a.picUrl ?? ''].find((p: string) => p.startsWith('http') && !p.includes('5639395138885805'));
        if (picture && TextKeys.sameName(a.name ?? '', name)) {
          return picture.replace('http://', 'https://') + '?param=800y800';
        }
      }
      return null;
    });
    return (await MusicServices.first<string>(sources)) ?? '';
  }

  static async searchWiki(term: string, locale: string): Promise<WikiResult[]> {
    const body = await MusicServices.get('https://' + locale + '.wikipedia.org/w/api.php?' + MusicServices.query([
      ['action', 'query'], ['format', 'json'], ['formatversion', '2'], ['list', 'search'], ['srsearch', term], ['srlimit', '10']
    ]));
    return (JSON.parse(body) as WikiSearch).query?.search ?? [];
  }

  /** The introduction of an article; null when it has none. */
  static async wikiProfile(result: WikiResult, locale: string): Promise<WikiProfile | null> {
    const pairs = [
      ['action', 'query'], ['format', 'json'], ['formatversion', '2'], ['prop', 'extracts'], ['exintro', '1'],
      ['explaintext', '1'], ['redirects', '1'], ['pageids', '' + result.pageid]
    ];
    if (locale === 'zh') {
      pairs.push(['variant', 'zh-cn']);
    }
    const body = await MusicServices.get('https://' + locale + '.wikipedia.org/w/api.php?' + MusicServices.query(pairs));
    const page = ((JSON.parse(body) as WikiSearch).query?.pages ?? [])[0];
    if (!page?.extract) {
      return null;
    }
    const profile: WikiProfile = {
      title: page.title ?? result.title, extract: page.extract.trim(),
      link: 'https://' + locale + '.wikipedia.org/?curid=' + result.pageid
    };
    return profile;
  }

  private static async wikipediaPhoto(name: string, locale: string): Promise<string | null> {
    const body = await MusicServices.get('https://' + locale + '.wikipedia.org/w/api.php?' + MusicServices.query([
      ['action', 'query'], ['format', 'json'], ['formatversion', '2'], ['generator', 'search'],
      ['gsrsearch', name + (locale === 'zh' ? ' 歌手' : ' musician')], ['gsrlimit', '5'], ['gsrnamespace', '0'],
      ['prop', 'pageimages|description'], ['piprop', 'thumbnail'], ['pithumbsize', '700']
    ]));
    const wanted = TextKeys.identity(name).replace(/\s/g, '');
    const pages = (JSON.parse(body) as WikiSearch).query?.pages ?? [];
    pages.sort((a: WikiPage, b: WikiPage) => (a.index ?? 99) - (b.index ?? 99));
    const page = pages.find((p: WikiPage) => {
      const title = (p.title ?? '').replace(/\s*[（(].*$/, '');
      return !!p.thumbnail?.source && MUSICIAN.test(p.description ?? '') && TextKeys.identity(title).replace(/\s/g, '') === wanted;
    });
    return page?.thumbnail?.source ?? null;
  }
}
