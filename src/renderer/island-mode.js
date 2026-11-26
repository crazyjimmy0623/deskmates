/* global desk */
// Island mode (macOS) switches every page to the notch app's look (island.css): <html class="island">.
(() => {
  const apply = (s) => document.documentElement.classList.toggle('island', s?.mode === 'island');
  desk.invoke('init').then((init) => apply(init.settings));
  desk.on('settings', apply);
})();
