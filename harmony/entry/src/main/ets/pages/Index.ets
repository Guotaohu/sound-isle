import { Library } from '../library/Library';
import { Track } from '../library/Models';
import { Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { EmptyNote, Glyph, Pill } from '../ui/Components';
import { AlbumGrid, AlbumPage, ArtistList, ArtistPage, SearchPage, SongList } from '../ui/Lists';
import { ImmersiveLyrics } from '../ui/LyricsViews';
import { MiniPlayer, NowPlaying } from '../ui/NowPlaying';
import { SettingsPage } from '../ui/Settings';
import { SongInfo } from '../ui/Sheets';
import { CoverLooks, Palette, Ui } from '../ui/Theme';
import { CoverFlow, Timeline } from '../ui/Views';

const TABS = ['专辑', '歌手', '歌曲', '收藏'];

@ComponentV2
struct Home {
  @Local tab: number = 0;

  @Computed
  get favorites(): Track[] {
    return Library.snapshot.songs.filter((t: Track) => Library.favorites.has(t.id));
  }

  @Computed
  get note(): string {
    if (Library.importing) {
      return '正在导入音乐…';
    }
    if (Library.scanning >= 0) {
      return '正在读取音乐… ' + Library.scanning + ' 个文件';
    }
    const s = Library.snapshot;
    return s.tracks.length > 0 ? s.tracks.length + ' 首歌曲 · ' + s.albums.length + ' 张专辑' : '';
  }

  @Builder
  viewButton(key: string, icon: Resource, label: string) {
    Glyph({ icon: icon, label: label, iconSize: 20, tint: Prefs.albumView === key ? Palette.text : Palette.tertiary, tapped: () => {
      Prefs.albumView = key;
      Prefs.put('albumView', key);
    } })
  }

  @Builder
  welcome() {
    Column() {
      if (Library.folder.length === 0) {
        EmptyNote({
          title: '欢迎使用声屿',
          note: '声屿会在手机的「下载」里建一个自己的音乐文件夹。把音乐放进去，或者直接从手机里选择音乐导入，声屿会读取里面的歌曲、歌词和 CUE 整轨专辑。'
        })
        Pill({ text: '创建音乐文件夹', icon: $r('app.media.ic_add'), prominent: true, tapped: () => {
          Library.createFolder();
        } })
      } else {
        EmptyNote({
          title: '还没有音乐',
          note: '用「文件管理」或电脑把音乐放进：\n' + Library.folderName + '\n可以带子文件夹，歌词、CUE 和封面图片一起放进去。'
        })
        Row({ space: 12 }) {
          Pill({ text: '选择音乐导入', icon: $r('app.media.ic_add'), prominent: true, tapped: () => {
            Library.importFiles();
          } })
          Pill({ text: '重新读取', icon: $r('app.media.ic_repeat'), tapped: () => {
            Library.rescan();
          } })
        }
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Column() {
      Row() {
        Column() {
          Text('声屿').fontSize(32).fontWeight(FontWeight.Bold).fontColor(Palette.text)
          if (this.note.length > 0) {
            Text(this.note).fontSize(12).fontColor(Palette.tertiary)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Glyph({ icon: $r('app.media.ic_search'), label: '搜索', tapped: () => Ui.open('search') })
        Glyph({ icon: $r('app.media.ic_settings'), label: '设置', tapped: () => Ui.open('settings') })
      }
      .width('100%')
      .padding({ left: 20, right: 8, top: Ui.top + 10 })

      if (Library.loaded && Library.snapshot.tracks.length === 0) {
        this.welcome()
      } else {
        Row() {
          ForEach(TABS, (name: string, i: number) => {
            Text(name)
              .fontSize(17)
              .fontWeight(600)
              .fontColor(this.tab === i ? Palette.text : Palette.tertiary)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .onClick(() => {
                this.tab = i;
              })
          }, (name: string) => name)
          Blank()
          if (this.tab === 0) {
            this.viewButton('grid', $r('app.media.ic_grid'), '网格')
            this.viewButton('flow', $r('app.media.ic_flow'), '封面流')
            this.viewButton('timeline', $r('app.media.ic_timeline'), '时间线')
          }
        }
        .width('100%')
        .height(52)
        .padding({ left: 12, right: 8 })

        Column() {
          if (this.tab === 0) {
            if (Prefs.albumView === 'flow') {
              CoverFlow({ albums: Library.snapshot.albums })
            } else if (Prefs.albumView === 'timeline') {
              Timeline({ albums: Library.snapshot.albums })
            } else {
              AlbumGrid({ albums: Library.snapshot.albums })
            }
          } else if (this.tab === 1) {
            ArtistList({ artists: Library.snapshot.artists })
          } else if (this.tab === 2) {
            SongList({ songs: Library.snapshot.songs })
          } else {
            SongList({ songs: this.favorites, emptyText: '长按歌曲即可收藏' })
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
  }
}

@Entry
@ComponentV2
struct Index {
  @Local ground: string = Palette.ground;
  @Local message: string = '';
  @Local infoOpen: boolean = false;
  private timer: number = -1;

  @Computed
  get art(): string {
    return Prefs.coverTint ? (Playback.current?.art ?? '') : '';
  }

  @Monitor('art')
  async look(): Promise<void> {
    const art = this.art;
    const look = await CoverLooks.load(art);
    if (art === this.art) {
      this.ground = art.length > 0 ? look.ground : Palette.ground;
    }
  }

  @Computed
  get notice(): string {
    return Playback.problem || Playback.notice || Library.notice;
  }

  @Computed
  get inspected(): Track | null {
    return Ui.inspected;
  }

  @Monitor('inspected')
  showInfo(): void {
    this.infoOpen = this.inspected !== null;
  }

  @Builder
  info() {
    if (this.inspected !== null) {
      SongInfo({ track: this.inspected })
    }
  }

  /** A short note at the top, which goes away by itself. */
  @Monitor('notice')
  say(): void {
    if (this.notice.length === 0) {
      return;
    }
    this.message = this.notice;
    clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.message = '';
      Playback.problem = '';
      Playback.notice = '';
      Library.notice = '';
    }, 3500);
  }

  aboutToAppear(): void {
    this.look();
  }

  onBackPress(): boolean {
    return Ui.back();
  }

  @Builder
  page(name: string, param: Object) {
    NavDestination() {
      Column() {
        if (name === 'album') {
          AlbumPage({ albumId: param as string })
        } else if (name === 'artist') {
          ArtistPage({ artistId: param as string })
        } else if (name === 'search') {
          SearchPage()
        } else if (name === 'settings') {
          SettingsPage()
        }
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .backgroundColor(Palette.ground)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onBackPressed(() => Ui.back())
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Navigation(Ui.pages) {
        Home()
      }
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .hideToolBar(true)
      .navDestination(this.page)
      .width('100%')
      .height('100%')

      if (Playback.current !== null && !Ui.nowPlaying) {
        Column() {
          MiniPlayer()
        }
        .padding({ left: 10, right: 10, bottom: Ui.bottom + 10 })
        .transition(TransitionEffect.translate({ y: 160 }).combine(TransitionEffect.OPACITY).animation({ duration: 300, curve: Curve.EaseOut }))
      }
      if (Playback.current !== null && Ui.nowPlaying) {
        NowPlaying()
          .transition(TransitionEffect.translate({ y: '100%' }).animation({ duration: 280, curve: Curve.EaseOut }))
      }
      if (Playback.current !== null && Ui.immersive) {
        ImmersiveLyrics()
          .transition(TransitionEffect.OPACITY.animation({ duration: 450 }))
      }
      if (this.message.length > 0) {
        Column() {
          Text(this.message)
            .fontSize(14)
            .fontColor(Palette.text)
            .padding({ left: 18, right: 18, top: 10, bottom: 10 })
            .borderRadius(20)
            .backgroundColor('#F52A2725')
            .border({ width: 1, color: Palette.hairline })
        }
        .width('100%')
        .height('100%')
        .padding({ top: Ui.top + 12, left: 24, right: 24 })
        .hitTestBehavior(HitTestMode.None)
        .transition(TransitionEffect.OPACITY.animation({ duration: 250 }))
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.infoOpen, this.info(), {
      height: '72%', title: { title: '歌曲信息' }, backgroundColor: Palette.sheet, dragBar: true, onDisappear: () => {
        Ui.inspected = null;
      }
    })
    .linearGradient({ direction: GradientDirection.Bottom, colors: [[this.ground, 0], [Palette.ground, 0.5], [Palette.ground, 1]] })
  }
}
