import { App } from '../App';
import { Library } from '../library/Library';
import { Playback } from '../playback/Playback';
import { Prefs } from '../Prefs';
import { BackBar, LIST_END } from './Lists';
import { Palette } from './Theme';

@ComponentV2
struct Group {
  @Require @Param title: string;
  @Builder
  nothing() {
  }
  @BuilderParam content: () => void = this.nothing;

  build() {
    Column() {
      Text(this.title).fontSize(13).fontWeight(600).fontColor(Palette.secondary).width('100%').padding({ left: 8, top: 18, bottom: 8 })
      Column() {
        this.content()
      }
      .width('100%')
      .borderRadius(14)
      .clip(true)
      .backgroundColor('#0BFFFFFF')
      .border({ width: 1, color: '#0DFFFFFF' })
    }
    .width('100%')
  }
}

@ComponentV2
struct SwitchRow {
  @Require @Param title: string;
  @Param note: string = '';
  @Require @Param on: boolean;
  @Event changed: (value: boolean) => void = () => {
  };

  build() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(this.title).fontSize(15).fontColor(Palette.text)
        if (this.note.length > 0) {
          Text(this.note).fontSize(12).lineHeight(17).fontColor(Palette.tertiary)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.on })
        .selectedColor('#FFB9B6B2')
        .switchPointColor('#FFF7F5F2')
        .accessibilityText(this.title)
        .onChange((value: boolean) => {
          if (value !== this.on) {
            this.changed(value);
          }
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }
}

@ComponentV2
struct ActionRow {
  @Require @Param title: string;
  @Event tapped: () => void = () => {
  };

  build() {
    Text(this.title)
      .fontSize(15)
      .fontColor(Palette.text)
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .onClick(() => this.tapped())
  }
}

@ComponentV2
struct NoteRow {
  @Require @Param text: string;

  build() {
    Text(this.text).fontSize(12).lineHeight(18).fontColor(Palette.tertiary).width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 })
  }
}

@ComponentV2
struct SizeRow {
  @Require @Param title: string;
  @Require @Param value: number;
  /** 小, 中 and 大. */
  @Require @Param sizes: number[];
  @Event changed: (value: number) => void = () => {
  };

  build() {
    Row() {
      Text(this.title).fontSize(15).fontColor(Palette.text).layoutWeight(1)
      Row() {
        ForEach(this.sizes, (size: number, i: number) => {
          Text(['小', '中', '大'][i])
            .fontSize(13)
            .fontWeight(600)
            .fontColor(this.value === size ? Palette.ink : Palette.secondary)
            .backgroundColor(this.value === size ? Palette.accent : '#00000000')
            .borderRadius(16)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .onClick(() => this.changed(size))
        }, (size: number) => '' + size)
      }
      .padding(3)
      .borderRadius(20)
      .backgroundColor('#0FFFFFFF')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
  }
}

/** 设置: the same groups as in the Android app. */
@ComponentV2
export struct SettingsPage {
  private about(): string {
    const s = Library.snapshot;
    return s.tracks.length + ' 首歌曲 · ' + s.albums.length + ' 张专辑 · ' + s.artists.length + ' 位歌手';
  }

  build() {
    Column() {
      BackBar({ title: '设置' })
      Scroll() {
        Column() {
          Group({ title: '音乐文件夹' }) {
            Column() {
              if (Library.folder.length > 0) {
                NoteRow({ text: Library.folderName + '\n用「文件管理」或电脑把音乐放进这个文件夹（可以带子文件夹），再点「重新读取」。' })
                ActionRow({ title: Library.scanning >= 0 ? '正在读取… ' + Library.scanning + ' 个文件' : '重新读取音乐文件夹', tapped: () => {
                  if (Library.scanning < 0) {
                    Library.rescan();
                  }
                } })
              } else {
                ActionRow({ title: '创建音乐文件夹', tapped: () => {
                  Library.createFolder();
                } })
              }
              ActionRow({ title: Library.importing ? '正在导入…' : '从手机里选择音乐导入', tapped: () => {
                Library.importFiles();
              } })
              if (Library.hidden.size > 0) {
                ActionRow({ title: '找回移出的 ' + Library.hidden.size + ' 首歌曲', tapped: () => Library.showHidden() })
              }
              NoteRow({ text: this.about() + '\n导入会复制一份到音乐文件夹，原来的文件不会移动或修改。' })
            }
          }
          Group({ title: '播放' }) {
            Column() {
              SwitchRow({ title: '打开时回到上次播放的歌曲', on: Prefs.resumeLastTrack, changed: (v: boolean) => {
                Prefs.resumeLastTrack = v;
                Prefs.put('resumeLastTrack', v);
              } })
            }
          }
          Group({ title: '歌词' }) {
            Column() {
              SizeRow({ title: '播放页歌词字号', value: Prefs.lyricSize, sizes: [19, 22, 26], changed: (v: number) => {
                Prefs.lyricSize = v;
                Prefs.put('lyricSize', v);
              } })
              SizeRow({ title: '沉浸歌词字号', value: Prefs.immersiveLyricSize, sizes: [26, 30, 36], changed: (v: number) => {
                Prefs.immersiveLyricSize = v;
                Prefs.put('immersiveLyricSize', v);
              } })
            }
          }
          Group({ title: '外观' }) {
            Column() {
              SwitchRow({ title: '背景随封面变色', note: '关掉后保持纯深色', on: Prefs.coverTint, changed: (v: boolean) => {
                Prefs.coverTint = v;
                Prefs.put('coverTint', v);
              } })
              SwitchRow({ title: '沉浸歌词的背景缓慢流动', note: '关掉后背景保持静止，更省电', on: Prefs.flowingBackground, changed: (v: boolean) => {
                Prefs.flowingBackground = v;
                Prefs.put('flowingBackground', v);
              } })
              SwitchRow({ title: '暂停时画面沉下去', note: '暂停后背景慢慢变暗、颜色变淡、流动放慢', on: Prefs.pauseDim, changed: (v: boolean) => {
                Prefs.pauseDim = v;
                Prefs.put('pauseDim', v);
              } })
              SwitchRow({ title: '唱片转动有惯性', note: '封面流里的唱片，暂停时慢慢停下，播放时慢慢转起来', on: Prefs.discInertia, changed: (v: boolean) => {
                Prefs.discInertia = v;
                Prefs.put('discInertia', v);
              } })
              SwitchRow({ title: '轻微振动', note: '翻动封面流、调整播放队列时', on: Prefs.haptics, changed: (v: boolean) => {
                Prefs.haptics = v;
                Prefs.put('haptics', v);
              } })
            }
          }
          Group({ title: '联网' }) {
            Column() {
              SwitchRow({
                title: '自动搜索歌词', note: '没有歌词的歌，播放时自动从 LRCLIB 和网易云音乐查找并配上；配错了可以在歌词页重新搜索',
                on: Prefs.autoLyrics, changed: (v: boolean) => {
                  Prefs.autoLyrics = v;
                  Prefs.put('autoLyrics', v);
                  if (v && Playback.lyrics === null) {
                    Playback.retryLyrics();
                  }
                }
              })
              SwitchRow({
                title: '自动补全专辑年份', note: '音乐文件里没写年份的专辑，从 iTunes 和 MusicBrainz 查找；不改动音乐文件',
                on: Prefs.albumYearsOnline, changed: (v: boolean) => {
                  Prefs.albumYearsOnline = v;
                  Prefs.put('albumYearsOnline', v);
                  Library.findYears(true);
                }
              })
              SwitchRow({
                title: '自动获取专辑封面', note: '没有封面的专辑，从 iTunes、网易云音乐和 MusicBrainz 查找；不改动音乐文件',
                on: Prefs.albumCoversOnline, changed: (v: boolean) => {
                  Prefs.albumCoversOnline = v;
                  Prefs.put('albumCoversOnline', v);
                  Library.findCovers(true);
                }
              })
              SwitchRow({
                title: '自动获取歌手照片', note: '从维基百科和网易云音乐查找；找不到时用歌手的专辑封面代替',
                on: Prefs.artistPhotosOnline, changed: (v: boolean) => {
                  Prefs.artistPhotosOnline = v;
                  Prefs.put('artistPhotosOnline', v);
                  Library.findPhotos();
                }
              })
              ActionRow({ title: '歌手照片不对？清除并重新获取', tapped: () => Library.resetPhotos() })
            }
          }
          Group({ title: '关于' }) {
            Column() {
              NoteRow({ text: '声屿 Sound Isle 鸿蒙版 ' + App.version + '\n作者：Guotaohu\n音频解码使用 FFmpeg（LGPL 2.1+）' })
            }
          }
        }
        .padding({ left: 16, right: 16, bottom: LIST_END })
      }
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }
}
