// Which station a foreground program counts as. Keys are lower-case process names without .exe
// (Windows) or lower-case app names (macOS).
const BUILT_IN = {
  code: ['code', 'cursor', 'windsurf', 'devenv', 'rider64', 'idea64', 'pycharm64', 'webstorm64', 'clion64', 'goland64',
    'unity', 'unity hub', 'godot', 'sublime_text', 'notepad++', 'zed', 'androidstudio64', 'studio64', 'unrealeditor',
    'xcode', 'intellij idea', 'pycharm', 'webstorm', 'clion', 'goland', 'android studio', 'nova', 'bbedit', 'sublime text', 'unreal editor', 'visual studio code'],
  terminal: ['windowsterminal', 'wt', 'powershell', 'pwsh', 'cmd', 'wezterm-gui', 'alacritty', 'mintty', 'conhost', 'tabby', 'hyper',
    'terminal', 'iterm2', 'ghostty', 'warp', 'kitty'],
  web: ['chrome', 'msedge', 'firefox', 'brave', 'opera', 'arc', 'vivaldi', 'zen',
    'google chrome', 'safari', 'microsoft edge', 'brave browser', 'orion'],
  art: ['photoshop', 'aseprite', 'krita', 'clipstudiopaint', 'illustrator', 'blender', 'figma', 'gimp-2.10', 'paintdotnet', 'medibangpaintpro', 'affinity designer', 'affinity photo', 'pixelorama',
    'pixelmator pro', 'procreate', 'clip studio paint', 'adobe photoshop', 'adobe illustrator', 'affinity designer 2', 'affinity photo 2', 'sketch'],
  write: ['winword', 'notion', 'obsidian', 'onenote', 'typora', 'excel', 'powerpnt', 'wps', 'logseq',
    'microsoft word', 'microsoft excel', 'microsoft powerpoint', 'pages', 'numbers', 'keynote', 'notes', 'bear', 'craft'],
  read: ['acrobat', 'acrord32', 'sumatrapdf', 'kindle', 'foxitpdfreader',
    'preview', 'books', 'adobe acrobat reader'],
  game: ['steam', 'epicgameslauncher', 'battle.net', 'riotclientservices', 'leagueclient',
    'battle.net', 'epic games launcher'],
  music: ['spotify', 'music.ui', 'applemusic', 'foobar2000', 'kkbox', 'tidal',
    'music', 'logic pro', 'garageband', 'fl studio'],
  chat: ['discord', 'line', 'slack', 'teams', 'ms-teams', 'telegram', 'whatsapp', 'messenger', 'zoom', 'signal',
    'messages', 'facetime', 'microsoft teams', 'zoom.us'],
  ignore: ['explorer', 'electron', 'deskmates', 'searchhost', 'searchapp', 'shellexperiencehost', 'startmenuexperiencehost', 'lockapp',
    'applicationframehost', 'textinputhost', 'taskmgr', 'systemsettings', 'finder', 'dock', 'loginwindow', 'system settings', 'activity monitor', 'spotlight', ''],
};

const LOOKUP = {};
for (const [station, names] of Object.entries(BUILT_IN)) for (const n of names) LOOKUP[n] = station;

// alias: a second name for the same app (macOS: the English file name behind a localized one).
// The user's own list wins over the built-in one, whichever name it was written with.
function stationForApp(app, overrides = {}, alias = '') {
  const key = String(app || '').toLowerCase();
  const other = String(alias || '').toLowerCase();
  const own = (k) => (Object.hasOwn(overrides, k) ? overrides[k] : null);
  const built = (k) => (Object.hasOwn(LOOKUP, k) ? LOOKUP[k] : null);
  return own(key) || (other && own(other)) || built(key) || (other && built(other)) || null;
}

module.exports = { BUILT_IN, stationForApp };
