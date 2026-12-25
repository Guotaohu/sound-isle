import { formBindingData, formProvider } from '@kit.FormKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { App } from '../App';
import { Files } from '../library/Files';

/** What the desktop card shows. */
export interface CardState {
  title: string;
  artist: string;
  art: string;
  playing: boolean;
  favorite: boolean;
  line: string;
}

/** The same with a small copy of the cover, which is all a card may load. */
interface StoredState {
  state: CardState;
  picture: string;
}

/**
 * The music card on the desktop (桌面卡片). The card itself runs in another process, so its last state and the
 * list of cards are kept in small files that both sides can read.
 */
export class Card {
  private static shown: string = '';
  private static art: string = '';
  private static picture: string = '';
  /** Card id → the picture it already has. */
  private static sent: Map<string, string> = new Map();

  /** Called by the card's own process. */
  static cards(dir: string): string[] {
    try {
      return JSON.parse(Files.readText(dir + '/cards.json') || '[]') as string[];
    } catch (_) {
      return [];
    }
  }

  static setCards(dir: string, ids: string[]): void {
    Files.writeText(dir + '/cards.json', JSON.stringify(ids));
  }

  static binding(dir: string, wide: boolean): formBindingData.FormBindingData {
    let stored: StoredState | null = null;
    try {
      stored = JSON.parse(Files.readText(dir + '/card.json')) as StoredState;
      stored.state.playing = false;
    } catch (_) {
      // Nothing played yet.
    }
    const values = Card.values(stored?.state ?? null, stored?.picture ?? '', true);
    values['wide'] = wide;
    return formBindingData.createFormBindingData(values);
  }

  private static values(state: CardState | null, picture: string, withPicture: boolean): Record<string, Object> {
    const values: Record<string, Object> = {
      'title': state?.title ?? '声屿', 'artist': state?.artist ?? '点一下，继续听歌', 'line': state?.line ?? '',
      'playing': state?.playing ?? false, 'favorite': state?.favorite ?? false
    };
    if (!withPicture) {
      return values;
    }
    values['picture'] = '';
    try {
      if (picture.length > 0) {
        const name = picture.substring(picture.lastIndexOf('/') + 1);
        const images: Record<string, number> = {};
        images[name] = fs.openSync(picture, fs.OpenMode.READ_ONLY).fd;
        values['picture'] = name;
        values['formImages'] = images;
      }
    } catch (_) {
      // The card shows a note instead.
    }
    return values;
  }

  /** Called by the app whenever the song, the line or the state changes. */
  static async show(state: CardState): Promise<void> {
    const text = JSON.stringify(state);
    if (text === Card.shown) {
      return;
    }
    Card.shown = text;
    const dir = App.context.filesDir;
    if (state.art !== Card.art) {
      Card.art = state.art;
      const old = Card.picture;
      Card.picture = '';
      if (state.art.length > 0) {
        try {
          const target = dir + '/card-' + Date.now().toString(36) + '.jpg';
          if (await Files.savePixels(await Files.loadPicture(state.art, 320), target)) {
            Card.picture = target;
          }
        } catch (_) {
          // No picture then.
        }
      }
      Files.remove(old);
      if (Card.shown !== text) {
        return;
      }
    }
    try {
      const stored: StoredState = { state: state, picture: Card.picture };
      Files.writeText(dir + '/card.json', JSON.stringify(stored));
    } catch (_) {
      // Only matters after a restart.
    }
    for (const id of Card.cards(dir)) {
      Card.update(id, state);
    }
  }

  /** The picture goes along only when it changed: the line of lyrics changes far more often. */
  private static async update(id: string, state: CardState): Promise<void> {
    const picture = Card.picture;
    const values = Card.values(state, picture, Card.sent.get(id) !== picture);
    Card.sent.set(id, picture);
    try {
      await formProvider.updateForm(id, formBindingData.createFormBindingData(values));
    } catch (_) {
      Card.sent.delete(id);
    }
    const images = values['formImages'] as Record<string, number> | undefined;
    if (images !== undefined) {
      Object.keys(images).forEach((name: string) => fs.closeSync(images[name]));
    }
  }
}
