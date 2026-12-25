import codecs from 'libisle_codecs.so';

export interface Probe {
  duration: number;
  codec: string;
  sampleRate: number;
  channels: number;
  bits: number;
  bitRate: number;
  tags: Record<string, string>;
}

/** The bundled decoder (FFmpeg, audio only): the formats and tags the system leaves out. */
export class Codecs {
  /** Null when the file can't be read. Tag names come back in lower case. */
  static async probe(path: string): Promise<Probe | null> {
    try {
      const found = JSON.parse(await codecs.probe(path)) as Probe;
      const tags: Record<string, string> = {};
      Object.keys(found.tags).forEach((key: string) => {
        tags[key.toLowerCase()] = found.tags[key];
      });
      found.tags = tags;
      return found;
    } catch (_) {
      return null;
    }
  }

  static async cover(path: string, target: string): Promise<boolean> {
    try {
      return await codecs.cover(path, target);
    } catch (_) {
      return false;
    }
  }

  /** Decodes part of a file (ms; end 0 = to the end) into a .wav or .flac; throws when that fails. */
  static async convert(path: string, target: string, start: number, end: number, tags: string[], picture: string): Promise<void> {
    await codecs.convert(path, target, start / 1000, end / 1000, tags, picture);
  }
}
