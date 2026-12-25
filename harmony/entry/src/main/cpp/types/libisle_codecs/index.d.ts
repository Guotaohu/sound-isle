/** Tags and details of a music file, as JSON. */
export const probe: (path: string) => Promise<string>;
/** Writes the picture inside a music file to target; false when there is none. */
export const cover: (path: string, target: string) => Promise<boolean>;
/** Decodes start to end (seconds; end 0 = the whole rest) into a .wav or .flac file. tags: key, value, key, value… */
export const convert: (path: string, target: string, start: number, end: number, tags: string[], picture: string) => Promise<void>;
