// Where an end-to-end run's time goes (docs/testing.md#how-long-the-checks-take): each check's
// time since the check before it, grouped in the phases the script names, and a summary table at
// the end with the slowest checks. Shared by e2e.mts and e2e-secure.mts.

export interface Lap {
  phase: string;
  name: string;
  ms: number;
  ok: boolean;
}

export class Timing {
  readonly started = Date.now();
  private last = this.started;
  private phase = 'start';
  readonly laps: Lap[] = [];

  /** Names the phase the next checks belong to. Time spent before its first check counts to it. */
  section(name: string) {
    this.phase = name;
  }

  /** Records a check: the time since the previous one (or the start). */
  lap(name: string, ok: boolean): number {
    const now = Date.now();
    const ms = now - this.last;
    this.last = now;
    this.laps.push({ phase: this.phase, name, ms, ok });
    return ms;
  }

  /** The table printed at the end: per phase, then the slowest checks, then the whole run. */
  summary(slowest = 8): string {
    const seconds = (ms: number) => (ms / 1000).toFixed(1).padStart(6);
    const total = Date.now() - this.started;
    const phases = new Map<string, { checks: number; ms: number }>();
    for (const lap of this.laps) {
      const entry = phases.get(lap.phase) ?? { checks: 0, ms: 0 };
      entry.checks += 1;
      entry.ms += lap.ms;
      phases.set(lap.phase, entry);
    }
    const width = Math.max(5, ...[...phases.keys()].map((name) => name.length));
    const lines = ['', `${'phase'.padEnd(width)}  checks  seconds  share`];
    for (const [name, entry] of phases) {
      const share = `${Math.round((entry.ms / Math.max(total, 1)) * 100)}%`.padStart(5);
      lines.push(`${name.padEnd(width)}  ${String(entry.checks).padStart(6)}  ${seconds(entry.ms)}   ${share}`);
    }
    lines.push(`${'total'.padEnd(width)}  ${String(this.laps.length).padStart(6)}  ${seconds(total)}`);
    lines.push('', `slowest checks (time since the check before):`);
    for (const lap of [...this.laps].sort((a, b) => b.ms - a.ms).slice(0, slowest)) {
      lines.push(`${seconds(lap.ms)} s  ${lap.phase}: ${lap.name}`);
    }
    return lines.join('\n');
  }
}
