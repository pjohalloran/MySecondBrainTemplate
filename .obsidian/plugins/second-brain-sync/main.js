/*
 * Second Brain sync: a deliberately tiny Obsidian plugin (no build step, no third-party code).
 * It runs ./scripts/sync-cycle.sh of THIS vault, which mirrors the vault to the iCloud folder the phone uses, converts
 * documents dropped in inbox/ and mirrors the results back (see docs/phone-sync.md).
 *
 * What it does: runs the script in the vault folder when Obsidian starts (after 30 s) and every N minutes, plus two
 * commands: "Sync now" and "Sync now: dry run". Output goes to ~/Library/Logs/<vault>-sync.log. A notice appears only
 * when something went wrong or needs a look. It starts in DRY-RUN mode: nothing is copied until you switch it off in
 * the plugin's settings. It does nothing else: no network, no other commands, no files outside the vault except the log.
 * Desktop only (manifest isDesktopOnly), and the code bails out on mobile.
 */
const { Plugin, PluginSettingTab, Setting, Notice, Platform, FileSystemAdapter } = require("obsidian");

const DEFAULTS = { dryRun: true, intervalMinutes: 10, runOnStart: true };
const START_DELAY_MS = 30 * 1000;
const TIMEOUT_MS = 10 * 60 * 1000;

module.exports = class SecondBrainSync extends Plugin {
  async onload() {
    if (!Platform.isDesktopApp) return;                       // never active on iOS or Android
    this.settings = Object.assign({}, DEFAULTS, await this.loadData());
    this.running = false;
    this.intervalId = null;

    this.addCommand({ id: "sync-now", name: "Sync now (follows the dry-run setting)", callback: () => this.run({ manual: true }) });
    this.addCommand({ id: "sync-dry-run", name: "Sync now: dry run (changes nothing)", callback: () => this.run({ manual: true, forceDry: true }) });
    this.addSettingTab(new SyncSettingTab(this.app, this));

    this.schedule();
    if (this.settings.runOnStart) {
      this.app.workspace.onLayoutReady(() => {
        const t = window.setTimeout(() => this.run({ manual: false }), START_DELAY_MS);
        this.register(() => window.clearTimeout(t));
      });
    }
  }

  onunload() {
    if (this.child) { try { this.child.kill("SIGTERM"); } catch (e) { /* already gone */ } }
  }

  schedule() {
    if (this.intervalId !== null) window.clearInterval(this.intervalId);
    this.intervalId = null;
    const minutes = Number(this.settings.intervalMinutes);
    if (!(minutes >= 1)) return;
    this.intervalId = window.setInterval(() => this.run({ manual: false }), minutes * 60 * 1000);
    this.registerInterval(this.intervalId);
  }

  run({ manual, forceDry }) {
    const fs = require("fs"), os = require("os"), path = require("path"), cp = require("child_process");
    const adapter = this.app.vault.adapter;
    if (!(adapter instanceof FileSystemAdapter)) return;
    const base = adapter.getBasePath();
    const script = path.join(base, "scripts", "sync-cycle.sh");
    if (!fs.existsSync(script)) {
      if (manual) new Notice("Second Brain sync: scripts/sync-cycle.sh not found in this vault.");
      return;
    }
    if (this.running) {
      if (manual) new Notice("Second Brain sync: a sync is already running.");
      return;
    }
    const dry = !!forceDry || !!this.settings.dryRun;
    const logName = path.basename(base).replace(/[^A-Za-z0-9.-]/g, "-") + "-sync.log";
    const logPath = path.join(os.homedir(), "Library", "Logs", logName);
    const env = Object.assign({}, process.env, { NOTIFY: "0" });
    env.PATH = (env.PATH || "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin";
    if (dry) env.DRY_RUN = "1"; else delete env.DRY_RUN;

    let log;
    try {
      fs.mkdirSync(path.dirname(logPath), { recursive: true });
      log = fs.createWriteStream(logPath, { flags: "a" });
    } catch (e) {
      new Notice("Second Brain sync: cannot write the log " + logPath + " (" + e.message + ")");
      return;
    }
    log.write("\n=== " + new Date().toISOString() + " Obsidian sync (" + (dry ? "DRY RUN" : "real") + (manual ? ", manual" : "") + ") ===\n");

    this.running = true;
    const child = cp.spawn("/bin/bash", [script], { cwd: base, env });
    this.child = child;
    child.stdout.pipe(log, { end: false });
    child.stderr.pipe(log, { end: false });
    const timer = window.setTimeout(() => { try { child.kill("SIGTERM"); } catch (e) { /* ignore */ } }, TIMEOUT_MS);
    const finish = (message, ms) => {
      window.clearTimeout(timer);
      this.running = false;
      this.child = null;
      log.end();
      if (message) new Notice(message + " Log: " + logPath, ms || 12000);
    };
    child.on("error", (e) => finish("Second Brain sync could not start: " + e.message + "."));
    child.on("close", (code, signal) => {
      if (code === 0) {
        finish(manual ? "Second Brain sync finished" + (dry ? " (dry run, nothing changed)." : ".") : null, 5000);
      } else if (code === 3) {
        finish("Second Brain sync: something needs a look (a conflict, a refused file name or an inbox file).");
      } else {
        finish("Second Brain sync failed (" + (signal || "exit " + code) + "). If the log says Operation not permitted, macOS blocked the iCloud folder.");
      }
    });
  }
};

class SyncSettingTab extends PluginSettingTab {
  constructor(app, plugin) { super(app, plugin); this.plugin = plugin; }
  display() {
    const { containerEl } = this;
    containerEl.empty();
    const s = this.plugin.settings;
    const save = async () => { await this.plugin.saveData(s); this.plugin.schedule(); };

    new Setting(containerEl)
      .setName("Dry run")
      .setDesc("On: every sync only logs what it would do and changes nothing. Turn it off after you have read a good dry-run log.")
      .addToggle((t) => t.setValue(s.dryRun).onChange(async (v) => { s.dryRun = v; await save(); }));
    new Setting(containerEl)
      .setName("Run every (minutes)")
      .setDesc("0 turns the timer off. Takes effect immediately.")
      .addText((t) => t.setValue(String(s.intervalMinutes)).onChange(async (v) => {
        const n = Number(v); if (Number.isFinite(n) && n >= 0) { s.intervalMinutes = n; await save(); }
      }));
    new Setting(containerEl)
      .setName("Run when Obsidian starts")
      .setDesc("Runs once, 30 seconds after the vault opens. Takes effect next start.")
      .addToggle((t) => t.setValue(s.runOnStart).onChange(async (v) => { s.runOnStart = v; await save(); }));
    containerEl.createEl("p", { text: "Runs scripts/sync-cycle.sh in this vault and logs to ~/Library/Logs. Commands: Sync now, Sync now: dry run." });
  }
}
