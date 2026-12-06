# /// script
# requires-python = ">=3.12"
#
# [tool.orcaslicer.plugin]
# name = "Printer Hub"
# description = "Your printers in a Printer Hub window inside Orca: camera, progress, temperatures, controls, history, spools, queue, rules and print alerts. Talks to the printers directly; the Printer Hub app doesn't need to be running."
# author = "Printer Hub"
# version = "4.1.0-dev"
# type = "script"
# ///
"""Printer Hub for OrcaSlicer 2.5+ (dev build).

A "Printer Hub" tab in Orca's main window (next to Prepare, Preview and
Device). It reaches each printer through the Printer Hub app when the app runs
on this computer (its local address per printer, so at home or over the
relay), else straight to the printer's Moonraker on the home network. The printer list
lives in printers.json next to this file; Settings can edit it or import it
from the Printer Hub app once when the app happens to be open.

- Opens a Printer Hub window when Orca starts (again from the notification
  or the Plugins dialog), with tabs: Printers, Controls, History, Spools,
  Queue, Rules, Stats, Settings.
- Alerts as Orca notifications: finished, failed, paused, chamber at
  temperature, first layer done, about 10 minutes left.
- Away from home the printers aren't reachable (that needs the app's relay).

Device tab: run this file as a server (python3 printer_hub.py --serve 7140
--bind 192.168.68.64) and set each printer preset's "Web UI" (print_host_webui)
in Orca to http://<server>:7140/ so Orca's Device tab shows the same page.
"""
import json
import os
import re
import socket
import time
import urllib.error
import urllib.parse
import urllib.request

try:
    import orca
except ImportError:  # run directly: the web server behind Orca's Device tab
    orca = None

HERE = os.path.dirname(os.path.abspath(__file__))
CONF = os.path.join(HERE, "printers.json")
APP = "http://127.0.0.1:7126"  # only for "Import from the app"


def log(text):
    """Dev log next to the plugin (Orca shows no Python errors)."""
    try:
        with open(os.path.join(HERE, "plugin.log"), "a") as f:
            f.write("%s %s\n" % (time.strftime("%H:%M:%S"), text))
    except Exception:
        pass

PAGE = r"""
<style>
  /* Dark like Orca's own panels; accent = Orca's teal. Tokens mirror lib/ui.dart where they overlap. */
  :root { --bg: #1e1e21; --side: #252529; --card: #2b2b30; --line: #3a3a40; --text: #e9e9ec; --muted: #9a9aa2;
          --accent: #00a48e; --accent-soft: rgba(0, 164, 142, .16); --danger: #ff5c74; --warn: #f5a524; --ok: #3ccf8e; color-scheme: dark; }
  * { box-sizing: border-box; }
  html, body { height: 100%; }
  body { margin: 0; background: var(--bg); color: var(--text); font: 13px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif;
         font-variant-numeric: tabular-nums; -webkit-font-smoothing: antialiased; }
  .app { display: grid; grid-template-columns: 232px 1fr; height: 100vh; }
  aside { background: var(--side); border-right: 1px solid var(--line); display: flex; flex-direction: column; min-height: 0; }
  aside h1 { font-size: 12px; font-weight: 600; letter-spacing: .06em; text-transform: uppercase; color: var(--muted); margin: 16px 16px 8px; }
  .plist { flex: 1; overflow: auto; padding: 0 8px; }
  .pitem { display: grid; grid-template-columns: 10px 1fr; gap: 2px 10px; align-items: center; width: 100%; text-align: left; padding: 10px 10px;
           margin-bottom: 2px; border: 0; border-radius: 8px; background: transparent; color: inherit; cursor: pointer; }
  .pitem:hover { background: rgba(255, 255, 255, .04); }
  .pitem.on { background: var(--accent-soft); box-shadow: inset 2px 0 0 var(--accent); }
  .pitem b { font-size: 13px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .pitem span.sub.done { color: var(--ok); }
  input.bad { border-color: var(--danger) !important; }
  .pitem span.sub { grid-column: 2; color: var(--muted); font-size: 12px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .pbar { grid-column: 2; height: 3px; border-radius: 3px; background: var(--line); overflow: hidden; margin-top: 4px; }
  .pbar > div { height: 100%; background: var(--accent); }
  .led { width: 8px; height: 8px; border-radius: 50%; background: #6b6b73; }
  .led.printing { background: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft); }
  .led.paused { background: var(--warn); } .led.error { background: var(--danger); } .led.ready { background: var(--ok); } .led.off { background: #4a4a50; }
  .foot { display: flex; align-items: center; justify-content: space-between; gap: 8px; padding: 10px 16px; border-top: 1px solid var(--line); color: var(--muted); font-size: 12px; }
  main { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
  header { display: flex; align-items: center; gap: 12px; padding: 16px 24px 0; flex-wrap: wrap; }
  header h2 { margin: 0; font-size: 20px; font-weight: 650; letter-spacing: -.01em; }
  .state { font-size: 12px; padding: 2px 10px; border-radius: 99px; background: var(--card); color: var(--muted); text-transform: capitalize; }
  .state.printing { background: var(--accent-soft); color: var(--accent); } .state.paused { color: var(--warn); } .state.error, .state.offline { color: var(--danger); }
  .grow { flex: 1; }
  nav { display: flex; gap: 4px; padding: 0 24px; margin-top: 12px; border-bottom: 1px solid var(--line); overflow-x: auto; }
  nav button { border: 0; border-radius: 0; background: none; padding: 10px 10px 9px; color: var(--muted); font-size: 13px; border-bottom: 2px solid transparent; }
  nav button:hover { background: none; color: var(--text); }
  nav button.on { color: var(--text); border-bottom-color: var(--accent); }
  #body { flex: 1; overflow: auto; padding: 20px 24px 32px; }
  .tiles { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 12px; }
  .tile { background: var(--card); border-radius: 12px; padding: 14px 16px; }
  .tile small { display: block; color: var(--muted); font-size: 12px; margin-bottom: 4px; }
  .tile .v { font-size: 26px; font-weight: 600; letter-spacing: -.02em; }
  .tile .v em { font-style: normal; font-size: 13px; color: var(--muted); font-weight: 400; margin-left: 6px; }
  .tile.hot .v { color: #ffb26b; }
  .tile svg.spark { display: block; width: 100%; height: 28px; margin-top: 6px; }
  .tile svg.spark polyline { fill: none; stroke: var(--accent); stroke-width: 1.5; vector-effect: non-scaling-stroke; }
  .tile.hot svg.spark polyline { stroke: #ffb26b; }
  .two { display: grid; grid-template-columns: minmax(0, 1.4fr) minmax(0, 1fr); gap: 16px; margin-top: 16px; }
  @media (max-width: 900px) { .two { grid-template-columns: 1fr; } .app { grid-template-columns: 190px 1fr; } }
  .panel { background: var(--card); border-radius: 12px; padding: 16px; }
  .panel h3 { margin: 0 0 12px; font-size: 13px; font-weight: 600; color: var(--muted); }
  .job { display: grid; grid-template-columns: 72px 1fr; gap: 14px; align-items: center; }
  .job img { width: 72px; height: 72px; object-fit: contain; border-radius: 8px; background: #1a1a1d; }
  .job .f { font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .big { height: 8px; border-radius: 8px; background: var(--line); overflow: hidden; margin: 10px 0 6px; }
  .big > div { height: 100%; background: var(--accent); border-radius: 8px; }
  .cam { width: 100%; aspect-ratio: 16 / 9; object-fit: cover; border-radius: 10px; background: #111113; display: block; }
  .nocam { aspect-ratio: 16 / 9; border-radius: 10px; background: #1a1a1d; display: grid; place-items: center; color: var(--muted); text-align: center; padding: 16px; }
  .swatches { display: grid; grid-template-columns: repeat(auto-fill, minmax(64px, 1fr)); gap: 10px; }
  .sw { text-align: center; font-size: 12px; }
  .sw i { display: block; width: 34px; height: 34px; margin: 0 auto 6px; border-radius: 50%; border: 1px solid rgba(255, 255, 255, .15); }
  .sw i.none { border: 1.5px dashed var(--line); background: none !important; }
  .sw span { display: block; color: var(--muted); font-size: 11px; }
  .note { margin-top: 12px; padding: 10px 12px; border-radius: 8px; background: rgba(245, 165, 36, .1); color: var(--warn); font-size: 12px; }
  .note.err { background: rgba(255, 92, 116, .1); color: var(--danger); }
  .muted { color: var(--muted); font-size: 12px; }
  .warn { color: var(--warn); font-size: 12px; }
  .err { color: var(--danger); font-size: 12px; }
  .badge { font-size: 11px; padding: 2px 8px; border-radius: 99px; background: var(--accent); color: #fff; }
  .dot { width: 14px; height: 14px; border-radius: 50%; border: 1px solid rgba(255, 255, 255, .15); display: inline-block; }
  button { font: inherit; font-size: 12px; padding: 6px 12px; border-radius: 8px; border: 1px solid var(--line); background: var(--card); color: inherit; cursor: pointer;
           transition: background-color 150ms ease-out, transform 150ms ease-out; }
  button:hover { background: #34343a; }
  button:active { transform: scale(.97); }
  button.primary { background: var(--accent); border-color: var(--accent); color: #fff; }
  button.danger { color: var(--danger); }
  button.icon { padding: 4px 8px; background: none; border: 0; color: var(--muted); }
  @media (prefers-reduced-motion: reduce) { button { transition: none; } button:active { transform: none; } }
  .acts { display: flex; gap: 6px; flex-wrap: wrap; }
  .sec { max-width: 760px; background: var(--card); border-radius: 12px; padding: 8px 16px; }
  .sec.muted, .sec.err { padding: 16px; }
  .line { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; padding: 8px 0; border-bottom: 1px solid rgba(255, 255, 255, .05); }
  .line:last-child { border-bottom: 0; }
  .lbl { min-width: 90px; font-size: 12px; color: var(--muted); }
  input, select { font: inherit; font-size: 12px; background: #1c1c1f; color: inherit; border: 1px solid var(--line); border-radius: 6px; padding: 5px 8px; }
  input[type=number] { width: 72px; } input[type=text] { width: 170px; } input[type=range] { width: 180px; accent-color: var(--accent); padding: 0; }
  input[type=checkbox] { accent-color: var(--accent); }
  img.thumb { width: 96px; height: 72px; object-fit: cover; border-radius: 8px; margin-right: 4px; }
  .empty { padding: 48px; text-align: center; color: var(--muted); }
  #status { font-size: 12px; }
</style>
<div class="app">
  <aside aria-label="Printers">
    <h1>Printers</h1>
    <div class="plist" id="plist"></div>
    <div class="foot"><span id="status" role="status" aria-live="polite">Connecting…</span>
      <span><select id="every" title="Refresh" aria-label="Refresh every">
        <option value="3000">3 s</option><option value="5000" selected>5 s</option><option value="10000">10 s</option></select>
      <button class="icon" title="Settings" aria-label="Settings" onclick="ph.go('Settings')">⚙</button></span></div>
  </aside>
  <main>
    <header id="head"></header>
    <nav id="tabs" aria-label="Sections"></nav>
    <div id="body"></div>
  </main>
</div>
<script>
(function () {
  var TABS = ["Overview", "Controls", "History", "Spools", "Queue", "Rules", "Stats"];
  var tab = "Overview", who = "", extra = {}, last = null, camOk = {};
  var was = {}, doneAt = {}, hist = {}; // hist: recent temperatures per printer, for the tile graphs // last state per printer; when a print just finished
  function store(k, v) { try { if (v === undefined) return localStorage.getItem(k); localStorage.setItem(k, v); } catch (e) { return null; } }
  function esc(v) { var s = document.createElement("span"); s.textContent = v == null ? "" : String(v); return s.innerHTML; }
  // A JS string literal safe inside a double-quoted HTML attribute.
  function q(v) { return "'" + String(v).replace(/\\/g, "\\\\").replace(/'/g, "\\'").replace(/"/g, "&quot;").replace(/</g, "&lt;") + "'"; }
  function dur(s) { if (!s) return ""; var h = Math.floor(s / 3600), m = Math.round(s % 3600 / 60); return h ? h + " h " + m + " min" : m + " min"; }
  function clock(s) { var d = new Date(Date.now() + s * 1000); return d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }); }
  function t(cur, tgt) { return Math.round(cur || 0) + "°" + (tgt ? " → " + Math.round(tgt) + "°" : ""); }
  function send(o) { orca.postMessage(o); }
  function sel() { return (last && last.printers || []).filter(function (p) { return p.slug === who; })[0]; }
  function busy(p) { return p.state === "printing" || p.state === "paused"; }
  function bust(u) { return u + (u.indexOf("?") < 0 ? "?" : "&") + "t=" + Date.now(); }

  window.ph = {
    act: function (slug, action, params, confirmText) {
      if (confirmText && !confirm(confirmText)) return;
      send({ command: "action", printer: slug, action: action, params: params || {} });
    },
    val: function (id) { var e = document.getElementById(id); return e ? e.value : ""; },
    go: function (name, slug) {
      tab = name; store("ph.tab", tab);
      if (slug) { who = slug; store("ph.who", who); }
      need(); render(true);
    },
    pick: function (slug) { delete doneAt[slug]; who = slug; store("ph.who", who); if (tab === "Settings") tab = "Overview"; need(); render(true); },
    layerAt: function (mm, layer, first) { mm = parseFloat(mm); return mm <= first ? 1 : Math.ceil((mm - first) / layer) + 1; },
    copy: function (text) {
      try { navigator.clipboard.writeText(text); document.getElementById("status").textContent = "Copied"; }
      catch (e) { prompt("Copy:", text); }
    },
    addRow: function () { var c = conf(); c.push({ name: "", host: "", port: 7125 }); drawSettings(c); },
    delRow: function (i) { var c = conf(); c.splice(i, 1); drawSettings(c); },
    // Check the rows before saving: half-filled rows and repeated addresses used to be dropped silently.
    save: function () {
      var rows = conf(), seen = {}, bad = [], st = document.getElementById("status");
      document.querySelectorAll("#conf input.bad").forEach(function (e) { e.classList.remove("bad"); });
      var mark = function (i, k) { var e = document.querySelector('#conf .line[data-i="' + i + '"] [data-k=' + k + ']'); if (e) e.classList.add("bad"); };
      rows.forEach(function (x, i) {
        if (!x.name && !x.host) return;
        if (!x.name) { mark(i, "name"); bad.push("row " + (i + 1) + " needs a name"); }
        if (!x.host || /[\s\/]/.test(x.host)) { mark(i, "host"); bad.push("row " + (i + 1) + " needs an address like 192.168.1.20"); }
        if (x.port < 1 || x.port > 65535) { mark(i, "port"); bad.push("row " + (i + 1) + " has a bad port"); }
        var k = x.host.toLowerCase() + ":" + x.port;
        if (x.host && seen[k] != null) { mark(i, "host"); bad.push(x.host + ":" + x.port + " is listed twice"); }
        seen[k] = i;
      });
      if (bad.length) { st.textContent = "Not saved: " + bad.join("; "); return; }
      send({ command: "save_printers", printers: rows.filter(function (x) { return x.name && x.host; }) });
    },
    importApp: function () { send({ command: "import_app" }); }
  };

  // Per-printer tabs load their data when shown.
  function need() {
    var k = tab.toLowerCase();
    if (["history", "spools", "queue", "rules", "stats"].indexOf(k) >= 0 && who) send({ command: k, printer: who });
  }

  function controls(p) {
    var s = esc(p.slug), slug = q(p.slug), out = '<div class="sec">';
    if (!p.online) return out + '<div class="muted">' + esc(p.name) + ' is offline.</div></div>';
    if (p.plotter) out += '<div class="muted">Pen plotter: plot from the Printer Hub app.</div>';
    else {
      out += '<div class="line"><span class="lbl">Nozzle</span><input type="number" id="nz-' + s + '" value="' + Math.round(p.hotendTarget || 0) + '">' +
        '<button onclick="ph.act(' + slug + ',\'nozzle\',{value:ph.val(\'nz-' + s + '\')})">Set</button><span class="muted">now ' + t(p.hotend) + '</span></div>';
      out += '<div class="line"><span class="lbl">Bed</span><input type="number" id="bd-' + s + '" value="' + Math.round(p.bedTarget || 0) + '">' +
        '<button onclick="ph.act(' + slug + ',\'bed\',{value:ph.val(\'bd-' + s + '\')})">Set</button><span class="muted">now ' + t(p.bed) + '</span></div>';
      if (p.chamberTarget != null)
        out += '<div class="line"><span class="lbl">Chamber</span><input type="number" id="ch-' + s + '" value="' + Math.round(p.chamberTarget || 0) + '">' +
          '<button onclick="ph.act(' + slug + ',\'chamber\',{value:ph.val(\'ch-' + s + '\')})">Set</button><span class="muted">now ' + t(p.chamber) + '</span></div>';
      var o = last.orca || {};
      out += '<div class="line"><span class="lbl">Preheat</span>' +
        (o.nozzle ? '<button onclick="ph.act(' + slug + ',\'preheat\',{nozzle:' + o.nozzle + ',bed:' + o.bed + '})">Orca filament (' + o.nozzle + '/' + o.bed + ')</button>' : '') +
        '<button onclick="ph.act(' + slug + ',\'preheat\',{nozzle:210,bed:60})">PLA</button>' +
        '<button onclick="ph.act(' + slug + ',\'preheat\',{nozzle:240,bed:75})">PETG</button>' +
        '<button onclick="ph.act(' + slug + ',\'preheat\',{nozzle:260,bed:100,chamber:50})">ABS</button>' +
        '<button onclick="ph.act(' + slug + ',\'cooldown\')">Heaters off</button></div>';
    }
    out += '<div class="line"><span class="lbl">Motion</span>' +
      (busy(p) ? '<span class="muted">Home and motors off wait until the print is over.</span>' :
        '<button onclick="ph.act(' + slug + ',\'home\',{},' + q("Home " + p.name + "? It will move.") + ')">Home</button>' +
        '<button onclick="ph.act(' + slug + ',\'motors_off\',{},' + q("Turn " + p.name + "'s motors off?") + ')">Motors off</button>') +
      '<button class="danger" onclick="ph.act(' + slug + ',\'estop\',{},' + q("Emergency stop " + p.name + "?") + ')">E-stop</button></div>';
    if (!p.plotter) (p.fans || []).forEach(function (f) {
      out += '<div class="line"><span class="lbl">' + esc(f.label) + '</span><input type="range" min="0" max="100" value="' + Math.round(f.value * 100) +
        '" onchange="ph.act(' + slug + ',\'fan\',{object:' + q(f.object) + ',value:this.value/100})"><span class="muted">' + Math.round(f.value * 100) + '%</span></div>';
    });
    out += '<div class="line"><span class="lbl">Speed</span><input type="range" min="50" max="200" value="' + p.speed + '" onchange="ph.act(' + slug + ',\'speed\',{value:this.value})"><span class="muted">' + p.speed + '%</span></div>';
    if (!p.plotter) {
      out += '<div class="line"><span class="lbl">Flow</span><input type="range" min="75" max="125" value="' + p.flow + '" onchange="ph.act(' + slug + ',\'flow\',{value:this.value})"><span class="muted">' + p.flow + '%</span></div>';
      out += '<div class="line"><span class="lbl">Z offset</span>' +
        [-0.05, -0.01, 0.01, 0.05].map(function (d) { return '<button onclick="ph.act(' + slug + ',\'zoffset\',{value:' + d + '})">' + (d > 0 ? "+" : "") + d + '</button>'; }).join("") +
        '<span class="muted">' + (p.zOffset || 0).toFixed(3) + ' mm</span></div>';
    }
    if (p.canPauseAtLayer && !p.plotter)
      out += '<div class="line"><span class="lbl">Pause at</span><input type="number" id="pl-' + s + '" value="' + ((p.layer || 0) + 1) + '">' +
        '<button onclick="ph.act(' + slug + ',\'pause_at_layer\',{value:ph.val(\'pl-' + s + '\')})">Set layer</button>' +
        '<button onclick="ph.act(' + slug + ',\'pause_at_layer\',{value:0})">Off</button></div>' +
        (p.layerHeight ? '<div class="line"><span class="lbl"></span><input type="number" step="0.1" id="ph-' + s + '" value="10"> mm' +
          '<button onclick="ph.act(' + slug + ',\'pause_at_layer\',{value:ph.layerAt(ph.val(\'ph-' + s + '\'),' + p.layerHeight + ',' + (p.firstLayerHeight || p.layerHeight) + ')})">Set height</button></div>' : '');
    if ((p.macros || []).length)
      out += '<div class="line"><span class="lbl">Macro</span><select id="mc-' + s + '">' + p.macros.map(function (m) { return '<option>' + esc(m) + '</option>'; }).join("") +
        '</select><button onclick="ph.act(' + slug + ',\'macro\',{name:ph.val(\'mc-' + s + '\')},\'Run \'+ph.val(\'mc-' + s + '\')+\'?\')">Run</button></div>';
    if ((p.objects || []).length && busy(p))
      out += '<div class="line"><span class="lbl">Objects</span><select id="ob-' + s + '">' + p.objects.map(function (m) { return '<option>' + esc(m) + '</option>'; }).join("") +
        '</select><button class="danger" onclick="ph.act(' + slug + ',\'exclude\',{name:ph.val(\'ob-' + s + '\')},\'Stop printing \'+ph.val(\'ob-' + s + '\')+\'?\')">Exclude</button></div>';
    if (p.heater)
      out += '<div class="line"><span class="lbl">Heater</span><span class="muted">' + (p.heater.fault ? "fault " + esc(p.heater.faultReason || "") : esc(p.heater.mode || "off")) + '</span>' +
        '<button onclick="ph.act(' + slug + ',\'heater_filter\',{value:1})">Filter on</button>' +
        '<button onclick="ph.act(' + slug + ',\'heater_filter\',{value:0})">Filter off</button>' +
        (p.heater.fault ? '<button onclick="ph.act(' + slug + ',\'heater_reset\')">Clear fault</button>' : '') +
        '<span class="muted">Drying: use the app.</span></div>';
    if (p.meshRange != null) out += '<div class="muted">Bed mesh range ' + p.meshRange.toFixed(3) + ' mm</div>';
    return out + '</div>';
  }

  function history(p) {
    var h = (extra[p.slug] || {}).history;
    if (!h) return '<div class="sec muted">Loading history…</div>';
    if (h.error) return '<div class="sec err">' + esc(h.error) + '</div>';
    var done = h.filter(function (j) { return j.status === "completed"; }).length, fin = h.filter(function (j) { return j.status !== "in_progress"; }).length;
    var out = '<div class="sec"><div class="muted">Last ' + h.length + ' prints · ' + (fin ? Math.round(done * 100 / fin) : 0) + '% succeeded</div>';
    h.forEach(function (j) {
      var icon = { completed: "✓", cancelled: "✕", in_progress: "…" }[j.status] || "!";
      var short = j.file.split("/").pop();
      out += '<div class="line">' + icon + ' <span>' + esc(short) + '</span> <span class="muted">' + dur(j.duration) + ' · ' +
        new Date(j.start).toLocaleDateString() + '</span>' +
        (j.exists && !busy(p) ? '<button onclick="ph.act(' + q(p.slug) + ',\'reprint\',{file:' + q(j.file) + '},' + q("Print " + short + " again on " + p.name + "?") + ')">Reprint</button>' : '') + '</div>';
      if ((j.pictures || []).length)
        out += '<div>' + j.pictures.map(function (u) { return '<img class="thumb" src="' + esc(u) + '" alt="">'; }).join("") + '</div>';
    });
    return out + '</div>';
  }

  function spools(p) {
    var d = (extra[p.slug] || {}).spools;
    if (!d) return '<div class="sec muted">Loading spools…</div>';
    if (d.error) return '<div class="sec err">' + esc(d.error) + '</div>';
    if (!d.enabled) return '<div class="sec muted">Spoolman isn\'t set up on ' + esc(p.name) + '.</div>';
    var lanes = (p.filaments || []).filter(function (f) { return f.label && /^T\d/.test(f.label); });
    var s = esc(p.slug), out = '<div class="sec">' + (d.spools.length ? inventory(d) : '');
    d.spools.forEach(function (sp) {
      out += '<div class="line"><span class="dot" style="background:' + esc(sp.color || "transparent") + '"></span>' + esc(sp.name || ("Spool " + sp.id)) +
        ' <span class="' + (sp.remaining != null && sp.remaining < 100 ? "warn" : "muted") + '">' + esc(sp.material) + (sp.remaining != null ? ' · ' + Math.round(sp.remaining) + ' g' : '') +
        (sp.remaining != null && sp.remaining < 100 ? ' · low' : '') + (sp.id === d.active ? ' · active' : '') + '</span>' +
        (lanes.length ? '<select id="sl-' + s + '-' + sp.id + '">' + lanes.map(function (l) { return '<option value="E' + esc(l.label.slice(1)) + '">' + esc(l.label) + '</option>'; }).join("") +
          '</select><button onclick="ph.act(' + q(p.slug) + ',\'link_spool\',{lane:ph.val(\'sl-' + s + '-' + sp.id + '\'),spool:' + sp.id + '})">Load</button>' : '') + '</div>';
    });
    if (!d.spools.length) out += '<div class="muted">No spools yet.</div>';
    return out + '</div>';
  }

  function inventory(d) {
    var by = {}, low = [];
    d.spools.forEach(function (sp) {
      var m = (sp.material || "Unknown").toUpperCase();
      by[m] = (by[m] || 0) + (sp.remaining || 0);
      if (sp.remaining != null && sp.remaining < 200) low.push(m + " " + (sp.name || "") + " (" + Math.round(sp.remaining) + " g)");
    });
    var out = '<div class="muted">' + Object.keys(by).sort().map(function (m) { return esc(m) + " " + (by[m] / 1000).toFixed(2) + " kg"; }).join(" · ") + '</div>';
    if (low.length) out += '<div class="line"><span class="warn">' + low.length + ' to buy</span><button onclick="ph.copy(' + q("Filament to buy:\n" + low.join("\n")) + ')">Copy list</button></div>';
    return out;
  }

  function rules(p) {
    var r = (extra[p.slug] || {}).rules;
    if (!r) return '<div class="sec muted">Loading rules…</div>';
    if (r.error) return '<div class="sec err">' + esc(r.error) + '</div>';
    if (!r.length) return '<div class="sec muted">No rules. Add them in the Printer Hub app (Tools → Rules).</div>';
    return '<div class="sec">' + r.map(function (x, i) {
      return '<div class="line"><input type="checkbox" ' + (x.off ? "" : "checked") + ' onchange="ph.act(' + q(p.slug) + ',\'rule_toggle\',{index:' + i + '})"> ' +
        esc((x.on === "time" ? "Daily " + x.at : String(x.on || "").replace(/_/g, " ") + (x.at ? " " + x.at : "")) + " → " + (x.label || x["do"]) +
          ((x.days && x.days.length) || x.from ? " (" + [(x.days || []).map(function (d) { return ["Mon","Tue","Wed","Thu","Fri","Sat","Sun"][d - 1]; }).join(" "),
            x.from ? x.from + "–" + x.to : ""].filter(Boolean).join(", ") + ")" : "")) + '</div>';
    }).join("") + '</div>';
  }

  function queue(p) {
    var d = (extra[p.slug] || {}).queue;
    if (!d) return '<div class="sec muted">Loading queue…</div>';
    if (d.error) return '<div class="sec err">' + esc(d.error) + '</div>';
    if (!d.jobs.length) return '<div class="sec muted">The queue is empty. Add files in the Printer Hub app (Files → long-press → Queue).</div>';
    var at = p.eta && busy(p) ? p.eta : 0;
    return '<div class="sec"><div class="muted">Queue ' + esc(d.state) + '</div>' + d.jobs.map(function (j, i) {
      at += j.estimate || 0;
      return '<div class="line">' + (i + 1) + '. <span>' + esc(j.file.split("/").pop()) + '</span> <span class="muted">' +
        (j.estimate ? dur(j.estimate) + ', done ' + clock(at) : '') + '</span>' +
        '<button onclick="ph.act(' + q(p.slug) + ',\'dequeue\',{id:' + q(j.id) + '})">Remove</button></div>';
    }).join("") + '</div>';
  }

  function stats(p) {
    var d = (extra[p.slug] || {}).stats;
    if (!d) return '<div class="sec muted">Loading stats…</div>';
    if (d.error) return '<div class="sec err">' + esc(d.error) + '</div>';
    var out = '<div class="sec"><div>' + d.jobs + ' prints · ' + Math.round(d.hours) + ' h · ' + d.kg.toFixed(2) + ' kg · ' +
      Math.round(d.success * 100) + '% succeeded</div><div class="muted">Best run ' + d.bestStreak + ' good prints, now ' + d.currentStreak + '</div>';
    (d.byMaterial || []).forEach(function (m) { out += '<div class="line muted">' + esc(m.material) + ': ' + m.prints + ' prints, ' + Math.round(m.rate * 100) + '%</div>'; });
    return out + '</div>';
  }

  function look(p) { return !p.online ? "off" : p.state === "error" || (p.heater && p.heater.fault) ? "error" : p.state === "paused" ? "paused" : p.state === "printing" ? "printing" : "ready"; }
  function summary(p) {
    if (!p.online) return "Offline";
    if (p.stale) return "Reconnecting…";
    if (doneAt[p.slug] && p.state === "complete") return "Finished " + new Date(doneAt[p.slug]).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
    if (busy(p)) return Math.round(p.progress * 100) + "%" + (p.eta ? " · done " + clock(p.eta) : "");
    if (p.plotter) return "Pen plotter · " + p.state;
    return Math.round(p.hotend) + "° / " + Math.round(p.bed) + "° · " + p.state;
  }
  function sidebar(ps) {
    return ps.map(function (p) {
      return '<button class="pitem' + (p.slug === who && tab !== "Settings" ? " on" : "") + '" onclick="ph.pick(' + q(p.slug) + ')">' +
        '<span class="led ' + look(p) + '"></span><b>' + esc(p.name) + '</b><span class="sub' + (doneAt[p.slug] && p.state === "complete" ? ' done' : '') + '">' + esc(summary(p)) + '</span>' +
        (busy(p) ? '<span class="pbar"><div style="width:' + Math.round(p.progress * 100) + '%"></div></span>' : '') + '</button>';
    }).join("") || '<div class="muted" style="padding:8px">No printers yet.</div>';
  }
  function head(p) {
    var slug = q(p.slug), st = p.online ? p.state : "offline";
    return '<h2>' + esc(p.name) + '</h2><span class="state ' + esc(st) + '">' + esc(st) + '</span>' +
      (inOrca(p) ? '<span class="badge">selected in Orca</span>' : '') + '<span class="grow"></span><div class="acts">' +
      (p.online && p.light != null ? '<button onclick="ph.act(' + slug + ',\'light\')">Light ' + (p.light ? "off" : "on") + '</button>' : '') +
      (p.state === "printing" ? '<button onclick="ph.act(' + slug + ',\'pause\',{},' + q("Pause " + p.name + "?") + ')">Pause</button>' : '') +
      (p.state === "paused" ? '<button class="primary" onclick="ph.act(' + slug + ',\'resume\')">Resume</button>' : '') +
      (busy(p) ? '<button class="danger" onclick="ph.act(' + slug + ',\'cancel\',{},' + q("Cancel the print on " + p.name + "?") + ')">Cancel</button>' : '') +
      (p.online ? '<button title="No alerts from this printer for an hour" onclick="ph.act(' + slug + ',\'snooze\',{value:1})">Snooze alerts</button>' : '') + '</div>';
  }
  function inOrca(p) { var o = last.orca || {}; return o.host && o.host.split("://").pop().split("/")[0] === p.host + ":" + p.port; }
  // A tiny line of the last few minutes (while the page is open), scaled to its own range.
  function spark(v) {
    if (!v || v.length < 2) return '';
    var lo = Math.min.apply(null, v), hi = Math.max.apply(null, v), span = Math.max(hi - lo, 5);
    var pts = v.map(function (x, i) { return (i / (v.length - 1) * 100).toFixed(1) + "," + (26 - (x - lo) / span * 24).toFixed(1); });
    return '<svg class="spark" viewBox="0 0 100 28" preserveAspectRatio="none" aria-hidden="true"><polyline points="' + pts.join(" ") + '"/></svg>';
  }
  function tile(label, cur, tgt, hot, v) {
    return '<div class="tile' + (hot ? " hot" : "") + '"><small>' + label + '</small><div class="v">' + Math.round(cur || 0) + '°' +
      (tgt ? '<em>→ ' + Math.round(tgt) + '°</em>' : '<em>off</em>') + '</div>' + spark(v) + '</div>';
  }
  function overview(p) {
    if (!p.online) return '<div class="empty">' + esc(p.name) + ' isn\'t answering at ' + esc(p.host + ":" + p.port) + (p.error ? ' (' + esc(p.error) + ')' : '') + '.<br>Check it\'s on and on the home network.</div>';
    var o = last.orca || {}, h = '', notes = [];
    if (!p.plotter)
      h += '<div class="tiles">' + tile("Nozzle", p.hotend, p.hotendTarget, p.hotendTarget > 0, (hist[p.slug] || {}).n) +
        tile("Bed", p.bed, p.bedTarget, p.bedTarget > 0, (hist[p.slug] || {}).b) +
        (p.chamber != null ? tile("Chamber", p.chamber, p.chamberTarget, p.chamberTarget > 0, (hist[p.slug] || {}).c) : '') +
        '<div class="tile"><small>Speed · Flow</small><div class="v">' + p.speed + '%<em>' + p.flow + '%</em></div></div></div>';
    else
      h += '<div class="tiles"><div class="tile"><small>Pen plotter</small><div class="v" style="font-size:16px">Plot from the Printer Hub app</div></div>' +
        '<div class="tile"><small>Speed</small><div class="v">' + p.speed + '%</div></div></div>';
    var job;
    if (busy(p))
      job = '<div class="job">' + (p.thumb ? '<img src="' + esc(p.thumb) + '" alt="" onerror="this.style.visibility=\'hidden\'">' : '<img alt="">') +
        '<div style="min-width:0"><div class="f">' + esc((p.file || "").split("/").pop()) + '</div>' +
        '<div class="big"><div style="width:' + Math.round(p.progress * 100) + '%"></div></div>' +
        '<div class="muted">' + Math.round(p.progress * 100) + '%' + (p.layer ? ' · layer ' + p.layer + (p.layers ? ' of ' + p.layers : '') : '') +
        (p.eta ? ' · ' + dur(p.eta) + ' left · done ' + clock(p.eta) : '') + '</div></div></div>' +
        (p.message && p.state === "paused" ? '<div class="note">' + esc(p.message) + '</div>' : '');
    else
      job = '<div class="muted">' + (p.state === "complete" && p.file ? 'Finished ' + esc(p.file.split("/").pop()) + '.' : 'Nothing printing.') +
        ' <a href="#" style="color:var(--accent)" onclick="ph.go(\'History\');return false">History</a></div>';
    var cam = '<img class="cam" id="cam" src="' + esc(camOk[p.slug] || p.camera || "") + '" alt="Camera">';
    var fil = (p.filaments || []).map(function (f) {
      return '<div class="sw"><i class="' + (f.color ? '' : 'none') + '" style="background:' + esc(f.color || "none") + '"></i>' + esc(f.label) + '<span>' + esc(f.material || "empty") + '</span></div>';
    }).join("");
    if (inOrca(p))
      (o.materials || []).forEach(function (m, i) {
        var f = (p.filaments || []).filter(function (x) { return x.tool === i; })[0];
        if (f && f.material && m && f.material.toUpperCase() !== m.toUpperCase()) notes.push("Orca slot " + (i + 1) + " is " + m + ", but " + f.label + " has " + f.material + ".");
      });
    if (!inOrca(p) && p.model && o.name && o.name.indexOf(p.model) === 0)
      notes.push("Orca's printer \"" + o.name + "\" sends to " + (o.host || "nowhere") + ". Set its host to " + p.host + ":" + p.port + " to send to " + p.name + ".");
    if (p.heater && p.heater.fault) notes.push("Heater fault " + (p.heater.faultReason || ""));
    var jobP = '<div class="panel"><h3>' + (busy(p) ? "Printing" : "Job") + '</h3>' + job + '</div>';
    var filP = fil ? '<div class="panel"><h3>Filament</h3><div class="swatches">' + fil + '</div></div>' : '';
    h += p.camera ? '<div class="two"><div class="panel"><h3>Camera</h3>' + cam + '</div><div>' + jobP + (filP ? '<div style="margin-top:16px">' + filP + '</div>' : '') + '</div></div>'
      : '<div class="two" style="grid-template-columns:1fr 1fr">' + jobP + filP + '</div><div class="muted" style="margin-top:12px">No camera picture here' +
        (p.model.indexOf("Creality") === 0 ? ' (the K2\'s WebRTC camera shows in the Printer Hub app)' : '') + '.</div>';
    return h + notes.map(function (n) { return '<div class="note">' + esc(n) + '</div>'; }).join("");
  }
  // Load the next camera frame off-screen and swap it in, so the picture never blanks.
  function refreshCam() {
    var img = document.getElementById("cam"), p = sel();
    if (!img || !p || !p.camera) return;
    var next = new Image(), url = bust(p.camera), slug = p.slug;
    next.onload = function () { camOk[slug] = url; var cur = document.getElementById("cam"); if (cur) cur.src = url; };
    next.src = url;
  }

  function conf() {
    var rows = document.querySelectorAll("#conf .line[data-i]");
    if (!rows.length) return ((last && last.config) || []).map(function (x) { return { name: x.name, host: x.host, port: x.port }; });
    return Array.prototype.map.call(rows, function (r) {
      var v = function (k) { return r.querySelector("[data-k=" + k + "]").value.trim(); };
      return { name: v("name"), host: v("host"), port: parseInt(v("port"), 10) || 7125 };
    });
  }
  function drawSettings(c) {
    document.getElementById("body").innerHTML = settings(c);
  }
  function settings(c) {
    c = c || conf();
    return '<div class="sec" id="conf"><div class="muted">The plugin talks to each printer\'s Moonraker on your home network; the Printer Hub app doesn\'t need to run.</div>' +
      c.map(function (x, i) {
        return '<div class="line" data-i="' + i + '"><input type="text" data-k="name" placeholder="Name" value="' + esc(x.name) + '">' +
          '<input type="text" data-k="host" placeholder="192.168.1.20" value="' + esc(x.host) + '">' +
          '<input type="number" data-k="port" value="' + esc(x.port || 7125) + '">' +
          '<button onclick="ph.delRow(' + i + ')">Remove</button></div>';
      }).join("") +
      '<div class="acts" style="padding:12px 0"><button onclick="ph.addRow()">Add printer</button><button class="primary" onclick="ph.save()">Save</button>' +
      (orca.web ? '' : '<button onclick="ph.importApp()">Import from the Printer Hub app</button>') + '</div>' +
      '<div class="muted" style="margin-top:8px">To send prints from Orca, set the printer\'s host in Orca to the same address (for example ' +
      esc(((c[0] || {}).host || "192.168.1.20") + ":" + ((c[0] || {}).port || 7125)) + ').</div></div>';
  }

  function render(force) {
    var body = document.getElementById("body"), ps = (last && last.printers) || [];
    document.getElementById("plist").innerHTML = sidebar(ps);
    if (tab === "Settings") {
      document.getElementById("head").innerHTML = '<h2>Settings</h2>';
      document.getElementById("tabs").innerHTML = '';
      if (force || !document.getElementById("conf")) body.innerHTML = settings();
      return;
    }
    if (!last) return;
    if (!ps.length) { document.getElementById("head").innerHTML = '<h2>Printer Hub</h2>'; body.innerHTML = '<div class="empty">No printers yet. Add them in Settings (⚙ at the bottom left).</div>'; return; }
    if (!sel()) who = ps[0].slug;
    var p = sel();
    document.getElementById("head").innerHTML = head(p);
    document.getElementById("tabs").innerHTML = TABS.map(function (n) {
      return '<button class="' + (n === tab ? "on" : "") + '" onclick="ph.go(\'' + n + '\')">' + n + '</button>';
    }).join("");
    // Don't redraw under the user's fingers (typing, a slider, an open list).
    var a = document.activeElement;
    if (!force && a && (a.tagName === "INPUT" || a.tagName === "SELECT") && body.contains(a)) return;
    body.innerHTML = tab === "Overview" ? overview(p) : tab === "Controls" ? controls(p) : tab === "History" ? history(p)
      : tab === "Spools" ? spools(p) : tab === "Queue" ? queue(p) : tab === "Rules" ? rules(p) : stats(p);
    if (tab === "Overview") refreshCam();
  }


  orca.onMessage(function (m) {
    var st = document.getElementById("status");
    if (!m) return;
    if (m.command === "note") { st.textContent = m.text; return; }
    if (m.command === "extra") { extra[m.printer] = extra[m.printer] || {}; extra[m.printer][m.kind] = m.data; render(true); return; }
    if (m.command !== "printers") return;
    var first = !last;
    // A print that was running at the last poll and is complete now just finished.
    m.printers.forEach(function (p) {
      if (busy({ state: was[p.slug] }) && p.state === "complete") doneAt[p.slug] = Date.now();
      if (busy(p)) delete doneAt[p.slug];
      was[p.slug] = p.state;
      if (p.online && !p.stale) {
        var h = hist[p.slug] = hist[p.slug] || { n: [], b: [], c: [] };
        var add = function (a, x) { if (x != null) { a.push(x); if (a.length > 120) a.shift(); } };
        add(h.n, p.hotend); add(h.b, p.bed); add(h.c, p.chamber);
      }
    });
    last = m; render(first);
    var off = m.printers.filter(function (p) { return !p.online; }).length;
    st.textContent = off ? off + " offline" : "Live · " + new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
    if (first) need();
  });

  tab = TABS.indexOf(store("ph.tab")) >= 0 ? store("ph.tab") : "Overview";
  who = store("ph.who") || "";
  var every = document.getElementById("every");
  every.value = store("ph.every") || "5000";
  var timer = null;
  // No polling while the page is hidden (another Orca tab): no load on the printers for nothing.
  function tick() { if (!document.hidden) send({ command: "refresh" }); }
  document.addEventListener("visibilitychange", function () { if (!document.hidden) tick(); });
  // Keys: 1-7 switch tabs, [ and ] step through the printers.
  document.addEventListener("keydown", function (e) {
    var a = document.activeElement;
    if (a && (a.tagName === "INPUT" || a.tagName === "SELECT" || a.tagName === "TEXTAREA")) return;
    var n = parseInt(e.key, 10);
    if (n >= 1 && n <= TABS.length) { ph.go(TABS[n - 1]); e.preventDefault(); return; }
    var ps = (last && last.printers) || [];
    if ((e.key === "[" || e.key === "]") && ps.length) {
      var i = ps.map(function (p) { return p.slug; }).indexOf(who);
      ph.pick(ps[(i + (e.key === "]" ? 1 : ps.length - 1)) % ps.length].slug);
      e.preventDefault();
    }
  });
  function schedule() { if (timer) clearInterval(timer); timer = setInterval(tick, parseInt(every.value, 10)); }
  every.addEventListener("change", function () { store("ph.every", every.value); schedule(); });
  render(true); tick(); schedule();
})();
</script>
"""

# --- Printers list -----------------------------------------------------------


def slug(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")


def load_conf():
    try:
        with open(CONF) as f:
            return [p for p in json.load(f) if p.get("name") and p.get("host")]
    except Exception:
        return []


def save_conf(printers):
    clean = [{"name": str(p["name"])[:60], "host": str(p["host"]).strip(), "port": int(p.get("port") or 7125)}
             for p in printers if p.get("name") and p.get("host")]
    for p in clean:  # a host name or IP, nothing else (no paths or schemes)
        if not re.fullmatch(r"[A-Za-z0-9.\-]+", p["host"]) or not 0 < p["port"] < 65536:
            raise ValueError("%s: host must look like 192.168.1.20" % p["name"])
    with open(CONF, "w") as f:
        json.dump(clean, f, indent=2)
    return clean


def import_from_app():
    with urllib.request.urlopen(APP + "/hub/printers", timeout=3) as r:
        ps = json.loads(r.read().decode("utf-8"))
    return save_conf([{"name": p["name"], "host": p["host"], "port": p.get("port") or 7125} for p in ps])


# --- Moonraker ---------------------------------------------------------------

WANTED = {
    "print_stats", "heater_bed", "extruder", "display_status", "virtual_sdcard", "toolhead", "gcode_move",
    "fan", "box", "bed_mesh", "exclude_object", "output_pin LED", "led cavity_led", "motion_report",
    "heater_generic chamber_heater", "heater_generic dragonbreath", "temperature_sensor chamber_temp",
    "temperature_sensor cavity", "output_pin dragonbreath_filter", "dragonbreath", "webhooks",
}
FAN_LABELS = {"fan0": "Part cooling", "cavity_fan": "Cavity", "exhaust_fan": "Exhaust", "circulation_fan": "Circulation",
              "e1_fan": "Part cooling T1", "e2_fan": "Part cooling T2", "e3_fan": "Part cooling T3", "fan1": "Auxiliary",
              "fan2": "Chamber exhaust"}
SNAP_DIR = ".printer-hub/snapshots"


class Sent(Exception):
    """A command was sent but is still running (Moonraker answers when done)."""


_via = {"at": 0.0, "map": {}}  # printer host:port -> the app's local proxy, refreshed every 30 s


def app_proxies(now=None):
    """The Printer Hub app's local address for each printer (127.0.0.1:7130...),
    when the app runs on this computer; {} when it doesn't."""
    now = time.time() if now is None else now
    if now - _via["at"] > 30:
        _via["at"] = now
        try:
            with urllib.request.urlopen(APP + "/hub/printers", timeout=1) as r:
                ps = json.loads(r.read().decode("utf-8"))
            _via["map"] = {"%s:%s" % (x["host"], x.get("port") or 7125): x["proxy"] for x in ps if x.get("proxy")}
        except Exception:
            _via["map"] = {}
    return _via["map"]


def base(p):
    """Through the Printer Hub app when it runs (so the printer is reached at
    home or over its relay, like the app does), else straight to the printer."""
    direct = "%s:%s" % (p["host"], p.get("port") or 7125)
    return "http://%s" % app_proxies().get(direct, direct)


def call(p, method, path, query=None, body=None, timeout=3):
    url = base(p) + path + ("?" + urllib.parse.urlencode(query) if query else "")
    data = None if body is None else json.dumps(body).encode("utf-8")
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Content-Type": "application/json"} if data is not None else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode("utf-8")
    except urllib.error.HTTPError as e:
        try:
            msg = json.loads(e.read().decode("utf-8"))["error"]["message"]
        except Exception:
            msg = e.reason
        raise RuntimeError(msg)
    return (json.loads(raw) if raw else {}).get("result")


def gcode(p, script):
    # Long commands (G28, M191...) finish after the reply would time out; Klipper
    # keeps running them, so a timeout here means "sent", not "failed".
    try:
        call(p, "POST", "/printer/gcode/script", body={"script": script}, timeout=4)
    except (socket.timeout, TimeoutError):
        raise Sent()
    except urllib.error.URLError as e:
        if isinstance(e.reason, (socket.timeout, TimeoutError)):
            raise Sent()
        raise


def color(v):
    s = str(v)
    return None if s == "-1" or len(s) < 6 else "#" + s[-6:].upper()


def grams(mm):
    return mm * 2.405 / 1000 * 1.24  # 1.75 mm filament, PLA density


class Link:
    """One printer: its object list, the current job's metadata, and a pause
    after it stops answering so one offline printer can't stall Orca."""

    def __init__(self, conf):
        self.conf = conf
        self.objects = None
        self.macros = []
        self.plotter = False
        self.meta_file, self.meta = None, {}
        self.camera = None
        self.down_until = 0
        self.misses = 0
        self.last = None  # last good status, shown through short blips
        self.raw = {}

    def poll(self):
        p = self.conf
        out = {"name": p["name"], "slug": slug(p["name"]), "host": p["host"], "port": p.get("port") or 7125, "online": False}
        if time.time() < self.down_until:
            out["error"] = "retrying soon"
            return out
        try:
            if self.objects is None:
                objs = call(p, "GET", "/printer/objects/list", timeout=4)["objects"]
                self.objects = [o for o in objs if o in WANTED or o.startswith(("AFC_lane ", "output_pin fan", "fan_generic "))]
                self.macros = sorted(o[12:] for o in objs if o.startswith("gcode_macro ") and not o[12:].startswith("_"))
                self.plotter = "gcode_macro PLOT_START" in objs and "extruder" not in objs
                self.camera = self._camera()
            st = call(p, "POST", "/printer/objects/query", body={"objects": {o: None for o in self.objects}}, timeout=4)["status"]
        except Exception as e:
            # A Wi-Fi blip or a busy printer misses a reply now and then: keep the last
            # status through 2 misses, call it offline on the 3rd, then wait 10 s.
            self.misses += 1
            why = str(getattr(e, "reason", e))
            log("%s: miss %d (%s)" % (p["name"], self.misses, why))
            if self.misses < 3 and self.last is not None:
                return dict(self.last, stale=True)
            self.objects, self.last, self.down_until = None, None, time.time() + 10
            out["error"] = why
            return out
        self.misses = 0
        self.raw = st
        self._job_meta(st)
        out.update(self._status(st))
        self.last = out
        return out

    def _camera(self):
        p = self.conf
        try:
            for w in call(p, "GET", "/server/webcams/list", timeout=2)["webcams"]:
                u = w.get("snapshot_url") or ""
                if not w.get("enabled", True) or "webrtc" in (w.get("service") or "") and not u.endswith(".jpg"):
                    continue
                if u.startswith("/"):
                    # Snapshot URLs are served by the printer's web server (port 80), not Moonraker.
                    u = "http://%s%s" % (p["host"], u)
                if u.startswith("http"):
                    return u
        except Exception:
            pass
        return None

    def _job_meta(self, st):
        f = (st.get("print_stats") or {}).get("filename") or ""
        if f == self.meta_file:
            return
        self.meta_file, self.meta = f, {}
        if f:
            try:
                self.meta = call(self.conf, "GET", "/server/files/metadata", {"filename": f}, timeout=2) or {}
            except Exception:
                pass

    def _status(self, st):
        g = lambda o, k, d=None: (st.get(o) or {}).get(k, d)
        num = lambda o, k: float(g(o, k) or 0)
        ps = st.get("print_stats") or {}
        info = ps.get("info") or {}
        chamber_h = next((h for h in ("heater_generic chamber_heater", "heater_generic dragonbreath") if h in st), None)
        chamber_s = next((h for h in ("temperature_sensor chamber_temp", "temperature_sensor cavity") if h in st), None)
        progress = float(g("virtual_sdcard", "progress") or g("display_status", "progress") or 0)
        # Progress through the gcode itself, then the slicer's estimate blended with the real pace.
        pos, a, b = g("virtual_sdcard", "file_position"), self.meta.get("gcode_start_byte"), self.meta.get("gcode_end_byte")
        fp = min(1, max(0, (pos - a) / (b - a))) if pos and a is not None and b and b > a else progress
        d, est = float(ps.get("print_duration") or 0), self.meta.get("estimated_time")
        slicer = est * (1 - fp) if est else None
        pace = d / fp - d if fp > 0.005 and d > 0 else None
        eta = (slicer * (1 - fp) + pace * fp) if slicer is not None and pace is not None else (pace if pace is not None else (slicer if d > 0 else None))
        fans = []
        if "fan" in st:
            fans.append({"object": "fan", "label": "Part cooling", "value": num("fan", "speed")})
        for k in sorted(k for k in st if k.startswith("output_pin fan")):
            fans.append({"object": k, "label": FAN_LABELS.get(k[11:], k[11:]), "value": num(k, "value")})
        for k in sorted(k for k in st if k.startswith("fan_generic ")):
            fans.append({"object": k, "label": FAN_LABELS.get(k[12:], k[12:]), "value": num(k, "speed")})
        mesh = [v for row in (g("bed_mesh", "probed_matrix") or []) for v in row]
        dragon = st.get("dragonbreath")
        hoff = g("gcode_move", "homing_origin") or [0, 0, 0]
        thumbs = sorted(self.meta.get("thumbnails") or [], key=lambda t: t.get("width", 0))
        folder = (ps.get("filename") or "").rpartition("/")[0]
        return {
            "online": True, "plotter": self.plotter, "model": self._model(st),
            "state": ps.get("state") or "standby",
            "message": g("display_status", "message") or ps.get("message") or None,
            "file": ps.get("filename") or None, "progress": progress, "eta": eta,
            "layer": info.get("current_layer"), "layers": info.get("total_layer"),
            "hotend": num("extruder", "temperature"), "hotendTarget": num("extruder", "target"),
            "bed": num("heater_bed", "temperature"), "bedTarget": num("heater_bed", "target"),
            "chamber": num(chamber_h or chamber_s, "temperature") if chamber_h or chamber_s else None,
            "chamberTarget": num(chamber_h, "target") if chamber_h else None,
            "speed": round(float(g("gcode_move", "speed_factor", 1)) * 100),
            "flow": round(float(g("gcode_move", "extrude_factor", 1)) * 100),
            "zOffset": hoff[2] if len(hoff) > 2 else 0, "light": led_on(st), "fans": fans,
            "objects": [o["name"] for o in (g("exclude_object", "objects") or [])],
            "macros": self.macros, "canPauseAtLayer": "SET_PAUSE_AT_LAYER" in self.macros,
            "layerHeight": self.meta.get("layer_height"), "firstLayerHeight": self.meta.get("first_layer_height"),
            "meshRange": (max(mesh) - min(mesh)) if mesh else None,
            "heater": {"mode": dragon.get("mode"), "fault": dragon.get("fault"), "faultReason": dragon.get("fault_reason")} if dragon else None,
            "grams": round(grams(float(ps.get("filament_used") or 0))),
            "filaments": self._filaments(st),
            "camera": self.camera,
            "thumb": base(self.conf) + "/server/files/gcodes/" + urllib.parse.quote(
                (folder + "/" if folder else "") + thumbs[-1]["relative_path"]) if thumbs else None,
        }

    def _model(self, st):
        if "led cavity_led" in st or "dragonbreath" in st or any(k.startswith("AFC_lane ") for k in st):
            return "Snapmaker U1"
        if "box" in st:
            return "Creality K2"
        return ""

    def _filaments(self, st):
        out, i = [], 0
        b = st.get("box") or {}
        for n in range(1, 5):
            t = b.get("T%d" % n)
            if not isinstance(t, dict) or t.get("state") != "connect":
                continue
            mats = t.get("material_type") or []
            for s, c in enumerate(t.get("color_value") or []):
                m = str(mats[s]) if s < len(mats) else ""
                out.append({"tool": i, "label": "%d%s" % (n, chr(65 + s)), "color": color(c),
                            "material": "" if color(c) is None or re.fullmatch(r"-?\d*", m) else m})
                i += 1
        for k in sorted(k for k in st if k.startswith("AFC_lane ")):
            v = st[k]
            label = str(v.get("map") or k[9:])
            out.append({"tool": int(re.sub(r"\D", "", label) or i), "label": label,
                        "color": color(str(v.get("color") or "").replace("#", "")) if v.get("load") else None,
                        "material": str(v.get("material") or "")})
            i += 1
        return sorted(out, key=lambda f: f["tool"])

    # --- Actions (same commands and limits as the app) ----------------------

    def act(self, action, q):
        p, st = self.conf, self.raw
        n = lambda k: float(q.get(k) or 0)
        printing = (st.get("print_stats") or {}).get("state") in ("printing", "paused")
        if action in ("pause", "resume", "cancel"):
            return call(p, "POST", "/printer/print/" + action, timeout=10)
        if action == "estop":
            return call(p, "POST", "/printer/emergency_stop", timeout=5)
        if action == "light":
            on = 0 if led_on(st) else 1
            return gcode(p, "SET_LED LED=cavity_led WHITE=%d" % on if "led cavity_led" in st else "SET_PIN PIN=LED VALUE=%d" % on)
        if action == "nozzle":
            return gcode(p, "M104 S%d" % max(0, round(n("value"))))
        if action == "bed":
            return gcode(p, "M140 S%d" % max(0, round(n("value"))))
        if action == "chamber":
            h = next((h for h in ("heater_generic chamber_heater", "heater_generic dragonbreath") if h in st), None)
            if not h:
                raise RuntimeError("no chamber heater")
            return gcode(p, "SET_HEATER_TEMPERATURE HEATER=%s TARGET=%d" % (h.split(" ")[-1], max(0, round(n("value")))))
        if action == "preheat":
            gcode(p, "M104 S%d\nM140 S%d" % (max(0, round(n("nozzle"))), max(0, round(n("bed")))))
            if q.get("chamber") and "heater_generic chamber_heater" in st:
                gcode(p, "SET_HEATER_TEMPERATURE HEATER=chamber_heater TARGET=%d" % max(0, round(n("chamber"))))
            return None
        if action == "cooldown":
            return gcode(p, "TURN_OFF_HEATERS")
        if action == "home":
            if printing:
                raise RuntimeError("can't home while a print is running or paused")
            z = ((st.get("gcode_move") or {}).get("gcode_position") or [0, 0, 0])[2]
            homed = "z" in str((st.get("toolhead") or {}).get("homed_axes") or "")
            lift = 3 - z if homed and z < 3 else 0  # clear the bed first, as the app does
            return gcode(p, ("G91\nG1 Z%.2f F600\nG90\n" % lift if lift > 0 else "") + "G28")
        if action == "motors_off":
            if printing:
                raise RuntimeError("can't turn the motors off while a print is running or paused")
            return gcode(p, "M84")
        if action == "fan":
            obj, v = q.get("object", ""), min(1, max(0, n("value")))
            if obj == "fan":
                return gcode(p, "M106 S%d" % round(v * 255))
            if obj.startswith("fan_generic "):
                return gcode(p, "SET_FAN_SPEED FAN=%s SPEED=%.2f" % (obj[12:], v))
            if obj == "output_pin dragonbreath_filter":
                return gcode(p, "SET_PIN PIN=dragonbreath_filter VALUE=%d" % (v > 0))
            if obj.startswith("output_pin fan"):
                return gcode(p, "M106 P%s S%d" % (obj[14:], round(v * 255)))
            raise RuntimeError("no such fan")
        if action == "speed":
            return gcode(p, "M220 S%d" % min(300, max(10, round(n("value")))))
        if action == "flow":
            return gcode(p, "M221 S%d" % min(150, max(50, round(n("value")))))
        if action == "zoffset":
            mm = min(0.1, max(-0.1, n("value")))
            cur = ((st.get("gcode_move") or {}).get("homing_origin") or [0, 0, 0])[2]
            if (mm < 0 and cur + mm < -0.5 - 1e-9) or (mm > 0 and cur + mm > 1.0 + 1e-9):
                raise RuntimeError("Z offset is already %.2f mm" % cur)
            return gcode(p, "SET_GCODE_OFFSET Z_ADJUST=%.3f MOVE=1" % mm)
        if action == "pause_at_layer":
            v = round(n("value"))
            return gcode(p, "SET_PAUSE_AT_LAYER ENABLE=1 LAYER=%d" % v if v > 0 else "SET_PAUSE_AT_LAYER ENABLE=0")
        if action == "macro":
            if q.get("name") not in self.macros:
                raise RuntimeError("no such macro")
            return gcode(p, q["name"])
        if action == "exclude":
            names = [o["name"] for o in ((st.get("exclude_object") or {}).get("objects") or [])]
            if q.get("name") not in names:
                raise RuntimeError("no such object")
            return gcode(p, "EXCLUDE_OBJECT NAME=%s" % q["name"])
        if action == "heater_filter":
            return gcode(p, "SET_PIN PIN=dragonbreath_filter VALUE=%d" % (n("value") > 0))
        if action == "heater_reset":
            return gcode(p, "DRAGONBREATH_RESET")
        if action == "reprint":
            if printing:
                raise RuntimeError("printer is busy")
            return call(p, "POST", "/printer/print/start", {"filename": q.get("file", "")}, timeout=10)
        if action == "link_spool":
            return gcode(p, "SET_SPOOL_ID LANE=%s SPOOL_ID=%d" % (re.sub(r"[^A-Za-z0-9_]", "", q.get("lane", "")), round(n("spool"))))
        if action == "snooze":
            h = min(24, max(0, n("value")))
            return db_set(p, "snooze", 0 if h <= 0 else int((time.time() + h * 3600) * 1000))
        if action == "dequeue":
            return call(p, "DELETE", "/server/job_queue/job", {"job_ids": q.get("id", "")})
        if action == "rule_toggle":
            rules = db_get(p, "rules") or []
            i = round(n("index"))
            if not 0 <= i < len(rules):
                raise RuntimeError("no such rule")
            rules[i] = dict(rules[i], off=rules[i].get("off") is not True)
            return db_set(p, "rules", rules)
        raise RuntimeError("unknown action")

    # --- Tabs that load on demand ---------------------------------------------

    def extra(self, kind):
        p = self.conf
        if kind == "history":
            jobs = call(p, "GET", "/server/history/list", {"limit": 10, "order": "desc"})["jobs"]
            try:
                snaps = [f["filename"] for f in call(p, "GET", "/server/files/directory", {"path": "gcodes/" + SNAP_DIR})["files"]]
            except Exception:
                snaps = []
            return [{"file": j["filename"], "status": j["status"], "start": int((j.get("start_time") or 0) * 1000),
                     "duration": j.get("print_duration") or j.get("total_duration") or 0, "exists": j.get("exists") is True,
                     "pictures": [base(p) + "/server/files/gcodes/" + urllib.parse.quote(SNAP_DIR + "/" + s)
                                  for s in snapshots_for(j, snaps)]} for j in jobs]
        if kind == "spools":
            try:
                on = (call(p, "GET", "/server/spoolman/status") or {}).get("spoolman_connected") is True
            except Exception:
                on = False
            if not on:
                return {"enabled": False}
            active = (call(p, "GET", "/server/spoolman/spool_id") or {}).get("spool_id")
            raw = call(p, "POST", "/server/spoolman/proxy", body={"request_method": "GET", "path": "/v1/spool", "use_v2_response": True})
            spools = []
            for s in (raw or {}).get("response") or []:
                if s.get("archived"):
                    continue
                f = s.get("filament") or {}
                hexc = str(f.get("color_hex") or "")
                spools.append({"id": s["id"], "material": f.get("material") or "", "remaining": s.get("remaining_weight"),
                               "name": " ".join(x for x in ((f.get("vendor") or {}).get("name"), f.get("name")) if x),
                               "color": "#" + hexc[:6] if len(hexc) >= 6 else None})
            return {"enabled": True, "active": active, "spools": spools}
        if kind == "rules":
            return db_get(p, "rules") or []
        if kind == "queue":
            r = call(p, "GET", "/server/job_queue/status")
            jobs = []
            for j in r.get("queued_jobs") or []:
                try:
                    est = (call(p, "GET", "/server/files/metadata", {"filename": j["filename"]}, timeout=2) or {}).get("estimated_time")
                except Exception:
                    est = None
                jobs.append({"id": str(j["job_id"]), "file": j["filename"], "estimate": est})
            return {"state": r.get("queue_state"), "jobs": jobs}
        if kind == "stats":
            return stats(call(p, "GET", "/server/history/list", {"limit": 300, "order": "desc"}, timeout=15)["jobs"])
        raise RuntimeError("unknown tab")


def led_on(st):
    if "output_pin LED" in st:
        return (st["output_pin LED"].get("value") or 0) > 0
    c = (st.get("led cavity_led") or {}).get("color_data")
    if not c:
        return None
    return any(x > 0 for x in c[0])


def db_get(p, key):
    try:
        return (call(p, "GET", "/server/database/item", {"namespace": "printer_hub", "key": key}) or {}).get("value")
    except RuntimeError:
        return None  # not stored yet


def db_set(p, key, value):
    return call(p, "POST", "/server/database/item", body={"namespace": "printer_hub", "key": key, "value": value})


def snapshots_for(job, files):
    """Bridge pictures ("stem__epoch__kind.jpg") taken within 3 min of the job's start."""
    stem = re.sub(r"[^\w.-]+", "_", re.sub(r"\.gcode$", "", job["filename"].split("/")[-1], flags=re.I))
    t = int(job.get("start_time") or 0)
    out = []
    for f in files:
        m = re.match(r"^(.*)__(\d+)__(\w+)\.jpg$", f)
        if m and m.group(1) == stem and abs(int(m.group(2)) - t) < 180:
            out.append(f)
    return out


def stats(jobs):
    done = [j for j in jobs if j.get("status") != "in_progress"]
    ok = [j for j in done if j.get("status") == "completed"]
    best = cur = 0
    for j in reversed(done):  # oldest first
        cur = cur + 1 if j.get("status") == "completed" else 0
        best = max(best, cur)
    by = {}
    for j in done:
        m = str((j.get("metadata") or {}).get("filament_type") or "Unknown").split(";")[0] or "Unknown"
        a = by.setdefault(m, [0, 0])
        a[0] += 1
        a[1] += j.get("status") == "completed"
    return {"jobs": len(jobs), "hours": sum((j.get("print_duration") or 0) for j in jobs) / 3600,
            "kg": sum(grams(j.get("filament_used") or 0) for j in jobs) / 1000,
            "success": len(ok) / len(done) if done else 0, "bestStreak": best, "currentStreak": cur,
            "byMaterial": [{"material": m, "prints": a[0], "rate": a[1] / a[0]}
                           for m, a in sorted(by.items(), key=lambda x: -x[1][0])[:6]]}


assert snapshots_for({"filename": "a/Box v2.gcode", "start_time": 1000}, ["Box_v2__1100__first.jpg", "Box_v2__2000__end.jpg", "x__1000__a.jpg"]) == ["Box_v2__1100__first.jpg"]
assert stats([{"status": "completed"}, {"status": "cancelled"}, {"status": "completed"}])["bestStreak"] == 1
assert color("0FF8800") == "#FF8800" and color("-1") is None


# --- Orca --------------------------------------------------------------------


def _first(value):
    if isinstance(value, (list, tuple)):
        return value[0] if value else None
    return value


def orca_context():
    """What Orca has selected now: the printer preset's name and host, the
    filament slots' materials and the first filament's temperatures."""
    out = {}
    try:
        bundle = orca.host.preset_bundle()
        printer = bundle.printers.get_edited_preset()
        out["name"] = str(getattr(printer, "name", "") or "")
        out["host"] = str(printer.config_value("print_host") or "")
        names = list(bundle.current_filament_preset_names())
        mats = []
        for n in names:
            p = bundle.filaments.find_preset(n)
            mats.append(str(_first(p.config_value("filament_type")) or "") if p is not None else "")
        out["materials"] = mats
        if names:
            p = bundle.filaments.find_preset(names[0])
            if p is not None:
                nz = _first(p.config_value("nozzle_temperature"))
                bd = _first(p.config_value("hot_plate_temp")) or _first(p.config_value("textured_plate_temp"))
                if nz:
                    out["nozzle"], out["bed"] = int(float(nz)), int(float(bd or 60))
    except Exception:
        pass
    return out


class HubCore:
    """Everything the page talks to: printers, alerts, actions. Shown in a
    window (PrinterHubPanel) or in its own tab in Orca (PrinterHubTab)."""
    panel = None
    seen = None          # slug -> (state, chamber reached), for alerts
    milestones = {}      # slug -> (file, set of "first"/"almost") already announced
    links = {}           # slug -> Link

    def _open(self):
        if self.panel is not None and self.panel.is_open():
            self.panel.show()
            return
        kw = dict(html=PAGE, title="Printer Hub", width=1000, height=720, on_message=self.on_message, on_close=self.on_close)
        try:
            self.panel = orca.host.ui.create_window(**kw)
        except Exception as e:
            log("create_window failed: %r" % e)
            # ponytail: if this Orca build's create_window takes other arguments, float a dock panel instead.
            self.panel = orca.host.ui.create_dock_panel(dock="float", **kw)
        log("window open")

    def execute(self):
        log("run from the Plugins dialog")
        self._open()
        return orca.ExecutionResult.success("Printer Hub opened.")

    # The window opens only when asked (Plugins dialog); Orca's Device tab is the main view.
    def on_lifecycle_event(self, event, ctx):
        log("event %s" % getattr(event, "name", event))

    def _notify(self, text, warn=False):
        try:
            ui = orca.host.ui
            level = ui.NotificationLevel.WarningNotificationLevel if warn else ui.NotificationLevel.RegularNotificationLevel
            ui.push_notification(level, text, hyper_text="Open Printer Hub", on_click=self._reopen)
        except Exception:
            pass

    def _links(self):
        conf = load_conf()
        keep = {}
        for c in conf:
            s = slug(c["name"])
            old = self.links.get(s)
            keep[s] = old if old is not None and old.conf == c else Link(c)
        self.links = keep
        return conf

    def _alerts(self, printers):
        """Orca notifications on state changes (the first refresh only records)."""
        first = self.seen is None
        seen, self.seen = self.seen or {}, {}
        for p in printers:
            if not p.get("online"):
                continue
            target = p.get("chamberTarget") or 0
            reached = target > 0 and (p.get("chamber") or 0) >= target - 1
            self.seen[p["slug"]] = (p.get("state"), reached)
            if first or p["slug"] not in seen:
                continue
            was, was_reached = seen[p["slug"]]
            now, name = p.get("state"), p["name"]
            if now != was:
                if now == "complete":
                    self._notify("%s: print finished" % name)
                elif now == "error":
                    self._notify("%s: print failed" % name, warn=True)
                elif now == "paused" and was == "printing":
                    self._notify("%s: paused · %s" % (name, p.get("message") or "check the printer"), warn=True)
            if reached and not was_reached:
                self._notify("%s: chamber at %d°C" % (name, target))
            if now == "printing":
                f = p.get("file") or ""
                done_file, done = self.milestones.get(p["slug"], (None, set()))
                if done_file != f:
                    done = set()
                    if done_file is None:  # joined mid-print: don't announce what already passed
                        if (p.get("layer") or 0) >= 2:
                            done.add("first")
                        if p.get("eta") and p["eta"] <= 600:
                            done.add("almost")
                if (p.get("layer") or 0) >= 2 and "first" not in done:
                    done.add("first")
                    self._notify("%s: first layer done, have a look" % name)
                if p.get("eta") and p["eta"] <= 600 and "almost" not in done:
                    done.add("almost")
                    self._notify("%s: about %d min left" % (name, max(1, round(p["eta"] / 60))))
                self.milestones[p["slug"]] = (f, done)

    def _refresh(self):
        conf = self._links()
        if not conf:
            try:
                import_from_app()  # first run: take the app's list once if it's open
                conf = self._links()
            except Exception:
                pass
        printers = [link.poll() for link in self.links.values()]
        self._alerts(printers)
        self.panel.post({"command": "printers", "printers": printers, "orca": orca_context(), "config": conf, "time": time.time()})

    def _note(self, text):
        self.panel.post({"command": "note", "text": text})

    def on_message(self, message):
        if self.panel is None:
            return
        message = message or {}
        command = message.get("command")
        link = self.links.get(message.get("printer", ""))
        if command == "refresh":
            self._refresh()
        elif command == "save_printers":
            try:
                save_conf(message.get("printers") or [])
                self._note("Saved.")
            except Exception as e:
                self._note("Could not save: %s" % e)
            self._refresh()
        elif command == "import_app":
            try:
                self._note("Imported %d printers from the Printer Hub app." % len(import_from_app()))
            except Exception:
                self._note("The Printer Hub app isn't open; add the printers by hand.")
            self._refresh()
        elif link is None:
            self._note("That printer isn't in the list any more.")
        elif command in ("history", "spools", "rules", "queue", "stats"):
            try:
                data = link.extra(command)
            except Exception as e:
                data = {"error": "Could not load %s: %s" % (command, getattr(e, "reason", e))}
            self.panel.post({"command": "extra", "printer": message["printer"], "kind": command, "data": data})
        elif command == "action":
            action = message.get("action", "")
            what = action.replace("_", " ")
            try:
                link.act(action, message.get("params") or {})
                self._note("Done: %s" % what)
            except Sent:
                self._note("Sent: %s (still running on the printer)" % what)
            except Exception as e:
                self._note("Could not %s: %s" % (what, getattr(e, "reason", e)))
            self._refresh()
            follow = {"link_spool": "spools", "rule_toggle": "rules", "dequeue": "queue"}
            if action in follow:
                self.on_message({"command": follow[action], "printer": message.get("printer")})

    def on_close(self):
        self.panel = None
        self._notify("Printer Hub window closed.")

    def _reopen(self):
        self._open()
        return True  # close the notification


class PrinterHubPanel(HubCore, orca.script.ScriptPluginCapabilityBase if orca else object):
    """Printer Hub in a window, from the Plugins dialog."""

    def get_name(self):
        return "Printer Hub window"  # the tab is "Printer Hub"


class _TabPoster:
    """What HubCore calls `panel` when the page is the tab."""

    def __init__(self, tab):
        self.tab = tab

    def post(self, data):
        self.tab.post_message(data)

    def is_open(self):
        return True

    def show(self):
        pass


ICON = r"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#00a48e" stroke-width="1.8"
 stroke-linejoin="round"><rect x="4" y="3" width="16" height="18" rx="2"/><path d="M4 8h16M8 3v5M12 12v4M9 16h6"/></svg>"""


class PrinterHubTab(HubCore, orca.pages.PagesPluginCapabilityBase if orca else object):
    """Printer Hub as its own tab in Orca's main window, next to Prepare, Preview and Device."""

    def get_name(self):
        return "Printer Hub"

    def get_ui(self):
        self.panel = _TabPoster(self)
        return '<!doctype html><html><head><meta charset="utf-8"><title>Printer Hub</title></head><body>%s</body></html>' % PAGE

    def get_icon(self):
        path = os.path.join(HERE, "printer_hub_icon.svg")
        try:
            if not os.path.exists(path):
                with open(path, "w") as f:
                    f.write(ICON)
            return path
        except Exception:
            return ""

    def _open(self):
        try:
            orca.host.ui.go_to_tab("Printer Hub")
        except Exception:
            pass

    def on_close(self):
        pass


# --- Web server for Orca's Device tab ------------------------------------------

# Orca's Device tab is a plain web view: talk to the server instead of the plugin bridge.
WEB_SHIM = r"""<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Printer Hub</title>
<style>
  :root { --orca-border: #4a4a4a; --orca-muted: #9a9a9a; --orca-accent: #009688; color-scheme: dark; }
  body { background: #262629; color: #e6e6e6; font-family: -apple-system, system-ui, sans-serif; }
  input, select { background: #1e1e20; color: inherit; border: 1px solid #4a4a4a; border-radius: 6px; }
</style>
<script>
window.orca = { web: true, cb: null,
  onMessage: function (f) { this.cb = f; },
  postMessage: function (m) {
    var cb = this.cb;
    fetch("/api", { method: "POST", headers: { "Content-Type": "application/json", "X-Printer-Hub": "1" }, body: JSON.stringify(m) })
      .then(function (r) { return r.json(); })
      .then(function (list) { list.forEach(function (x) { cb && cb(x); }); })
      .catch(function () { cb && cb({ command: "note", text: "The Printer Hub server isn't answering." }); });
  } };
</script>"""


def serve(port, binds):
    import threading
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    hub, lock = PrinterHubPanel(), threading.Lock()  # ponytail: one lock, fine for one or two viewers

    class Out:
        def __init__(self):
            self.msgs = []

        def post(self, m):
            self.msgs.append(m)

    class Handler(BaseHTTPRequestHandler):
        def _send(self, code, body, ctype):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path.split("?")[0] != "/":
                return self._send(404, b"not found", "text/plain")
            self._send(200, (WEB_SHIM + PAGE).encode("utf-8"), "text/html; charset=utf-8")

        def do_POST(self):
            # The custom header forces a CORS preflight, so other web pages can't post here.
            if self.path != "/api" or self.headers.get("X-Printer-Hub") != "1":
                return self._send(403, b"forbidden", "text/plain")
            n = int(self.headers.get("Content-Length") or 0)
            if n > 100000:
                return self._send(413, b"too big", "text/plain")
            try:
                msg = json.loads(self.rfile.read(n) or b"{}")
            except ValueError:
                return self._send(400, b"bad json", "text/plain")
            if msg.get("command") == "import_app":
                msgs = [{"command": "note", "text": "Import from the app works only inside Orca's plugin window."}]
            else:
                with lock:
                    hub.panel = Out()
                    hub.on_message(msg if isinstance(msg, dict) else {})
                    msgs = hub.panel.msgs
            self._send(200, json.dumps(msgs).encode("utf-8"), "application/json")

        def log_message(self, *a):
            pass

    servers = [ThreadingHTTPServer((b, port), Handler) for b in binds]
    for srv in servers[1:]:
        threading.Thread(target=srv.serve_forever, daemon=True).start()
    print("Printer Hub Device-tab server on %s port %d (printers: %s)" % (", ".join(binds), port, CONF), flush=True)
    servers[0].serve_forever()


if orca is not None:
    @orca.plugin
    class PrinterHubPlugin(orca.base):
        def register_capabilities(self):
            orca.register_capability(PrinterHubPanel)
            orca.register_capability(PrinterHubTab)
elif __name__ == "__main__":
    import argparse
    a = argparse.ArgumentParser(description="Printer Hub page for Orca's Device tab")
    a.add_argument("--serve", type=int, default=7140)
    a.add_argument("--bind", default="127.0.0.1", help="comma-separated addresses")
    a.add_argument("--conf", help="printers.json path")
    args = a.parse_args()
    if args.conf:
        CONF = args.conf
    serve(args.serve, [b.strip() for b in args.bind.split(",") if b.strip()])
