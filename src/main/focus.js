// Pomodoro timer and gentle reminders, both shown on the user's own character.
const { EventEmitter } = require('events');

class Focus extends EventEmitter {
  // zh(): whether the bubbles are in Chinese (the settings' language, or the system's).
  constructor(store, actors, progress, zh = () => true) {
    super();
    this.L = (zhText, en) => (zh() ? zhText : en);
    this.store = store;
    this.actors = actors;
    this.progress = progress;
    this.state = null; // { phase: 'focus' | 'break', endsAt, total }
    this.lastReminder = { water: Date.now(), stretch: Date.now() };
    this.timer = setInterval(() => this.tick(), 1000);
  }

  start() {
    const minutes = this.store.settings.pomodoro.focus;
    this.set({ phase: 'focus', endsAt: Date.now() + minutes * 60000, total: minutes * 60000 });
    this.actors.sayTo('user', this.L(`🍅 專注 ${minutes} 分鐘，開始！`, `🍅 Focus for ${minutes} min. Go!`), 3000);
  }

  stop() {
    if (!this.state) return;
    this.set(null);
    this.actors.sayTo('user', this.L('🍅 番茄鐘先停了', '🍅 Pomodoro stopped'), 2500);
  }

  set(state) {
    this.state = state;
    this.actors.setFocus(state);
    this.emit('change', state);
  }

  tick() {
    const now = Date.now();
    if (this.state && now >= this.state.endsAt) {
      if (this.state.phase === 'focus') {
        const coins = this.progress.onFocusDone(this.state.total / 60000);
        const minutes = this.store.settings.pomodoro.break;
        this.set({ phase: 'break', endsAt: now + minutes * 60000, total: minutes * 60000 });
        this.actors.sayTo('user', this.L(`🍅 專注完成！休息一下吧${coins ? `（+${coins} 金幣）` : ''}`, `🍅 Focus done! Take a break${coins ? ` (+${coins} coins)` : ''}`), 6000, 'success');
        // The island opens and says it, as the macOS one does.
        this.emit('announce', { kind: 'focusDone', coins, minutes });
      } else {
        this.set(null);
        this.actors.sayTo('user', this.L('⏰ 休息完了，回來囉', "⏰ Break's over, back to it"), 6000);
        this.emit('announce', { kind: 'breakDone' });
      }
    }

    const user = this.actors.map.get('user');
    if (!user || user.state === 'sleep') return;
    const { water, stretch } = this.store.settings.reminders;
    if (water > 0 && now - this.lastReminder.water >= water * 60000) {
      this.lastReminder.water = now;
      this.actors.say(user, this.L('💧 喝口水吧', '💧 Have some water'), 10000, 'alert');
    } else if (stretch > 0 && now - this.lastReminder.stretch >= stretch * 60000) {
      this.lastReminder.stretch = now;
      this.actors.say(user, this.L('🙆 起來伸展一下', '🙆 Stand up and stretch'), 10000, 'alert');
    }
  }
}

module.exports = { Focus };
