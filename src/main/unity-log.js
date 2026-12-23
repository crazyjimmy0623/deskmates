const fs = require('fs/promises');

// Follow complete new lines only. Opening the island should never replay an old build.
function watch(file, notify) {
  let identity;
  let offset = 0;
  let busy = false;
  let compiling = false;
  return async function read(enabled) {
    if (busy) return;
    if (!enabled) { identity = undefined; compiling = false; return; }
    busy = true;
    let handle;
    try {
      handle = await fs.open(file, 'r');
      const stat = await handle.stat();
      const id = stat.ino + ':' + stat.birthtimeMs;
      if (identity === undefined) offset = stat.size;
      else if (id !== identity || offset > stat.size) { offset = 0; compiling = false; }
      identity = id;
      if (offset === stat.size) return;
      const chunk = Buffer.alloc(Math.min(stat.size - offset, 1024 * 1024));
      const { bytesRead } = await handle.read(chunk, 0, chunk.length, offset);
      const end = chunk.subarray(0, bytesRead).lastIndexOf(10);
      if (end < 0) { if (bytesRead === 1024 * 1024) offset += bytesRead; return; }
      offset += end + 1;
      for (const line of chunk.toString('utf8', 0, end).split(/\r?\n/)) {
        if (/^\[ScriptCompilation\] Requested script compilation/.test(line)) {
          if (!compiling) notify('compile');
          compiling = true;
        } else if (compiling && /error CS\d{4}:|^Scripts have compiler errors/.test(line)) {
          compiling = false;
          notify('error');
        } else if (compiling && /^Reloading assemblies after finishing script compilation|^- Finished resetting the current domain,/.test(line)) {
          compiling = false;
          notify('compiled');
        } else if (/^Entering Playmode\b/i.test(line)) notify('play');
        else if (/^Build completed with a result of '/.test(line)) notify(line.includes("'Succeeded'") ? 'built' : 'failed', Number(/ in (\d+) seconds/.exec(line)?.[1] || 0));
      }
    } catch { /* Editor absent, rotating, or briefly sharing the log exclusively. */ }
    finally { if (handle) await handle.close(); busy = false; }
  };
}

module.exports = { watch };
