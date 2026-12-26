/** Retract smoothly before the next cover takes the foreground. */
export function discFocus(place: number, index: number): number {
  const x = Math.max(0, 1 - 2 * Math.abs(place - index));
  return x * x * (3 - 2 * x);
}

export function nearestAlbum(place: number, count: number): number {
  return Math.max(0, Math.min(count - 1, Math.round(place)));
}

export function shouldCollapse(distance: number, velocity: number): boolean {
  return velocity > -700 && (distance >= 120 || (distance >= 24 && velocity >= 850));
}
