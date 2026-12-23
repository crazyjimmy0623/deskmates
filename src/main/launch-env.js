// Started from a terminal or an AI tool, Deskmates gets that place's environment, and so does everything it
// opens. CLAUDECODE, say: a terminal's profile that sees it thinks it is inside Claude Code and leaves out
// its own start-up. The marks that say "you are inside X" are taken out as soon as we start. Started from
// the Start menu, the desktop or at sign-in there are none. (Mac: Core/LaunchEnv.swift.)
const NAMES = new Set([
  'CLAUDECODE', 'CLAUDE_PID', 'CLAUDE_EFFORT', 'AI_AGENT',
  'TERM', 'TERMINFO', 'TERM_PROGRAM', 'TERM_PROGRAM_VERSION', 'TERM_SESSION_ID', 'COLORTERM', 'SHLVL',
  'LC_TERMINAL', 'LC_TERMINAL_VERSION', 'TMUX', 'TMUX_PANE', 'STY',
  'WT_SESSION', 'WT_PROFILE_ID', 'MSYSTEM', // Windows Terminal's, and Git Bash's (it sets its own again)
]);
const FAMILIES = ['CLAUDE_CODE_', 'WARP_', 'WEZTERM_', 'ALACRITTY_', 'VSCODE_', 'CONEMU'];
// One of these says we were started from such a place.
const SIGNS = ['TERM', 'TERM_PROGRAM', 'CLAUDECODE', 'WT_SESSION', 'CONEMUPID'];

// Which ones to take out. Without a sign: none, someone may have set one of these for every app. (Windows
// doesn't tell upper from lower case in these names; the sort is only for the tests.)
function markers(env) {
  const keys = Object.keys(env);
  if (!keys.some((k) => SIGNS.includes(k.toUpperCase()))) return [];
  return keys.filter((k) => {
    const up = k.toUpperCase();
    return NAMES.has(up) || FAMILIES.some((f) => up.startsWith(f));
  }).sort();
}

function clean(env = process.env) {
  for (const k of markers(env)) delete env[k];
}

module.exports = { markers, clean };
