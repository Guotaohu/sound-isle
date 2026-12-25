import { bundleManager, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { rpc } from '@kit.IPCKit';
import { App } from '../App';
import { Library } from '../library/Library';
import { Track } from '../library/Models';
import { Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { Ui } from '../ui/Theme';

/** The answer a card's button expects. */
class Done implements rpc.Parcelable {
  marshalling(messageSequence: rpc.MessageSequence): boolean {
    messageSequence.writeInt(0);
    return true;
  }

  unmarshalling(messageSequence: rpc.MessageSequence): boolean {
    messageSequence.readInt();
    return true;
  }
}

export default class EntryAbility extends UIAbility {
  onCreate(want: Want): void {
    App.context = this.context;
    App.version = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    Prefs.init();
    Library.init();
    Playback.init();
    this.answerCard();
    this.follow(want);
  }

  onNewWant(want: Want): void {
    this.follow(want);
  }

  /** The buttons of the desktop card work without opening the app. */
  private answerCard(): void {
    const button = (name: string, run: () => void): void => {
      try {
        this.callee.on(name, (data: rpc.MessageSequence): rpc.Parcelable => {
          data.readString();
          run();
          return new Done();
        });
      } catch (_) {
        // The card then only opens the app.
      }
    };
    button('toggle', () => Playback.toggle());
    button('next', () => Playback.next());
    button('previous', () => Playback.previous());
    button('favorite', () => {
      if (Playback.current !== null) {
        Library.toggleFavorite(Playback.current.id);
        Playback.report();
      }
    });
  }

  /** Why the app was opened: a file from 文件管理, a shortcut on its icon, or the card. */
  private async follow(want: Want): Promise<void> {
    let shortcut = want.parameters?.['shortcut'] as string | undefined;
    if (want.parameters?.['params']) {
      // From the card: the parameters arrive as text.
      try {
        shortcut = (JSON.parse(want.parameters['params'] as string) as Record<string, string>)['shortcut'];
      } catch (_) {
        shortcut = undefined;
      }
    }
    if (shortcut === 'search') {
      Ui.nowPlaying = false;
      Ui.pages.popToName('search');
      if (!Ui.pages.getAllPathName().includes('search')) {
        Ui.open('search');
      }
    } else if (shortcut === 'shuffle') {
      Playback.play(Library.snapshot.songs, 0, true);
    } else if (shortcut === 'favorites') {
      Playback.play(Library.snapshot.songs.filter((t: Track) => Library.favorites.has(t.id)), 0, true);
    } else if (shortcut === 'player') {
      Ui.nowPlaying = true;
    }
    if (want.uri?.startsWith('file://')) {
      const track = await Library.openFiles([want.uri]);
      if (track !== null) {
        Playback.play([track]);
        Ui.nowPlaying = true;
      }
    }
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Index', () => {
      const main = stage.getMainWindowSync();
      main.setWindowLayoutFullScreen(true).catch(() => {
      });
      main.setWindowSystemBarProperties({ statusBarContentColor: '#FFFFFF' }).catch(() => {
      });
      this.measure(main);
      main.on('avoidAreaChange', () => this.measure(main));
    });
  }

  /** The room the status bar and the gesture bar take. */
  private measure(main: window.Window): void {
    const context = main.getUIContext();
    const top = main.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height;
    const bottom = main.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height;
    Ui.top = context.px2vp(top);
    Ui.bottom = context.px2vp(bottom);
  }

  onBackground(): void {
    Playback.save();
  }
}
