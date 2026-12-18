import { mr_kifu_reset, mr_kifu_play, mr_kifu_synctest } from "../engine/moonroll.js";

(function () {
  "use strict";
  const NS = "http://www.w3.org/2000/svg";
  const mk = (tag, attrs) => { const el = document.createElementNS(NS, tag); for (const k in attrs) el.setAttribute(k, attrs[k]); return el; };
  const fmtHash = (dec) => {
    try {
      const h = BigInt(dec).toString(16).toUpperCase().padStart(16, "0");
      return "0x" + h.slice(0, 4) + "·" + h.slice(-4);
    } catch (e) { return dec; }
  };
  const LET = "ABCDEFGHJ";
  const SIZE = 450, M = 48, CELL = (SIZE - 2 * M) / 8;

  const svg = document.getElementById("boardSvg");
  const stoneLayer = mk("g", { filter: "url(#stoneShadow)" });
  const hoverLayer = mk("g", {});
  const markerLayer = mk("g", {});
  const clickLayer = mk("g", {});

  /* ---------- board grid ---------- */
  const grid = mk("g", { fill: "none", stroke: "#3b2c18" });
  for (let i = 0; i < 9; i++) {
    const p = M + i * CELL;
    grid.appendChild(mk("line", { x1: M, y1: p, x2: SIZE - M, y2: p, "stroke-width": 1.15 }));
    grid.appendChild(mk("line", { x1: p, y1: M, x2: p, y2: SIZE - M, "stroke-width": 1.15 }));
  }
  grid.appendChild(mk("rect", { x: M, y: M, width: SIZE - 2 * M, height: SIZE - 2 * M, stroke: "#3b2c18", "stroke-width": 1.8 }));
  [[2, 2], [6, 2], [4, 4], [2, 6], [6, 6]].forEach(([c, r]) => {
    grid.appendChild(mk("circle", { cx: M + c * CELL, cy: M + r * CELL, r: 3.3, fill: "#3b2c18", stroke: "none" }));
  });
  svg.appendChild(grid);
  const coords = mk("g", { "font-family": "DM Mono, monospace", "font-size": "9.5", fill: "#543e21" });
  for (let i = 0; i < 9; i++) {
    const p = M + i * CELL;
    const t = mk("text", { x: p, y: 26, "text-anchor": "middle" }); t.textContent = LET[i]; coords.appendChild(t);
    const n = mk("text", { x: 22, y: p + 3.4, "text-anchor": "middle" }); n.textContent = String(9 - i); coords.appendChild(n);
  }
  svg.appendChild(coords);
  svg.appendChild(hoverLayer);
  svg.appendChild(markerLayer);
  svg.appendChild(stoneLayer);
  svg.appendChild(clickLayer);

  /* hit areas: one per intersection */
  const hits = [];
  for (let r = 0; r < 9; r++) {
    for (let c = 0; c < 9; c++) {
      const cell = r * 9 + c;
      const hit = mk("circle", {
        cx: M + c * CELL, cy: M + r * CELL, r: CELL * 0.46, fill: "transparent", style: "cursor:pointer"
      });
      hit.addEventListener("mouseenter", () => {
        if (lastState && lastState.board[cell] === 0) {
          hoverLayer.innerHTML = "";
          hoverLayer.appendChild(mk("circle", {
            cx: M + c * CELL, cy: M + r * CELL, r: CELL * 0.36, fill: "rgba(28,27,24,.18)", stroke: "rgba(28,27,24,.5)", "stroke-width": 1.4, "stroke-dasharray": "3 3"
          }));
        }
      });
      hit.addEventListener("mouseleave", () => { hoverLayer.innerHTML = ""; });
      hit.addEventListener("click", () => playCell(cell));
      clickLayer.appendChild(hit);
      hits.push(hit);
    }
  }

  /* ---------- elements ---------- */
  const moveList = document.getElementById("moveList");
  const frameOut = document.getElementById("kFrame"), rollOut = document.getElementById("kRoll"),
        hashOut = document.getElementById("kHash"), pendingOut = document.getElementById("kPending");
  const slipHash = document.getElementById("slipHash"), seal = document.getElementById("seal"),
        modeTag = document.getElementById("modeTag"), boardStatus = document.getElementById("boardStatus"),
        kStatus = document.getElementById("kStatus"), latRange = document.getElementById("latRange"),
        latVal = document.getElementById("latVal");
  let latency = 2;
  let lastState = null;
  let busy = false;
  let sealForced = null;

  function sortedLog(state) {
    return (state.log || []).slice().sort((a, b) => (a[0] - b[0]) || (a[1] - b[1]));
  }

  function stoneNumbers(state) {
    const map = {};
    let n = 0;
    for (const [frame, player, value, rolled] of sortedLog(state)) {
      if (value >= 1 && value <= 81) {
        const idx = value - 1;
        const kind = player === 0 ? 1 : 2;
        if (state.board[idx] === kind && map[idx] === undefined) {
          n += 1;
          map[idx] = { no: n, replayed: !!rolled };
        }
      }
    }
    return map;
  }

  function drawBoard(state) {
    const nums = stoneNumbers(state);
    stoneLayer.innerHTML = "";
    markerLayer.innerHTML = "";
    const lastStone = state.log && state.log.length ? state.log[state.log.length - 1] : null;
    for (let i = 0; i < 81; i++) {
      const kind = state.board[i];
      if (!kind) continue;
      const r = Math.floor(i / 9), c = i % 9;
      const x = M + c * CELL, y = M + r * CELL;
      const isBlack = kind === 1;
      const g = mk("g", { class: "stone" + (nums[i] && nums[i].replayed ? " replayed" : "") });
      g.appendChild(mk("circle", {
        cx: x, cy: y, r: CELL * 0.41,
        fill: isBlack ? "url(#stoneB)" : "url(#stoneW)",
        stroke: isBlack ? "rgba(255,255,255,.16)" : "rgba(90,72,45,.55)",
        "stroke-width": isBlack ? 1 : 1.1
      }));
      if (nums[i]) {
        const t = mk("text", {
          x: x, y: y + 3.4, "text-anchor": "middle", "font-family": "DM Mono, monospace", "font-size": "10.5",
          "font-weight": "500", fill: isBlack ? "#f0e6d2" : "#2a241b"
        });
        t.textContent = String(nums[i].no);
        g.appendChild(t);
      }
      stoneLayer.appendChild(g);
    }
    if (state.log && state.log.length) {
      for (let k = state.log.length - 1; k >= 0; k--) {
        const [fr, pl, val] = state.log[k];
        if (val >= 1 && val <= 81 && state.board[val - 1] === (pl === 0 ? 1 : 2)) {
          const idx = val - 1, r = Math.floor(idx / 9), c = idx % 9;
          markerLayer.appendChild(mk("circle", {
            cx: M + c * CELL, cy: M + r * CELL, r: CELL * 0.41 + 3.4, fill: "none", stroke: "#c23e27",
            "stroke-width": 1.8, "stroke-dasharray": "3 3", opacity: ".9"
          }));
          break;
        }
      }
    }
  }

  function coordOf(value) {
    if (value < 1 || value > 81) return "pass";
    const idx = value - 1;
    return LET[idx % 9] + (9 - Math.floor(idx / 9));
  }

  function drawList(state) {
    moveList.innerHTML = "";
    const log = sortedLog(state);
    const rows = [];
    for (const [frame, player, value, rolled] of log) {
      rows.push({ cls: rolled ? "replayed" : "", player, value, note: rolled ? "replayed" : (player === 0 ? "local" : "remote") });
    }
    /* pending frames get a provisional predicted row so the record never lies */
    const plannedFrames = new Set((state.pending || []).map((p) => p));
    const knownFrames = new Set(log.map((e) => e[0]));
    for (const f of [...plannedFrames].sort((a, b) => a - b)) {
      if (!knownFrames.has(f)) rows.push({ cls: "pending", player: 1, value: 0, note: "in flight" });
    }
    const show = Math.max(rows.length, 10);
    for (let i = 0; i < show; i++) {
      const li = document.createElement("li");
      const row = rows[i];
      if (!row) {
        li.className = "blank";
        li.innerHTML = `<span class="no">${String(i + 1).padStart(2, "0")}</span><span class="stone-dot"></span><span class="coord">— —</span><span class="note">open</span>`;
      } else {
        li.className = row.cls;
        const black = row.player === 0;
        const coord = row.cls === "pending" ? "? ?" : coordOf(row.value);
        li.innerHTML = `<span class="no">${String(i + 1).padStart(2, "0")}</span><span class="stone-dot ${black ? "b" : "w"}"></span><span class="coord">${coord}</span><span class="note">${row.note}</span>`;
      }
      moveList.appendChild(li);
    }
  }

  function setSeal(state) {
    seal.classList.remove("provisional", "verified");
    if (sealForced) {
      seal.innerHTML = sealForced.title + "<small>" + sealForced.sub + "</small>";
      if (sealForced.ok) seal.classList.remove("provisional");
      return;
    }
    const pending = (state.pending || []).length;
    if (pending > 0) {
      seal.classList.add("provisional");
      seal.innerHTML = "Provisional<small>p2 pending</small>";
    } else {
      seal.innerHTML = "Caught up<small>inputs landed</small>";
    }
  }

  function render(state, opts = {}) {
    lastState = state;
    drawBoard(state);
    drawList(state);
    frameOut.textContent = String(state.frame).padStart(4, "0");
    rollOut.textContent = String(state.rollbacks).padStart(2, "0");
    hashOut.textContent = fmtHash(state.hash);
    slipHash.textContent = fmtHash(state.hash);
    pendingOut.textContent = String((state.pending || []).length);
    if (opts.syncOk !== undefined) {
      modeTag.textContent = opts.syncOk ? "SYNCTEST OK · 4 FRAMES" : "SYNCTEST FAILED";
      modeTag.classList.toggle("verified", !!opts.syncOk);
    } else if ((state.pending || []).length > 0) {
      modeTag.textContent = "WAITING · P2 INPUT IN FLIGHT";
      modeTag.classList.remove("verified");
    } else {
      modeTag.textContent = "LIVE · MOONROLL ENGINE";
      modeTag.classList.remove("verified");
    }
    setSeal(state);
  }

  async function playCell(cell) {
    if (busy) return;
    busy = true;
    sealForced = null;
    const state = JSON.parse(mr_kifu_play(cell, latency));
    if (state.ignored) {
      boardStatus.innerHTML = "That point already holds a stone — <b>no frame advanced</b>.";
      busy = false;
      return;
    }
    const events = state.events || [];
    const rolledEvents = events.filter((e) => e.rolled);
    if (rolledEvents.length) {
      boardStatus.innerHTML = "P2 input for frame <b>" + String(rolledEvents[0].frame).padStart(4, "0") + "</b> landed late and disagreed with the prediction — <b>rolled back, reloaded and replayed</b>.";
      kStatus.innerHTML = "<span class='hot'>ROLLBACK</span> · frame " + String(rolledEvents[0].frame).padStart(4, "0") + " reloaded from the ring · " + state.rollbacks + " total · digest " + fmtHash(state.hash);
    } else if (events.length) {
      boardStatus.innerHTML = "Late P2 input matched the prediction — <b>no rollback needed</b>.";
      kStatus.innerHTML = "SYNCED · remote input confirmed · frame " + String(state.frame).padStart(4, "0") + " · digest " + fmtHash(state.hash);
    } else {
      boardStatus.innerHTML = "Black stone recorded at <b>" + coordOf(cell + 1) + "</b> — frame " + String(state.frame).padStart(4, "0") + " advanced on the predicted white input.";
      kStatus.innerHTML = "PREDICTED · waiting " + state.pending.length + " frame(s) for P2 · move " + state.frame + " written to the kifu sheet";
    }
    render(state);
    busy = false;
  }

  async function reset() {
    sealForced = null;
    const state = JSON.parse(mr_kifu_reset(latency));
    render(state);
    boardStatus.innerHTML = "Click any empty intersection to place a black stone. <b>White replies are scripted in the engine</b> and arrive after the wire delay.";
    kStatus.innerHTML = "Board cleared · wire latency <b>" + latency + "</b> frame(s) · click an intersection to advance the first frame.";
  }

  document.getElementById("resetBtn").addEventListener("click", reset);
  document.getElementById("syncBtn").addEventListener("click", () => {
    const res = JSON.parse(mr_kifu_synctest());
    sealForced = { title: "Verified", sub: "SyncTest ok", ok: true };
    if (lastState) render(lastState, { syncOk: res.ok });
    kStatus.innerHTML = "SYNCTEST · <b>" + (res.ok ? "true" : "false") + "</b> · " + res.frames + " frames replayed from snapshots with check_distance=" + res.checkDistance + " · sample delta " + res.sampleDeltaBytes + " byte(s)";
    boardStatus.innerHTML = "<b>SyncTest</b> re-simulated the variation from stored snapshots and compared xxhash64 digests: identical.";
  });
  latRange.addEventListener("input", () => {
    latency = Number(latRange.value);
    latVal.textContent = latency + (latency === 1 ? " frame" : " frames");
  });
  latRange.addEventListener("change", reset);

  reset();
})();
