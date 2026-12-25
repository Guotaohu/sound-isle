import { bundleManager, ConfigurationConstant, UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { App } from '../App';
import { Library } from '../library/Library';
import { Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { Ui } from '../ui/Theme';

export default class EntryAbility extends UIAbility {
  onCreate(): void {
    App.context = this.context;
    App.version = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    Prefs.init();
    Library.init();
    Playback.init();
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
