import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { ReadAt } from '../core/Tags';

/** Small helpers for files and pictures. */
export class Files {
  static exists(path: string): boolean {
    try {
      return path.length > 0 && fs.accessSync(path);
    } catch (_) {
      return false;
    }
  }

  static makeDir(path: string): void {
    if (!Files.exists(path)) {
      fs.mkdirSync(path, true);
    }
  }

  static remove(path: string): void {
    try {
      fs.unlinkSync(path);
    } catch (_) {
      // Not there.
    }
  }

  /** Empties a folder for temporary files: decoded and exported songs from last time. */
  static clearTemporary(folder: string): void {
    try {
      for (const name of fs.listFileSync(folder)) {
        if (name.startsWith('playing-')) {
          fs.unlinkSync(folder + '/' + name);
        } else if (name === 'songs') {
          fs.rmdirSync(folder + '/' + name);
        }
      }
    } catch (_) {
      // The system clears it when space runs low.
    }
  }

  static rename(from: string, to: string): void {
    fs.renameSync(from, to);
  }

  /** The bytes of a small file; empty when it can't be read or is bigger than the limit. */
  static bytes(path: string, limit: number): Uint8Array {
    let file: fs.File | null = null;
    try {
      file = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const size = fs.statSync(file.fd).size;
      return size > limit ? new Uint8Array(0) : Files.reader(file.fd)(0, size);
    } catch (_) {
      return new Uint8Array(0);
    } finally {
      Files.close(file);
    }
  }

  static reader(fd: number): ReadAt {
    return (offset: number, length: number): Uint8Array => {
      const buffer = new ArrayBuffer(length);
      const got = fs.readSync(fd, buffer, { offset: offset, length: length });
      return new Uint8Array(buffer, 0, got);
    };
  }

  static close(file: fs.File | null): void {
    if (file !== null) {
      try {
        fs.closeSync(file);
      } catch (_) {
        // Already closed.
      }
    }
  }

  static readText(path: string): string {
    try {
      return Files.exists(path) ? fs.readTextSync(path) : '';
    } catch (_) {
      return '';
    }
  }

  /** Written next to the old file first, so a crash never leaves half a library. */
  static writeText(path: string, text: string): void {
    const temp = path + '.tmp';
    const file = fs.openSync(temp, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    try {
      fs.writeSync(file.fd, text);
    } finally {
      Files.close(file);
    }
    fs.renameSync(temp, path);
  }

  /** A picture scaled so its longer side is at most limit pixels. */
  static async decode(source: image.ImageSource, limit: number): Promise<image.PixelMap> {
    const size = (await source.getImageInfo()).size;
    const scale = Math.min(1, limit / Math.max(size.width, size.height));
    const options: image.DecodingOptions = {
      editable: true,
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
      desiredSize: {
        width: Math.max(1, Math.round(size.width * scale)),
        height: Math.max(1, Math.round(size.height * scale))
      }
    };
    return source.createPixelMap(options);
  }

  static async loadPicture(path: string, limit: number): Promise<image.PixelMap> {
    const source = image.createImageSource(path);
    try {
      return await Files.decode(source, limit);
    } finally {
      source.release();
    }
  }

  /** Picture bytes kept as a JPEG of moderate size. */
  static async savePicture(data: ArrayBuffer, path: string, limit: number): Promise<boolean> {
    try {
      const source = image.createImageSource(data);
      const picture = await Files.decode(source, limit);
      source.release();
      return await Files.savePixels(picture, path);
    } catch (_) {
      return false;
    }
  }

  static async savePixels(picture: image.PixelMap, path: string): Promise<boolean> {
    let file: fs.File | null = null;
    const packer = image.createImagePacker();
    try {
      file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE);
      const options: image.PackingOption = { format: 'image/jpeg', quality: 90 };
      await packer.packToFile(picture, file.fd, options);
      return true;
    } catch (_) {
      Files.remove(path);
      return false;
    } finally {
      Files.close(file);
      packer.release();
      picture.release();
    }
  }
}
