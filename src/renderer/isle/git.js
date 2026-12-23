// The island's Git card: a copy of the Mac's GitPage (mac/Sources/Deskmates/Card/GitPage.swift). One row
// per repo, the changed and unpushed first; a click opens it in GitHub Desktop. The reading itself
// is in the main process (src/main/git.js), which sends the list on 'git'.
(function () {
  const desk = window.desk;
  // Module scope, not per card: the tab's title (Git 3) is asked every frame, card or no card.
  let repos = [];
  let loaded = false;
  let ver = 0; // bumped on every new list: a card redraws only when this or the language moved
  const redraws = new Set();
  const take = (d) => {
    if (!d || !Array.isArray(d.repos)) return;
    repos = d.repos;
    loaded = !!d.loaded;
    ver++;
    for (const f of redraws) f();
  };
  desk?.on?.('git', take);
  desk?.invoke?.('git:list').then(take, () => {});
  const dirtyCount = () => repos.reduce((n, r) => n + (r.dirty ? 1 : 0), 0);

  // arrow.clockwise: a circle open at the top right, the arrowhead on top pointing on round.
  const ICONS = {
    gitRefresh: '<path d="M12 5.4A7.6 7.6 0 1 0 18.6 9.2" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round"/>'
      + '<path d="M16 5.4 11.3 2.3v6.2z" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"/>',
  };

  (window.IsleElements ||= {}).git = {
    make(w, kit) {
      kit.addIcons(ICONS);
      const { L, esc, ic } = kit;
      const el = kit.plate('git', w);
      // Island.swift: two columns when the card gives it 520 or more, else one.
      const lay = (n) => { el.style.setProperty('--cols', n >= 520 ? 2 : 1); return true; };
      lay(w);
      el.innerHTML = `<div class="git-head">${ic('branch')}<span class="git-sum"></span><span class="sp"></span>`
        + `<div class="git-re">${ic('gitRefresh')}</div></div><div class="git-list"></div>`;
      const sum = el.querySelector('.git-sum');
      const re = el.querySelector('.git-re');
      const list = el.querySelector('.git-list');

      const header = () => {
        const d = dirtyCount();
        return d === 0 ? L('Git：全部乾淨', 'Git: all clean') : L(`Git：${d} 個 repo 有東西`, `Git: ${d} repo${d === 1 ? '' : 's'} with changes`);
      };
      const row = (r) => {
        const dot = r.ahead > 0 ? 'ahead' : r.changed > 0 ? 'changed' : 'clean';
        return `<div class="git-row${r.dirty ? ' dirty' : ''}" data-id="${esc(r.id)}" title="${esc(r.id)}"><i class="${dot}"></i>`
          + `<b>${esc(r.name)}</b><span class="br">${esc(r.branch)}</span><span class="sp"></span>`
          + (r.changed > 0 ? `<span class="ch">${esc(L(`${r.changed} 改動`, `${r.changed} changed`))}</span>` : '')
          + (r.ahead > 0 ? `<span class="up">↑${r.ahead}</span>` : '')
          + (r.behind > 0 ? `<span class="dn">↓${r.behind}</span>` : '')
          + '</div>';
      };
      let key = '';
      const draw = () => {
        const k = L('zh', 'en') + ver;
        if (k === key) return;
        key = k;
        sum.textContent = header();
        re.title = L('重新讀', 'Refresh');
        list.classList.toggle('empty', !repos.length);
        list.innerHTML = repos.length ? repos.map(row).join('')
          : `<div class="git-none">${esc(loaded ? L('找不到 repo（設定檔的 gitRoots）', 'No repos found (gitRoots in config.json)') : L('讀取中…', 'Loading…'))}</div>`;
      };
      draw();
      redraws.add(draw);

      re.addEventListener('click', () => kit.live(() => desk.invoke('git:refresh', true)));
      list.addEventListener('click', (e) => {
        const r = e.target.closest('.git-row');
        if (r) kit.live(() => desk.invoke('git:open', r.dataset.id));
      });
      // The Mac's right-click menu: show the folder, open a terminal there (Finder -> File Explorer).
      list.addEventListener('contextmenu', (e) => {
        const r = e.target.closest('.git-row');
        if (!r) return;
        e.preventDefault();
        desk.invoke('git:menu', r.dataset.id, [L('在檔案總管顯示', 'Show in File Explorer'), L('在終端機打開', 'Open in Terminal')]);
      });

      // GitPage.onAppear reads at once: update() runs only while this page is on screen, so a gap
      // since the last frame means the card just opened here or the page was just turned to.
      let seen = 0;
      return {
        el,
        resize: lay,
        update(now) {
          if (now - seen > 400) desk.invoke('git:refresh', true).then(take, () => {});
          seen = now;
          draw();
        },
        destroy() { redraws.delete(draw); },
      };
    },
    // Island.swift tabTitle: "Git 3" while repos have something, else "Git".
    title() {
      const d = dirtyCount();
      return d > 0 ? `Git ${d}` : 'Git';
    },
  };
})();
