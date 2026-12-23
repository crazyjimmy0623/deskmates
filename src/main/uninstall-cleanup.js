// Run by the uninstaller (build/installer.nsh) before the files go, with Deskmates.exe as plain Node: takes our
// hooks out of Claude Code, Codex and Antigravity, which would otherwise go on calling an app that isn't there.
// Nothing is said and nothing stops the uninstaller; a settings file we can't read is left as it is.
require('./hooks-install').uninstall();
require('./agent-hooks').disconnect();
