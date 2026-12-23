// What Unity has to say (Mac: IslandController+Readers.swift applyUnity): small, beside your mate, when a
// compile is done or it goes into Play; on the card for a compile of 30 s or more and for a build. The log
// tells of compile errors here, which the Mac can't: said the same way as a compile that went well.
const LONG_S = 30;
// Without the pipeline package a compile's end is only a line in the log. One that never comes (nothing was
// left to compile after all) must not leave it compiling for good.
const LOG_MS = 10 * 60 * 1000;

class UnityNews {
  // L(zh, en): the words in the app's language. bubble({ text, error }): beside your mate. card(text): the
  // island opens and says it.
  constructor({ L, bubble, card, now = Date.now }) {
    Object.assign(this, { L, bubble, card, now });
    this.reset();
    this.compiling = this.playing = this.known = false;
  }

  reset() {
    this.logSince = 0; // compiling since, going by the log
    this.due = false; // a compile is on, or ended, and how it went hasn't been said
    this.over = false; // the log has its end
    this.failed = false;
    this.logPlay = false;
  }

  // What unity-log.js reads. seconds: how long a build took.
  log(event, seconds = 0) {
    if (event === 'compile') Object.assign(this, { logSince: this.now(), due: true, over: false, failed: false });
    else if (event === 'compiled' || event === 'error') {
      this.failed = event === 'error';
      if (this.failed) this.due = true; // (also when the package said it was over before the log had why)
      this.over = true;
      this.logSince = 0;
    } else if (event === 'play') this.logPlay = true;
    else if (event === 'built') {
      const t = seconds >= 60 ? this.L(`${Math.floor(seconds / 60)} 分 ${seconds % 60} 秒`, `${Math.floor(seconds / 60)}m ${seconds % 60}s`) : this.L(`${seconds} 秒`, `${seconds}s`);
      this.card(this.L(`Build 好了！（${t}）`, `Build done! (${t})`));
    } else if (event === 'failed') this.card(this.L('Build 失敗了', 'Build failed'));
  }

  // What unity-status.js read, after the log has been: what the island shows now ({ compiling, playing }).
  state(u) {
    const now = this.now();
    const compiling = u.known ? u.compiling : u.running && !!this.logSince && now - this.logSince < LOG_MS;
    const playing = u.known && u.playing;
    if (compiling && !this.compiling) { this.began = now; this.due = true; }
    // Closed in the middle of it, or the package's server gone for good: that is not a compile done.
    if (!u.running || (this.known && !u.known)) this.reset();
    else if (!compiling && this.due && (this.over || (this.compiling && u.known))) {
      this.told(this.compiling ? Math.floor((now - this.began) / 1000) : 0);
    }
    if (u.known ? playing && !this.playing : this.logPlay) this.bubble({ text: 'Play ▶' });
    this.logPlay = false;
    this.compiling = compiling;
    this.playing = playing;
    this.known = u.known;
    return { compiling, playing };
  }

  told(secs) {
    const { failed, L } = this;
    this.due = this.over = this.failed = false;
    if (secs >= LONG_S) this.card(failed ? L(`Unity 編譯失敗（${secs} 秒）`, `Unity compilation failed (${secs}s)`) : L(`Unity 編譯好了（${secs} 秒）`, `Unity compiled (${secs}s)`));
    else this.bubble(failed ? { text: L('Unity 編譯失敗', 'Unity compilation failed'), error: true } : { text: L('編譯好了！', 'Compiled!') });
  }
}

module.exports = { UnityNews };
