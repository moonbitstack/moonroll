/* moonroll — shared site behaviour: theme (system/light/dark/scheduled + IANA tz),
   first-visit language detection, custom scrollbar state, selection guards and
   the rare 5% escapement-page easter egg. No dependencies. */
(function () {
  "use strict";
  var STORE = { theme: "moonroll.theme", tz: "moonroll.tz", lang: "moonroll.lang", egg: "moonroll.egg" };
  var root = document.documentElement;

  function read(key) {
    try { return sessionStorage.getItem(key); } catch (e) { return null; }
  }
  function write(key, value) {
    try { sessionStorage.setItem(key, value); } catch (e) { /* private mode */ }
  }
  function navType() {
    try {
      var entries = performance.getEntriesByType("navigation");
      return entries && entries.length ? entries[0].type : "navigate";
    } catch (e) { return "navigate"; }
  }

  /* ------------------------------------------------------------ scroll state */
  function markTop() { root.classList.toggle("at-top", window.scrollY === 0); }
  window.addEventListener("scroll", markTop, { passive: true });
  markTop();

  /* --------------------------------------------------------------- theme */
  var media = window.matchMedia ? window.matchMedia("(prefers-color-scheme: dark)") : null;
  var tzSelect = document.getElementById("tzSelect");
  var tzInputs = document.querySelectorAll('input[name="theme-mode"]');
  var themeBtn = document.getElementById("themeBtn");
  var themeMenu = document.getElementById("themeMenu");
  var FALLBACK_TZ = ["UTC", "Asia/Shanghai", "Asia/Tokyo", "Asia/Singapore", "Europe/London", "Europe/Berlin", "America/New_York", "America/Los_Angeles", "Australia/Sydney"];
  var browserTz = "UTC";
  try { browserTz = Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC"; } catch (e) { /* keep UTC */ }
  var zone = read(STORE.tz) || browserTz;

  function zoneList() {
    try {
      if (Intl.supportedValuesOf) {
        var list = Intl.supportedValuesOf("timeZone");
        if (list && list.length) return list;
      }
    } catch (e) { /* fall through */ }
    return FALLBACK_TZ;
  }
  function fillZones() {
    if (!tzSelect) return;
    var list = zoneList();
    if (list.indexOf(zone) === -1) list = [zone].concat(list);
    var frag = document.createDocumentFragment();
    for (var i = 0; i < list.length; i++) {
      var opt = document.createElement("option");
      opt.value = list[i];
      opt.textContent = list[i];
      frag.appendChild(opt);
    }
    tzSelect.innerHTML = "";
    tzSelect.appendChild(frag);
    tzSelect.value = zone;
  }
  function scheduledLight() {
    try {
      var hour = Number(new Intl.DateTimeFormat("en-GB", { timeZone: zone, hour: "2-digit", hourCycle: "h23" }).format(new Date()));
      return !isNaN(hour) && hour >= 7 && hour < 19;
    } catch (e) {
      var h = new Date().getHours();
      return h >= 7 && h < 19;
    }
  }
  function resolveTheme(mode) {
    if (mode === "light") return "light";
    if (mode === "dark") return "dark";
    if (mode === "scheduled") return scheduledLight() ? "light" : "dark";
    return media && !media.matches ? "light" : "dark";
  }
  function currentMode() {
    var checked = null;
    tzInputs.forEach(function (input) { if (input.checked) checked = input.value; });
    return checked || "system";
  }
  function applyTheme(mode, persist) {
    var effective = resolveTheme(mode);
    root.setAttribute("data-theme", effective);
    if (persist) write(STORE.theme, mode);
    if (themeBtn) themeBtn.setAttribute("aria-pressed", String(effective === "dark"));
    document.dispatchEvent(new CustomEvent("moonroll:theme", { detail: { mode: mode, theme: effective } }));
  }
  fillZones();
  var savedMode = navType() === "reload" ? null : read(STORE.theme);
  var initialMode = savedMode && ["system", "light", "dark", "scheduled"].indexOf(savedMode) !== -1 ? savedMode : "system";
  tzInputs.forEach(function (input) {
    input.checked = input.value === initialMode;
    input.addEventListener("change", function () {
      if (input.checked) applyTheme(input.value, true);
    });
  });
  applyTheme(initialMode, false);
  if (media) {
    var mediaHandler = function () { if (currentMode() === "system") applyTheme("system", false); };
    if (media.addEventListener) media.addEventListener("change", mediaHandler);
    else if (media.addListener) media.addListener(mediaHandler);
  }
  setInterval(function () { if (currentMode() === "scheduled") applyTheme("scheduled", false); }, 60000);
  if (tzSelect) {
    tzSelect.addEventListener("change", function () {
      if (tzSelect.value) {
        zone = tzSelect.value;
        write(STORE.tz, zone);
        if (currentMode() === "scheduled") applyTheme("scheduled", false);
        document.dispatchEvent(new CustomEvent("moonroll:tz", { detail: { tz: zone } }));
      }
    });
  }
  if (themeBtn && themeMenu) {
    themeBtn.addEventListener("click", function (ev) {
      ev.stopPropagation();
      var hidden = themeMenu.hasAttribute("hidden");
      if (hidden) themeMenu.removeAttribute("hidden"); else themeMenu.setAttribute("hidden", "");
      themeBtn.setAttribute("aria-expanded", String(hidden));
    });
    document.addEventListener("click", function (ev) {
      if (themeMenu.hasAttribute("hidden")) return;
      if (!themeMenu.contains(ev.target) && ev.target !== themeBtn) {
        themeMenu.setAttribute("hidden", "");
        themeBtn.setAttribute("aria-expanded", "false");
      }
    });
    document.addEventListener("keydown", function (ev) {
      if (ev.key === "Escape") {
        themeMenu.setAttribute("hidden", "");
        themeBtn.setAttribute("aria-expanded", "false");
      }
    });
  }

  /* ------------------------------------------------------------ language */
  var langBtn = document.getElementById("langBtn");
  var detected = "en";
  try {
    var preferred = (navigator.languages && navigator.languages[0]) || navigator.language || "en";
    var low = String(preferred).toLowerCase();
    if (low.indexOf("zh") === 0) detected = "zh";
    else if (low.indexOf("en") === 0) detected = "en";
  } catch (e) { detected = "en"; }
  var storedLang = read(STORE.lang);
  var lang = storedLang === "zh" || storedLang === "en" ? storedLang : detected;
  var tagged = document.querySelectorAll("[data-zh]");
  for (var t = 0; t < tagged.length; t++) {
    if (!tagged[t].hasAttribute("data-en")) tagged[t].setAttribute("data-en", tagged[t].innerHTML);
  }
  function applyLang(next, persist) {
    lang = next === "zh" ? "zh" : "en";
    for (var i = 0; i < tagged.length; i++) {
      var el = tagged[i];
      el.innerHTML = lang === "zh" ? el.getAttribute("data-zh") : el.getAttribute("data-en");
    }
    root.lang = lang === "zh" ? "zh-CN" : "en";
    if (langBtn) {
      langBtn.textContent = lang === "zh" ? "EN" : "中文";
      langBtn.setAttribute("aria-pressed", String(lang === "zh"));
    }
    if (persist) write(STORE.lang, lang);
    document.dispatchEvent(new CustomEvent("moonroll:lang", { detail: { lang: lang } }));
  }
  applyLang(lang, false);
  if (langBtn) {
    langBtn.addEventListener("click", function () {
      applyLang(lang === "zh" ? "en" : "zh", true);
    });
  }

  /* ------------------------------------------- selection and drag guards */
  document.addEventListener("dragstart", function (ev) {
    var target = ev.target;
    if (target && target.closest && target.closest("img, svg, canvas, a")) ev.preventDefault();
  });
  document.addEventListener("keydown", function (ev) {
    if (!(ev.ctrlKey || ev.metaKey) || String(ev.key).toLowerCase() !== "a") return;
    var target = ev.target;
    if (target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.isContentEditable)) return;
    ev.preventDefault();
    var sel = window.getSelection ? window.getSelection() : null;
    if (!sel) return;
    var anchor = sel.anchorNode;
    var pre = anchor && anchor.nodeType === 1 ? (anchor.closest ? anchor.closest("pre") : null)
      : (anchor && anchor.parentElement ? anchor.parentElement.closest("pre") : null);
    if (pre) {
      var range = document.createRange();
      range.selectNodeContents(pre);
      sel.removeAllRanges();
      sel.addRange(range);
    } else {
      sel.removeAllRanges();
    }
  });

  /* --------------------------------------------- 5% escapement easter egg */
  if (document.body && document.body.getAttribute("data-page") === "home") {
    var seen = read(STORE.egg);
    var forcedOut = /[?&]recorder=1/.test(location.search);
    if (!seen && !forcedOut) {
      write(STORE.egg, "seen");
      if (Math.random() < 0.05) {
        location.replace("escapement.html?egg=1");
      }
    }
  }
})();
