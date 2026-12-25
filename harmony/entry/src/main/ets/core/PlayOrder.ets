export enum RepeatMode {
  OFF = 0,
  ALL = 1,
  ONE = 2
}

/** Which song of the queue comes next: the list order, or a shuffled one that starts at the current song. */
export class PlayOrder {
  private order: number[] = [];
  private random: () => number;

  constructor(random: () => number = Math.random) {
    this.random = random;
  }

  build(count: number, current: number, shuffled: boolean): void {
    this.order = [];
    for (let i = 0; i < count; i++) {
      this.order.push(i);
    }
    if (!shuffled) {
      return;
    }
    for (let i = count - 1; i > 0; i--) {
      const j = Math.floor(this.random() * (i + 1));
      const held = this.order[i];
      this.order[i] = this.order[j];
      this.order[j] = held;
    }
    const at = this.order.indexOf(current);
    if (at > 0) {
      this.order.splice(at, 1);
      this.order.unshift(current);
    }
  }

  /** The song after the current one, or -1 at the end. */
  next(current: number, wrap: boolean): number {
    const at = this.order.indexOf(current);
    if (at >= 0 && at + 1 < this.order.length) {
      return this.order[at + 1];
    }
    return wrap && this.order.length > 0 ? this.order[0] : -1;
  }

  previous(current: number, wrap: boolean): number {
    const at = this.order.indexOf(current);
    if (at > 0) {
      return this.order[at - 1];
    }
    return wrap && this.order.length > 0 ? this.order[this.order.length - 1] : -1;
  }

  upNext(current: number): number[] {
    return this.order.slice(this.order.indexOf(current) + 1);
  }

  /** A song put into the queue at an index: right after the current one, or last. */
  insert(index: number, current: number, last: boolean): void {
    this.order = this.order.map((i: number) => i >= index ? i + 1 : i);
    if (last) {
      this.order.push(index);
    } else {
      this.order.splice(this.order.indexOf(current >= index ? current + 1 : current) + 1, 0, index);
    }
  }

  remove(index: number): void {
    this.order = this.order.filter((i: number) => i !== index).map((i: number) => i > index ? i - 1 : i);
  }
}
