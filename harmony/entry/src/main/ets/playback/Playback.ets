import { avSession } from '@kit.AVSessionKit';
import { wantAgent, WantAgent } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { App } from '../App';
import { Lyrics } from '../core/Lyrics';
import { PlayOrder, RepeatMode } from '../core/PlayOrder';
import { Files } from '../library/Files';
import { Library } from '../library/Library';
import { LyricsStore } from '../library/LyricsStore';
import { Track } from '../library/Models';
import { Prefs } from '../Prefs';

export enum LyricsStatus {
  IDLE,
  SEARCHING,
  MISSING,
  READY
}

/** A song to open, and where in it to start. */
class Request {
  readonly track: Track;
  readonly position: number;

  constructor(track: Track, position: number) {
    this.track = track;
    this.position = position;
  }
}

class Waiter {
  readonly state: string;
  readonly done: () => void;
  readonly fail: (reason: Error) => void;

  constructor(state: string, done: () => void, fail: (reason: Error) => void) {
    this.state = state;
    this.done = done;
    this.fail = fail;
  }
}

/**
 * The one player of the app: the queue, the system player (AVPlayer) and the media session that puts
 * the controls into 播控中心, the lock screen and headsets. The screens read its state from here.
 */
@ObservedV2
class PlaybackModel {
  @Trace queue: Track[] = [];
  @Trace index: number = -1;
  /** What the person wants: stays true while the next song is being opened. */
  @Trace isPlaying: boolean = false;
  @Trace shuffle: boolean = false;
  @Trace repeat: RepeatMode = RepeatMode.OFF;
  /** Place in the song in ms, refreshed a few times a second; [positionNow] is exact. */
  @Trace position: number = 0;
  @Trace upNext: number[] = [];
  @Trace lyrics: Lyrics | null = null;
  @Trace lyricsStatus: LyricsStatus = LyricsStatus.IDLE;
  @Trace problem: string = '';

  private order: PlayOrder = new PlayOrder();
  private player: media.AVPlayer | null = null;
  private session: avSession.AVSession | null = null;
  private agent: WantAgent | null = null;
  private file: fs.File | null = null;
  /** The song the player has open; "" when nothing is loaded. */
  private openedPath: string = '';
  private request: Request | null = null;
  private pumping: boolean = false;
  private waiter: Waiter | null = null;
  private failures: number = 0;
  private pausedByPerson: boolean = false;
  private resumeAfterInterrupt: boolean = false;
  // The player reports its place only now and then; in between it is worked out from the clock.
  private lastTime: number = 0;
  private lastAt: number = 0;
  private seekTarget: number = -1;
  private seekAt: number = 0;
  private ticks: number = 0;
  private lyricsTurn: number = 0;

  get current(): Track | null {
    return this.queue[this.index] ?? null;
  }

  get duration(): number {
    const track = this.current;
    if (track === null) {
      return 0;
    }
    return track.duration || Math.max(0, (this.player?.duration ?? 0) - track.start);
  }

  get hasNext(): boolean {
    return this.upNext.length > 0 || (this.repeat === RepeatMode.ALL && this.queue.length > 0);
  }

  init(): void {
    this.restore();
    this.openSession();
    setInterval(() => this.tick(), 200);
    // Covers found online later reach songs already in the queue.
    Library.onChange(() => {
      if (this.queue.length > 0) {
        this.queue = this.queue.map((t: Track) => Library.snapshot.byId.get(t.id) ?? t);
        this.describe();
      }
    });
  }

  // Commands

  play(tracks: Track[], start: number = 0, shuffled: boolean = false): void {
    if (tracks.length === 0) {
      return;
    }
    this.shuffle = shuffled;
    this.queue = tracks.slice();
    const first = shuffled ? Math.floor(Math.random() * tracks.length) : start;
    this.order.build(tracks.length, first, shuffled);
    this.failures = 0;
    this.go(first, true);
  }

  toggle(): void {
    if (this.isPlaying) {
      this.pause();
    } else {
      this.resume();
    }
  }

  pause(): void {
    this.pausedByPerson = true;
    this.setPlaying(false);
    if (!this.pumping && this.player?.state === 'playing') {
      this.lastTime = this.fileTime();
      this.lastAt = Date.now();
      this.player.pause().catch(() => {
      });
    }
    this.save();
  }

  resume(): void {
    const track = this.current;
    if (track === null) {
      return;
    }
    this.pausedByPerson = false;
    this.setPlaying(true);
    if (this.pumping) {
      return;
    }
    const state = this.player?.state;
    if (this.openedPath === track.data.path && (state === 'prepared' || state === 'paused' || state === 'completed')) {
      this.start();
    } else {
      this.open(track, this.position);
    }
  }

  next(): void {
    const target = this.order.next(this.index, this.repeat === RepeatMode.ALL);
    if (target >= 0) {
      this.go(target, this.isPlaying);
    }
  }

  /** Back to the start of the song, or to the previous one in the first three seconds. */
  previous(): void {
    const target = this.order.previous(this.index, this.repeat === RepeatMode.ALL);
    if (this.positionNow() > 3000 || target < 0) {
      this.seek(0);
    } else {
      this.go(target, this.isPlaying);
    }
  }

  seek(position: number): void {
    const track = this.current;
    if (track === null) {
      return;
    }
    const target = Math.max(0, Math.min(position, this.duration > 500 ? this.duration - 500 : position));
    this.position = target;
    if (this.pumping || this.openedPath !== track.data.path) {
      // Still opening, or not opened since the app started: start from there.
      this.open(track, target);
      return;
    }
    this.seekFile(track.start + target);
    this.report();
  }

  jump(index: number): void {
    if (index >= 0 && index < this.queue.length) {
      this.failures = 0;
      this.go(index, true);
    }
  }

  playNext(track: Track): void {
    this.insert(track, false);
  }

  addToQueue(track: Track): void {
    this.insert(track, true);
  }

  private insert(track: Track, last: boolean): void {
    if (this.queue.length === 0) {
      this.play([track]);
      return;
    }
    const at = last ? this.queue.length : this.index + 1;
    this.order.insert(at, this.index, last);
    const list = this.queue.slice();
    list.splice(at, 0, track);
    this.queue = list;
    this.refreshNext();
    this.save();
  }

  remove(index: number): void {
    if (index === this.index || index < 0 || index >= this.queue.length) {
      return;
    }
    this.order.remove(index);
    this.queue = this.queue.filter((_: Track, i: number) => i !== index);
    if (index < this.index) {
      this.index -= 1;
    }
    this.refreshNext();
    this.save();
  }

  toggleShuffle(): void {
    this.shuffle = !this.shuffle;
    this.order.build(this.queue.length, this.index, this.shuffle);
    this.refreshNext();
    this.report();
  }

  cycleRepeat(): void {
    this.repeat = (this.repeat + 1) % 3;
    this.report();
  }

  /** The exact place in the song, in ms. */
  positionNow(): number {
    const track = this.current;
    if (track === null) {
      return 0;
    }
    if (this.pumping || this.openedPath !== track.data.path) {
      return this.position;
    }
    const place = Math.max(0, this.fileTime() - track.start);
    return this.duration > 0 ? Math.min(place, this.duration) : place;
  }

  private fileTime(): number {
    if (this.seekTarget >= 0) {
      return this.seekTarget;
    }
    const moving = this.isPlaying && this.player?.state === 'playing';
    return this.lastTime + (moving ? Math.min(1500, Date.now() - this.lastAt) : 0);
  }

  // Moving through the queue

  private go(index: number, playing: boolean): void {
    this.index = index;
    this.position = 0;
    this.pausedByPerson = !playing;
    this.setPlaying(playing);
    this.refreshNext();
    this.open(this.queue[index], 0);
    this.loadLyrics();
    this.describe();
    this.save();
  }

  private refreshNext(): void {
    this.upNext = this.order.upNext(this.index);
  }

  /** The song played to its end. */
  private ended(): void {
    const track = this.current;
    if (track === null) {
      return;
    }
    if (this.repeat === RepeatMode.ONE) {
      this.position = 0;
      this.seekFile(track.start);
      this.start();
      return;
    }
    const target = this.order.next(this.index, this.repeat === RepeatMode.ALL);
    if (target < 0) {
      this.setPlaying(false);
      this.pausedByPerson = true;
      this.player?.pause().catch(() => {
      });
      this.position = 0;
      this.seekFile(track.start);
      this.save();
      return;
    }
    const following = this.queue[target];
    if (track.data.end > 0 && following.data.path === track.data.path && following.data.start === track.data.end) {
      // The next song of the same CUE album is already running: no gap.
      this.index = target;
      this.position = 0;
      this.refreshNext();
      this.loadLyrics();
      this.describe();
      this.save();
      return;
    }
    this.go(target, true);
  }

  private tick(): void {
    const track = this.current;
    if (track === null) {
      return;
    }
    if (this.seekTarget >= 0 && Date.now() - this.seekAt > 2000) {
      this.lastTime = this.seekTarget;
      this.lastAt = Date.now();
      this.seekTarget = -1;
    }
    if (!this.pumping && this.isPlaying) {
      if (track.data.end > 0 && this.openedPath === track.data.path && this.seekTarget < 0 && this.fileTime() >= track.data.end) {
        this.ended();
        return;
      }
      this.position = this.positionNow();
      this.ticks += 1;
      if (this.ticks % 25 === 0) {
        this.save();
      }
    }
  }

  // The system player

  private open(track: Track, position: number): void {
    this.request = new Request(track, position);
    this.position = position;
    if (!this.pumping) {
      this.pump();
    }
  }

  /** Opens the wanted song; if another one is asked for meanwhile, that one follows. */
  private async pump(): Promise<void> {
    this.pumping = true;
    let failed = false;
    while (this.request !== null) {
      const r: Request = this.request;
      this.request = null;
      failed = false;
      try {
        await this.load(r);
      } catch (_) {
        failed = true;
      }
    }
    this.pumping = false;
    if (failed) {
      this.failed();
      return;
    }
    // Play or pause may have been pressed while the song was opening.
    const state = this.player?.state;
    if (this.isPlaying && state !== 'playing') {
      this.start();
    } else if (!this.isPlaying && state === 'playing') {
      this.player?.pause().catch(() => {
      });
    }
    this.report();
  }

  private async load(r: Request): Promise<void> {
    const player = await this.ready();
    this.openedPath = '';
    this.seekTarget = -1;
    if (player.state !== 'idle') {
      await player.reset();
    }
    Files.close(this.file);
    this.file = fs.openSync(r.track.data.path, fs.OpenMode.READ_ONLY);
    const initialized = this.reach('initialized');
    player.fdSrc = { fd: this.file.fd, offset: 0, length: fs.statSync(this.file.fd).size };
    await initialized;
    player.audioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_MUSIC, rendererFlags: 0 };
    await player.prepare();
    this.openedPath = r.track.data.path;
    this.lastTime = 0;
    this.lastAt = Date.now();
    if (r.track.start + r.position > 0) {
      this.seekFile(r.track.start + r.position);
    }
    if (this.isPlaying && this.request === null) {
      await player.play();
      this.keepRunning();
    }
  }

  /** Resolves when the player gets to a state, and fails when it reports an error or takes too long. */
  private reach(state: string): Promise<void> {
    return new Promise<void>((done: () => void, fail: (reason: Error) => void) => {
      const waiter = new Waiter(state, done, fail);
      this.waiter = waiter;
      setTimeout(() => {
        if (this.waiter === waiter) {
          this.waiter = null;
          fail(new Error('timeout'));
        }
      }, 8000);
    });
  }

  private async ready(): Promise<media.AVPlayer> {
    if (this.player !== null) {
      return this.player;
    }
    const player = await media.createAVPlayer();
    this.player = player;
    player.on('stateChange', (state: string) => this.stateChanged(state));
    player.on('error', () => {
      if (this.waiter !== null) {
        this.waiter.fail(new Error('player'));
        this.waiter = null;
      } else if (!this.pumping && this.openedPath.length > 0) {
        this.openedPath = '';
        this.failed();
      }
    });
    player.on('timeUpdate', (time: number) => {
      if (this.seekTarget < 0) {
        this.lastTime = time;
        this.lastAt = Date.now();
      }
    });
    player.on('seekDone', (time: number) => {
      this.lastTime = time;
      this.lastAt = Date.now();
      this.seekTarget = -1;
      this.report();
    });
    player.on('audioInterrupt', (event: audio.InterruptEvent) => this.interrupted(event));
    player.on('audioOutputDeviceChangeWithInfo', (info: audio.AudioStreamDeviceChangeInfo) => {
      // Headphones pulled out: don't go on playing out loud.
      if (info.changeReason === audio.AudioStreamDeviceChangeReason.REASON_OLD_DEVICE_UNAVAILABLE && this.isPlaying) {
        this.pause();
      }
    });
    return player;
  }

  private stateChanged(state: string): void {
    if (this.waiter !== null && (this.waiter.state === state || state === 'error')) {
      const waiter = this.waiter;
      this.waiter = null;
      if (state === 'error') {
        waiter.fail(new Error('player'));
      } else {
        waiter.done();
      }
    }
    if (this.pumping) {
      return;
    }
    if (state === 'playing') {
      this.failures = 0;
      this.lastAt = Date.now();
      this.setPlaying(true);
    } else if (state === 'paused') {
      this.setPlaying(false);
      this.save();
    } else if (state === 'completed') {
      this.ended();
    }
  }

  private interrupted(event: audio.InterruptEvent): void {
    if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
      // A call or another app: go on afterwards, unless the person had paused already.
      this.resumeAfterInterrupt = !this.pausedByPerson;
    } else if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
      this.resumeAfterInterrupt = false;
      this.setPlaying(false);
    } else if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_RESUME && this.resumeAfterInterrupt) {
      this.resumeAfterInterrupt = false;
      this.resume();
    }
  }

  private start(): void {
    this.lastAt = Date.now();
    this.player?.play().then(() => this.keepRunning()).catch(() => this.failed());
  }

  private seekFile(time: number): void {
    this.seekTarget = time;
    this.seekAt = Date.now();
    try {
      this.player?.seek(time);
    } catch (_) {
      this.seekTarget = -1;
    }
  }

  private failed(): void {
    this.problem = '这首歌无法播放（' + (this.current?.data.format ?? '未知格式') + '）' + (this.hasNext ? '，已跳过。' : '。');
    this.failures += 1;
    const target = this.order.next(this.index, this.repeat === RepeatMode.ALL);
    if (this.isPlaying && target >= 0 && target !== this.index && this.failures < Math.min(this.queue.length, 20)) {
      this.go(target, true);
    } else {
      this.setPlaying(false);
    }
  }

  private setPlaying(value: boolean): void {
    this.isPlaying = value;
    this.report();
  }

  // The system: background playing and 播控中心

  private async openAgent(): Promise<WantAgent> {
    if (this.agent === null) {
      this.agent = await wantAgent.getWantAgent({
        wants: [{ bundleName: App.context.abilityInfo.bundleName, abilityName: App.context.abilityInfo.name }],
        actionType: wantAgent.OperationType.START_ABILITY, requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
    }
    return this.agent;
  }

  private async keepRunning(): Promise<void> {
    this.failures = 0;
    try {
      // Asked again on every start, because the system ends the task when nothing has played for a while.
      await backgroundTaskManager.startBackgroundRunning(App.context, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, await this.openAgent());
    } catch (_) {
      // Already running.
    }
  }

  private async openSession(): Promise<void> {
    try {
      const session = await avSession.createAVSession(App.context, 'SoundIsle', 'audio');
      session.on('play', () => this.resume());
      session.on('pause', () => this.pause());
      session.on('stop', () => this.pause());
      session.on('playNext', () => this.next());
      session.on('playPrevious', () => this.previous());
      session.on('seek', (time: number) => this.seek(time));
      session.on('setLoopMode', () => this.cycleRepeat());
      session.on('toggleFavorite', () => {
        if (this.current !== null) {
          Library.toggleFavorite(this.current.id);
          this.report();
        }
      });
      session.setLaunchAbility(await this.openAgent());
      await session.activate();
      this.session = session;
      this.describe();
    } catch (_) {
      // Without a session the music still plays while the app is open.
    }
  }

  private async describe(): Promise<void> {
    const track = this.current;
    if (this.session === null || track === null) {
      return;
    }
    const data: avSession.AVMetadata = {
      assetId: track.id, title: track.title, artist: track.artist, album: track.album, duration: this.duration
    };
    try {
      if (track.art.length > 0) {
        data.mediaImage = await Files.loadPicture(track.art, 400);
      }
    } catch (_) {
      // No picture then.
    }
    if (this.current?.id !== track.id) {
      return;
    }
    this.session.setAVMetadata(data).catch(() => {
    });
    this.report();
  }

  report(): void {
    const track = this.current;
    if (this.session === null || track === null) {
      return;
    }
    const loops = [avSession.LoopMode.LOOP_MODE_SEQUENCE, avSession.LoopMode.LOOP_MODE_LIST, avSession.LoopMode.LOOP_MODE_SINGLE];
    this.session.setAVPlaybackState({
      state: this.isPlaying ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
      speed: 1, position: { elapsedTime: Math.round(this.positionNow()), updateTime: Date.now() },
      loopMode: this.shuffle ? avSession.LoopMode.LOOP_MODE_SHUFFLE : loops[this.repeat],
      isFavorite: Library.favorites.has(track.id)
    }).catch(() => {
    });
  }

  // Lyrics

  private async loadLyrics(): Promise<void> {
    const turn = ++this.lyricsTurn;
    const track = this.current;
    this.lyrics = null;
    this.lyricsStatus = LyricsStatus.IDLE;
    if (track === null) {
      return;
    }
    let found = LyricsStore.local(track);
    if (found === null && Prefs.autoLyrics) {
      this.lyricsStatus = LyricsStatus.SEARCHING;
      found = await LyricsStore.online(track);
    }
    if (turn === this.lyricsTurn) {
      this.lyrics = found;
      this.lyricsStatus = found !== null ? LyricsStatus.READY : LyricsStatus.MISSING;
    }
  }

  /** Lyrics picked by hand: kept for this song from now on. */
  useLyrics(track: Track, value: Lyrics): void {
    LyricsStore.keep(track.id, value);
    if (this.current?.id === track.id) {
      this.loadLyrics();
    }
  }

  /** Forgets the kept lyrics and looks again. */
  retryLyrics(): void {
    if (this.current !== null) {
      LyricsStore.forget(this.current.id);
      this.loadLyrics();
    }
  }

  // Last session

  save(): void {
    Prefs.put('session.queue', JSON.stringify(this.queue.map((t: Track) => t.id)));
    Prefs.put('session.index', this.index);
    Prefs.put('session.position', Math.round(this.positionNow()));
  }

  private restore(): void {
    if (!Prefs.resumeLastTrack) {
      return;
    }
    let ids: string[] = [];
    try {
      ids = JSON.parse(Prefs.string('session.queue', '[]')) as string[];
    } catch (_) {
      return;
    }
    const playing = ids[Prefs.number('session.index', 0)] ?? '';
    const tracks: Track[] = [];
    for (const id of ids) {
      const track = Library.snapshot.byId.get(id);
      if (track) {
        tracks.push(track);
      }
    }
    if (tracks.length === 0) {
      return;
    }
    const at = tracks.findIndex((t: Track) => t.id === playing);
    this.queue = tracks;
    this.index = Math.max(0, at);
    this.position = at >= 0 ? Prefs.number('session.position', 0) : 0;
    this.pausedByPerson = true;
    this.order.build(tracks.length, this.index, false);
    this.refreshNext();
    this.loadLyrics();
  }
}

export const Playback = new PlaybackModel();
