// GPT and Gemini reviews running in the background (Mac: Readers/AgentWatch.swift): a `codex exec`
// (GPT) or `agy -p` (Gemini, the Antigravity CLI). However many of one kind run, it counts once.
// Reads only exe names and, for those two, their command lines. null = the process list couldn't be read.
// all: the process list already read (session-window.js processesAsync), else it is read here.
const win = require('./session-window');

const words = (line) => (line.match(/"[^"]*"|\S+/g) || []).map((w) => w.replace(/^"|"$/g, ''));

function read(all = null) {
  if (process.platform !== 'win32' || !win.available()) return null;
  if (!all) {
    try { all = win.processes(); } catch { return null; }
  }
  if (!all.size) return null;
  const out = new Set();
  for (const [pid, { exe }] of all) {
    if (out.size === 2) break;
    const gpt = !out.has('gpt') && exe.startsWith('codex');
    const gemini = !out.has('gemini') && (exe.startsWith('antigravity') || exe === 'agy.exe');
    if (!gpt && !gemini) continue;
    const args = words(win.commandLine(pid)).slice(1);
    if (gpt && args.slice(0, 12).includes('exec')) out.add('gpt');
    if (gemini && args.includes('-p')) out.add('gemini');
  }
  return out;
}

module.exports = { read };
