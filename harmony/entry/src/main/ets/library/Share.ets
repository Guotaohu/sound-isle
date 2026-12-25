import { fileUri } from '@kit.CoreFileKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { systemShare } from '@kit.ShareKit';
import { App } from '../App';
import { exportName } from '../core/TagText';
import { Codecs } from './Codecs';
import { Files } from './Files';
import { Library } from './Library';
import { Track } from './Models';

/**
 * Hands a song to 华为分享, WeChat and so on. A song inside a whole-album file goes out as its own lossless FLAC
 * with its name, tags and cover, as when dragging it out of the Mac app.
 */
export async function shareSong(track: Track): Promise<void> {
  const d = track.data;
  let path = d.path;
  try {
    if (track.isCuePart) {
      const folder = App.context.cacheDir + '/songs/' + track.id;
      path = folder + '/' + exportName(d.track, d.title, 'flac');
      if (!Files.exists(path)) {
        Library.notice = '正在把这首歌从整轨里取出来…';
        Files.makeDir(folder);
        const tags = ['title', d.title, 'artist', d.artist, 'album', d.album, 'album_artist', d.albumArtist,
          'track', d.track > 0 ? '' + d.track : '', 'disc', d.disc > 0 ? '' + d.disc : '', 'date', d.year, 'genre', d.genre];
        await Codecs.convert(d.path, folder + '/pending.flac', track.start, d.end, tags, d.art);
        Files.rename(folder + '/pending.flac', path);
      }
    }
    const data = new systemShare.SharedData({
      utd: utd.getUniformDataTypeByFilenameExtension(path.substring(path.lastIndexOf('.')), utd.UniformDataType.AUDIO),
      uri: fileUri.getUriFromPath(path), title: d.title, description: d.artist
    });
    await new systemShare.ShareController(data).show(App.context, {
      selectionMode: systemShare.SelectionMode.SINGLE, previewMode: systemShare.SharePreviewMode.DEFAULT
    });
  } catch (_) {
    Library.notice = '没能分享这首歌。';
  }
}
