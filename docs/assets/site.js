/* Site chrome: theme finish, scrollbars, copy/selection guards, API filter. */
(function () {
  "use strict";

  const root = document.documentElement;
  const THEME_KEY = "moonpgq.theme";
  const TZ_KEY = "moonpgq.tz";
  const MODES = ["system", "light", "dark", "scheduled"];
  const media = window.matchMedia("(prefers-color-scheme: dark)");

  function read(key) {
    try {
      return window.sessionStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  function write(key, value) {
    try {
      window.sessionStorage.setItem(key, value);
    } catch (_) {
      /* Storage can be unavailable in private windows; the page still works. */
    }
  }

  function validZone(zone) {
    try {
      new Intl.DateTimeFormat("en-GB", { timeZone: zone }).format(new Date());
      return true;
    } catch (_) {
      return false;
    }
  }

  let mode = read(THEME_KEY);
  if (!MODES.includes(mode)) mode = "system";
  let zone = read(TZ_KEY);
  if (!zone || !validZone(zone)) {
    try {
      zone = Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
    } catch (_) {
      zone = "UTC";
    }
  }

  function hourInZone(now) {
    try {
      const parts = new Intl.DateTimeFormat("en-GB", {
        timeZone: zone,
        hour: "2-digit",
        hourCycle: "h23",
      }).formatToParts(now);
      const hourPart = parts.find(function (part) { return part.type === "hour"; });
      return hourPart ? parseInt(hourPart.value, 10) : now.getHours();
    } catch (_) {
      return now.getHours();
    }
  }

  function resolveTheme() {
    if (mode === "light" || mode === "dark") return mode;
    if (mode === "scheduled") {
      const hour = hourInZone(new Date());
      return hour >= 7 && hour < 19 ? "light" : "dark";
    }
    return media.matches ? "dark" : "light";
  }

  const modeButtons = Array.from(document.querySelectorAll("[data-theme-option]"));
  const tzForm = document.querySelector("[data-tz-form]");
  const tzInput = document.querySelector("[data-tz-input]");
  const tzStatus = document.querySelector("[data-tz-status]");
  const modeLabel = document.querySelector("[data-theme-label]");
  const modeSwitch = document.querySelector("[data-theme-switch]");
  const modePanel = document.querySelector("[data-theme-panel]");
  const clockNote = document.querySelector("[data-theme-clock]");

  const LABELS = {
    system: "System",
    light: "Light",
    dark: "Dark",
    scheduled: "Scheduled",
  };

  function paintControls() {
    modeButtons.forEach(function (button) {
      const active = button.getAttribute("data-theme-option") === mode;
      button.classList.toggle("is-active", active);
      button.setAttribute("aria-pressed", active ? "true" : "false");
    });
    if (modeLabel) modeLabel.textContent = LABELS[mode];
    if (tzInput) tzInput.value = zone;
    document.querySelectorAll("[data-tz-preset]").forEach(function (button) {
      button.classList.toggle("is-active", button.getAttribute("data-tz-preset") === zone);
    });
    if (clockNote) {
      const now = new Date();
      const hour = hourInZone(now);
      const text = now.toLocaleTimeString("en-GB", {
        timeZone: zone,
        hour: "2-digit",
        minute: "2-digit",
        hourCycle: "h23",
      });
      clockNote.textContent = text + " in " + zone + " · " + (hour >= 7 && hour < 19 ? "daylight hours" : "night hours");
    }
  }

  function applyTheme() {
    const resolved = resolveTheme();
    root.setAttribute("data-theme", resolved);
    root.setAttribute("data-mode", mode);
    root.style.colorScheme = resolved;
    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute("content", resolved === "dark" ? "#071A14" : "#0C4B33");
    paintControls();
  }

  modeButtons.forEach(function (button) {
    button.addEventListener("click", function () {
      const next = button.getAttribute("data-theme-option");
      if (!MODES.includes(next)) return;
      mode = next;
      write(THEME_KEY, mode);
      applyTheme();
    });
  });

  function setZone(next) {
    const clean = String(next || "").trim();
    if (!clean) {
      if (tzStatus) tzStatus.textContent = "Enter an IANA name such as Europe/Berlin.";
      return false;
    }
    if (!validZone(clean)) {
      if (tzStatus) tzStatus.textContent = "Unknown IANA timezone: " + clean;
      return false;
    }
    zone = clean;
    write(TZ_KEY, zone);
    if (tzStatus) tzStatus.textContent = "Timezone set to " + zone + ".";
    applyTheme();
    return true;
  }

  if (tzForm) {
    tzForm.addEventListener("submit", function (event) {
      event.preventDefault();
      setZone(tzInput ? tzInput.value : zone);
    });
  }
  document.querySelectorAll("[data-tz-preset]").forEach(function (button) {
    button.addEventListener("click", function () {
      setZone(button.getAttribute("data-tz-preset"));
    });
  });

  if (modeSwitch && modePanel) {
    const setOpen = function (open) {
      modeSwitch.setAttribute("aria-expanded", open ? "true" : "false");
      modePanel.hidden = !open;
    };
    modeSwitch.addEventListener("click", function (event) {
      event.stopPropagation();
      setOpen(modePanel.hidden);
    });
    document.addEventListener("click", function (event) {
      if (modePanel.hidden) return;
      if (event.target.closest("[data-theme-panel]") || event.target.closest("[data-theme-switch]")) return;
      setOpen(false);
    });
    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && !modePanel.hidden) {
        setOpen(false);
        modeSwitch.focus();
      }
    });
  }

  applyTheme();
  setInterval(applyTheme, 30000);
  if (media.addEventListener) media.addEventListener("change", applyTheme);

  /* Page chrome: scrollbar reveal, reading progress and guide chapter spy. */
  const tocLinks = Array.from(document.querySelectorAll(".side-list a[href^='#']"))
    .map(function (link) {
      return { link: link, section: document.getElementById(link.getAttribute("href").slice(1)) };
    })
    .filter(function (item) { return item.section; });
  let ticking = false;
  function updateScroll() {
    ticking = false;
    const y = window.scrollY;
    root.classList.toggle("at-top", y <= 2);
    const max = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    root.style.setProperty("--read-progress", String(Math.min(1, Math.max(0, y / max))));
    if (tocLinks.length) {
      let current = tocLinks[0];
      for (const item of tocLinks) {
        if (item.section.getBoundingClientRect().top <= 150) current = item;
      }
      tocLinks.forEach(function (item) {
        const active = item === current;
        item.link.classList.toggle("is-current", active);
        if (active) item.link.setAttribute("aria-current", "location");
        else item.link.removeAttribute("aria-current");
      });
    }
  }
  function requestScrollUpdate() {
    if (!ticking) {
      ticking = true;
      window.requestAnimationFrame(updateScroll);
    }
  }
  window.addEventListener("scroll", requestScrollUpdate, { passive: true });
  window.addEventListener("resize", requestScrollUpdate);
  window.addEventListener("load", requestScrollUpdate);
  updateScroll();

  /* Reading guards: non-interactive areas are not selectable, draggable or select-all-able. */
  document.addEventListener("dragstart", function (event) {
    if (event.target && event.target.closest && event.target.closest("img, svg, canvas, a")) {
      event.preventDefault();
    }
  });
  document.addEventListener("keydown", function (event) {
    const isSelectAll = (event.ctrlKey || event.metaKey) && !event.altKey && String(event.key).toLowerCase() === "a";
    if (!isSelectAll) return;
    const target = event.target;
    if (target && target.closest && target.closest("input, textarea, select, [contenteditable='true']")) return;
    const selection = window.getSelection();
    const anchor = selection && selection.anchorNode;
    const anchorElement = anchor && (anchor.nodeType === 1 ? anchor : anchor.parentElement);
    const block = (target && target.closest && target.closest("pre, code")) ||
      (anchorElement && anchorElement.closest && anchorElement.closest("pre, code"));
    if (block) {
      // Inside a code block, Ctrl+A selects only that block.
      event.preventDefault();
      const range = document.createRange();
      range.selectNodeContents(block);
      if (selection) {
        selection.removeAllRanges();
        selection.addRange(range);
      }
      return;
    }
    event.preventDefault();
  });

  /* Code plates: token colouring and indentation guides rendered from the text
     already in the block, so selection, copy and the no-script fallback keep
     working. */
  const TOKEN_RULES = [
    ["com", /^\/\/[^\n]*/],
    ["str", /^(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')/],
    ["kw", /^(?:pub|priv|fn|let|mut|test|if|else|match|for|in|while|return|raise|catch|try|async|struct|enum|trait|impl|type|guard|break|continue|loop|const|extern|true|false)\b/],
    ["mod", /^@[A-Za-z_][A-Za-z0-9_]*/],
    ["attr", /^#[A-Za-z_][A-Za-z0-9_]*/],
    ["typ", /^[A-Z][A-Za-z0-9_]*\b/],
    ["num", /^\d[\d_]*(?:\.\d+)?(?:[UL])?\b/],
    ["fn", /^[a-z_][A-Za-z0-9_]*(?=\s*\()/],
    ["op", /^(?:\|>|->|=>|<>|==|!=|<=|>=|&&|\|\||[=+\-*\/%<>!&|^~]+)/],
  ];

  function escapeCode(value) {
    return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  function highlightMoonBitLine(line) {
    let out = "";
    let rest = line;
    const lead = rest.match(/^[ \t]*/)[0];
    rest = rest.slice(lead.length);
    const guides = Math.floor(lead.length / 2);
    for (let i = 0; i < guides; i += 1) out += '<span class="ind">  </span>';
    if (lead.length % 2 === 1) out += " ";
    while (rest.length) {
      let matched = false;
      for (const [cls, re] of TOKEN_RULES) {
        const hit = rest.match(re);
        if (hit && hit[0].length) {
          out += '<span class="tok-' + cls + '">' + escapeCode(hit[0]) + "</span>";
          rest = rest.slice(hit[0].length);
          matched = true;
          break;
        }
      }
      if (!matched) {
        out += escapeCode(rest[0]);
        rest = rest.slice(1);
      }
    }
    return out;
  }

  document.querySelectorAll('pre[data-lang="mbt"] > code').forEach(function (code) {
    const pre = code.parentElement;
    if (pre.dataset.highlighted === "true") return;
    code.innerHTML = code.textContent.split("\n").map(function (line) {
      return '<span class="code-line">' + highlightMoonBitLine(line) + "</span>";
    }).join("\n");
    pre.dataset.highlighted = "true";
    pre.classList.add("is-highlighted");
  });

  /* Reveal sections gently as they enter the page. */
  const revealables = document.querySelectorAll(".reveal");
  if (revealables.length && "IntersectionObserver" in window && !window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
    revealables.forEach(function (node) { node.classList.add("reveal-ready"); });
    const observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          entry.target.classList.add("is-visible");
          observer.unobserve(entry.target);
        }
      });
    }, { rootMargin: "0px 0px -8% 0px", threshold: 0.08 });
    revealables.forEach(function (node) { observer.observe(node); });
  }

  /* Filter the API reference without reloading. */
  const filter = document.querySelector("[data-api-filter]");
  if (filter) {
    const entries = Array.from(document.querySelectorAll(".api-entry"));
    const packages = Array.from(document.querySelectorAll(".api-package"));
    const update = function () {
      const needle = filter.value.trim().toLowerCase();
      entries.forEach(function (entry) {
        entry.hidden = needle !== "" && !entry.textContent.toLowerCase().includes(needle);
      });
      packages.forEach(function (section) {
        const visible = Array.from(section.querySelectorAll(".api-entry")).some(function (entry) { return !entry.hidden; });
        section.classList.toggle("is-filtered-empty", !visible && needle !== "");
      });
    };
    filter.addEventListener("input", update);
  }
})();
