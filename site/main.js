// NotchDeck launch page. The notch at the top of the window is a working model of the app's: the section you've
// scrolled to decides what it shows, and hovering or clicking takes it over.
"use strict";

const REPO = "RonakShishangia/NotchDeck";
const root = document.documentElement;
const $ = (selector, within = document) => within.querySelector(selector);
const $$ = (selector, within = document) => [...within.querySelectorAll(selector)];
const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

// ── The notch ──
const notch = $(".notch");
const trigger = $(".trigger");
const deck = $(".deck");
const tabs = $$('[role="tab"]', notch);
const scenes = $$(".scene");
let scene = null;
let held = null; // the panel a visitor opened; the scene decides while this is null
let meltTimer = 0;
let leaveTimer = 0;
let sayTimer = 0;
let flash = null; // a pop-up that covers everything else for a moment
let flashTimer = 0;
let isPopUpDismissed = false; // closed with its own button: gone until the next part of the day

function show({ panel = null, activity = null, peek = null }) {
  const mode = panel ? "open" : peek ? "peek" : "closed";
  if (notch.dataset.mode !== mode && !reduceMotion.matches) {
    notch.classList.add("melting");
    clearTimeout(meltTimer);
    meltTimer = setTimeout(() => notch.classList.remove("melting"), 640);
  }
  notch.dataset.mode = mode;
  if (activity) notch.dataset.activity = activity;
  else delete notch.dataset.activity;
  $$(".ears > div").forEach((ear) => ear.classList.toggle("on", ear.dataset.activity === activity));
  $$(".peek").forEach((item) => {
    item.classList.toggle("on", mode === "peek" && item.dataset.peek === peek);
  });
  $$(".banner").forEach((item) => (item.hidden = !panel || panel === "reply" || item.dataset.banner !== peek));
  tabs.at(-1).hidden = scene.dataset.open !== "prompter"; // Desk: in the app it's there while one of its tools is on
  if (panel) {
    $$(".panel").forEach((item) => item.classList.toggle("on", item.dataset.panel === panel));
    tabs.forEach((tab) => {
      const selected = tab.dataset.tab === panel;
      tab.setAttribute("aria-selected", String(selected));
      tab.tabIndex = selected || (!tabs.some((item) => item.dataset.tab === panel) && tab === tabs[0]) ? 0 : -1;
    });
  }
  $$("[data-goto]").forEach((item) => item.setAttribute("aria-current", String(item.dataset.goto === panel)));
  deck.inert = !panel;
  trigger.setAttribute("aria-expanded", String(Boolean(panel)));
  trigger.firstElementChild.textContent = panel ? "Close the notch" : "Open the notch";
}

function update() {
  const { open, activity } = scene.dataset;
  const peek = isPopUpDismissed ? null : scene.dataset.peek;
  if (flash) show({ activity, peek: flash });
  else if (held === "closed") show({ activity });
  else show({ panel: held ?? open, activity, peek });
  drawAtmosphere();
  runPrompter();
}

function hold(panel) {
  held = panel;
  flash = null;
  update();
}

function say(text) {
  const status = $(".say");
  status.textContent = text;
  status.classList.add("on");
  clearTimeout(sayTimer);
  sayTimer = setTimeout(() => status.classList.remove("on"), 3200);
}

const isMouse = (event) => event.pointerType === "mouse" || event.pointerType === "pen";
let hoverOpened = 0;
let dismissed = false; // clicked shut: stay shut until the pointer leaves
// Only a real move opens it, not the notch changing size under a resting pointer.
trigger.addEventListener("pointermove", (event) => {
  if (!isMouse(event) || dismissed || notch.dataset.mode === "open" || (!event.movementX && !event.movementY)) return;
  hoverOpened = performance.now();
  hold("home");
});
trigger.addEventListener("click", () => {
  if (performance.now() - hoverOpened < 900) return; // the click that follows the hover that opened it
  dismissed = notch.dataset.mode === "open";
  hold(dismissed ? "closed" : (scene.dataset.open ?? "home"));
});
notch.addEventListener("pointerenter", () => clearTimeout(leaveTimer));
notch.addEventListener("pointerleave", (event) => {
  dismissed = false;
  if (!isMouse(event) || !held || held === "closed" || scene.id === "tabs") return;
  if (document.activeElement?.matches(".p-reply input")) return; // still typing
  leaveTimer = setTimeout(() => hold(null), 260);
});
document.addEventListener("keydown", (event) => {
  if (event.key !== "Escape" || notch.dataset.mode !== "open") return;
  if (notch.contains(document.activeElement)) trigger.focus();
  hold("closed");
});

for (const tab of tabs) {
  tab.addEventListener("click", () => hold(tab.dataset.tab));
  tab.addEventListener("keydown", (event) => {
    const shown = tabs.filter((item) => !item.hidden);
    const index = shown.indexOf(tab);
    const target = { ArrowRight: index + 1, ArrowLeft: index - 1, Home: 0, End: shown.length - 1 }[event.key];
    if (target === undefined) return;
    event.preventDefault();
    const next = shown[(target + shown.length) % shown.length];
    hold(next.dataset.tab);
    next.focus();
  });
}
$$("[data-goto]").forEach((item) => item.addEventListener("click", () => hold(item.dataset.goto)));

// ── Things to press inside it ──
$$("[data-hold]").forEach((item) =>
  item.addEventListener("click", () => {
    hold(item.dataset.hold);
    $(`[data-panel="${item.dataset.hold}"] input`)?.focus({ preventScroll: true });
  }),
);
$$("[data-dismiss]").forEach((item) =>
  item.addEventListener("click", () => {
    isPopUpDismissed = true;
    trigger.focus({ preventScroll: true });
    update();
  }),
);
$(".p-reply").addEventListener("submit", (event) => {
  event.preventDefault();
  document.activeElement.blur();
  hold(null);
  say("In the app, Messages sends it. Nothing left this page.");
});
$$("[data-say]").forEach((item) => item.addEventListener("click", () => say(item.dataset.say)));
$$("[data-answer]").forEach((item) => item.addEventListener("click", () => say(item.dataset.answer)));
$$("[data-convert]").forEach((item) =>
  item.addEventListener("click", () => {
    $("[data-file]").textContent = `harbour.${item.dataset.convert}`;
    say("Converted. The original stays where it was.");
  }),
);
$$(".toggles button").forEach((item) =>
  item.addEventListener("click", () => item.setAttribute("aria-pressed", String(item.getAttribute("aria-pressed") !== "true"))),
);
const share = $("[data-share]");
share.addEventListener("click", () => {
  const hidden = share.getAttribute("aria-checked") !== "true";
  share.setAttribute("aria-checked", String(hidden));
  share.parentElement.dataset.hidden = String(hidden);
});
const play = $("[data-play]");
notch.classList.add("playing");
play.addEventListener("click", () => {
  const playing = notch.classList.toggle("playing");
  play.setAttribute("aria-label", playing ? "Pause" : "Play");
  $("use", play).setAttribute("href", playing ? "#i-pause" : "#i-play");
});

const lyrics = ["Leave the harbour lights on", "I'm coming in on the low tide", "Salt on the radio, home on my mind", "Keep a window open for the tide"];
// ── A download: it counts up beside the camera, then a pop-up says it's there ──
const downloadScene = $("#download");
let downloadTimer = 0;
function startDownload() {
  let percent = 0;
  clearInterval(downloadTimer);
  downloadScene.dataset.activity = "download";
  delete downloadScene.dataset.peek;
  $("[data-percent]").textContent = "0%";
  downloadTimer = setInterval(() => {
    percent = Math.min(100, percent + 1 + Math.floor(Math.random() * 3));
    $("[data-percent]").textContent = `${percent}%`;
    if (percent < 100) return;
    clearInterval(downloadTimer);
    delete downloadScene.dataset.activity;
    downloadScene.dataset.peek = "downloaded";
    if (scene === downloadScene) update();
  }, 90);
}
$("[data-again]").addEventListener("click", () => {
  startDownload();
  hold(null);
});

// ── A pocket: shake the file and a small window opens to hold it ──
const pocketing = $(".pocketing");
let shakeTimer = 0;
let hasShaken = false;
function shake() {
  hasShaken = true;
  clearTimeout(shakeTimer);
  if (reduceMotion.matches) return void (pocketing.dataset.state = "held");
  pocketing.dataset.state = "loose";
  void pocketing.offsetWidth; // so the shake starts over
  pocketing.dataset.state = "shaking";
  shakeTimer = setTimeout(() => (pocketing.dataset.state = "held"), 950);
}
function shakeOnce() {
  if (!hasShaken) shakeTimer = setTimeout(shake, reduceMotion.matches ? 0 : 900);
}
$("[data-shake]").addEventListener("click", shake);

// ── Volume and brightness: the pop-up stays for a moment after the last change ──
$$("[data-level]").forEach((slider) =>
  slider.addEventListener("input", () => {
    const { level } = slider.dataset;
    notch.style.setProperty("--level", `${slider.value}%`);
    held = null;
    flash = level;
    update();
    clearTimeout(flashTimer);
    flashTimer = setTimeout(() => {
      if (flash !== level) return;
      flash = null;
      update();
    }, 1600);
  }),
);

// ── Every display: the one you point at opens ──
const displays = $$(".display");
displays.forEach((display) => {
  const open = () => displays.forEach((other) => other.setAttribute("aria-pressed", String(other === display)));
  display.addEventListener("pointerenter", open);
  display.addEventListener("click", open);
});

// ── Party Mode ──
const party = $(".party");
$("[data-party]").addEventListener("click", () => party.showModal());
party.addEventListener("click", () => party.close());

// ── The Desk's tools ──
let tool = "teleprompter";
function pick(name) {
  tool = name;
  $$("[data-tool]").forEach((item) => {
    item.setAttribute("aria-pressed", String(item.dataset.tool === name));
    item.classList.toggle("on", item.dataset.tool === name);
  });
  $$("[data-pane]").forEach((pane) => (pane.hidden = pane.dataset.pane !== name));
}
$$("[data-tool]").forEach((item) =>
  item.addEventListener("click", () => {
    pick(item.dataset.tool);
    runPrompter();
  }),
);
$$(".checks button").forEach((item) =>
  item.addEventListener("click", () => item.setAttribute("aria-pressed", String(item.getAttribute("aria-pressed") !== "true"))),
);
pick(tool);

// ── The teleprompter: the script moves on as if each word had just been said ──
const script = $("[data-script]");
script.innerHTML = script.textContent.split(" ").map((word) => `<span>${word}</span>`).join(" ");
const words = $$("span", script);
const mic = $("[data-mic]");
let said = 0;
let isListening = !reduceMotion.matches;
let prompterTimer = 0;
function runPrompter() {
  mic.setAttribute("aria-pressed", String(isListening));
  const isOn = isListening && tool === "teleprompter" && notch.dataset.mode === "open" && $(".p-prompter").classList.contains("on");
  if (!isOn) {
    clearInterval(prompterTimer);
    prompterTimer = 0;
  } else if (!prompterTimer) {
    prompterTimer = setInterval(sayWord, 340);
  }
}
function sayWord() {
  if (document.hidden) return;
  said = said > words.length + 6 ? 0 : said + 1; // a breath at the end, then from the top
  const current = words[Math.min(said, words.length - 1)];
  script.style.transform = `translateY(${-Math.max(0, current.offsetTop - current.offsetHeight * 0.9)}px)`;
}
mic.addEventListener("click", () => {
  isListening = !isListening;
  runPrompter();
});

// ── Looks: the same scenes the app draws, with the same numbers ──
const canvas = $(".atmosphere canvas");
const ink = canvas.getContext("2d");
let chosen = null; // nothing picked yet: aurora, and only in its own part of the day
let frame = 0;
let drawnAt = 0;
const atmosphere = () => chosen ?? (scene?.id === "looks" ? "aurora" : "none");
const random = (index, salt) => {
  const value = Math.sin(index * 12.9898 + salt * 78.233) * 43758.5453;
  return value - Math.floor(value);
};
const wrapped = (value) => value - Math.floor(value);
const painters = {
  rain(width, height, time) {
    for (let index = 0; index < 70; index++) {
      const near = random(index, 1);
      const x = random(index, 2) * width;
      const y = wrapped(random(index, 3) + time * (0.7 + near * 0.7)) * (height + 40) - 20;
      ink.strokeStyle = `rgba(178, 217, 255, ${0.16 + near * 0.26})`;
      ink.beginPath();
      ink.moveTo(x, y);
      ink.lineTo(x - 1.5, y + 8 + near * 9);
      ink.stroke();
    }
  },
  snow(width, height, time) {
    for (let index = 0; index < 60; index++) {
      const near = random(index, 1);
      const x = random(index, 2) * width + Math.sin(time * (0.4 + near * 0.5) + index) * 9;
      const y = wrapped(random(index, 3) + time * (0.03 + near * 0.05)) * (height + 10) - 5;
      ink.fillStyle = `rgba(255, 255, 255, ${0.25 + near * 0.35})`;
      ink.beginPath();
      ink.arc(x, y, 0.8 + near * 1.7, 0, 7);
      ink.fill();
    }
  },
  fireflies(width, height, time) {
    for (let index = 0; index < 22; index++) {
      const pace = 0.12 + random(index, 1) * 0.16;
      const x = (0.5 + 0.48 * Math.sin(time * pace + random(index, 2) * 6.28) * Math.cos(time * pace * 0.6 + index)) * width;
      const y = (0.6 + 0.36 * Math.sin(time * pace * 1.3 + random(index, 3) * 6.28)) * height;
      const light = Math.max(0, Math.sin(time * 0.7 + random(index, 4) * 6.28)) ** 2;
      const glow = ink.createRadialGradient(x, y, 0, x, y, 9);
      glow.addColorStop(0, `rgba(255, 230, 128, ${0.8 * light})`);
      glow.addColorStop(1, "rgba(255, 230, 128, 0)");
      ink.fillStyle = glow;
      ink.fillRect(x - 9, y - 9, 18, 18);
    }
  },
  aurora(width, height, time) {
    ["64, 242, 166", "77, 153, 255", "179, 102, 255"].forEach((color, index) => {
      const phase = index * 2.1;
      const edge = (along, offset) => {
        const wave = Math.sin(along * 5 + time * 0.25 + phase) * 0.12 + Math.sin(along * 9 - time * 0.17 + phase) * 0.05;
        ink.lineTo(along * width, (0.42 + index * 0.13 + wave + offset) * height);
      };
      ink.fillStyle = `rgba(${color}, .42)`;
      ink.beginPath();
      for (let step = 0; step <= 24; step++) edge(step / 24, 0);
      for (let step = 24; step >= 0; step--) edge(step / 24, 0.2);
      ink.fill();
    });
  },
};

function drawAtmosphere() {
  const kind = atmosphere();
  canvas.dataset.kind = kind;
  $$("[data-atmosphere]").forEach((item) => item.setAttribute("aria-pressed", String(item.dataset.atmosphere === kind)));
  cancelAnimationFrame(frame);
  if (kind !== "none" && notch.dataset.mode === "open") frame = requestAnimationFrame(paint);
}
function paint(now) {
  const isStill = reduceMotion.matches;
  if (!isStill) frame = requestAnimationFrame(paint);
  if (!isStill && now - drawnAt < 40) return;
  drawnAt = now;
  const unit = parseFloat(getComputedStyle(notch).fontSize) / 10; // one of the app's points
  const sharp = Math.min(2, devicePixelRatio);
  const [width, height] = [canvas.clientWidth, canvas.clientHeight];
  if (canvas.width !== Math.round(width * sharp)) canvas.width = Math.round(width * sharp);
  if (canvas.height !== Math.round(height * sharp)) canvas.height = Math.round(height * sharp);
  ink.setTransform(sharp * unit, 0, 0, sharp * unit, 0, 0);
  ink.clearRect(0, 0, width / unit, height / unit);
  painters[canvas.dataset.kind]?.(width / unit, height / unit, isStill ? 12 : now / 1000);
}
$$("[data-atmosphere]").forEach((item) =>
  item.addEventListener("click", () => {
    chosen = item.dataset.atmosphere;
    hold(null);
  }),
);
const accents = $$("[data-accent]");
accents.forEach((item, index) => {
  item.setAttribute("aria-pressed", String(index === 0));
  item.addEventListener("click", () => {
    notch.style.setProperty("--amber", item.dataset.accent);
    accents.forEach((other) => other.setAttribute("aria-pressed", String(other === item)));
  });
});
$("[data-glow]").addEventListener("click", ({ currentTarget }) => {
  notch.dataset.glow = String(currentTarget.getAttribute("aria-pressed") !== "true");
  currentTarget.setAttribute("aria-pressed", notch.dataset.glow);
});

const minutesAndSeconds = (seconds) => `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
let left = 24 * 60 + 59;
let untilMeeting = 4 * 60 + 59;
setInterval(() => {
  if (document.hidden) return;
  if (left % 4 === 0 && !reduceMotion.matches) $("[data-lyric]").textContent = lyrics[(left / 4) % lyrics.length];
  left = left > 0 ? left - 1 : 25 * 60;
  $$("[data-countdown]").forEach((item) => (item.textContent = minutesAndSeconds(left)));
  untilMeeting = Math.max(0, untilMeeting - 1);
  $("[data-until]").textContent = minutesAndSeconds(untilMeeting);
}, 1000);

// ── The day ──
const themeColor = { morning: "#a9d3f0", forenoon: "#6db4ea", noon: "#55a6e6", afternoon: "#7fbce0", golden: "#f1bf6a", sunset: "#ee8160", night: "#0f1445", late: "#0f1445" };

function onScroll() {
  const line = window.innerHeight * 0.55;
  const current = scenes.findLast((item) => item.getBoundingClientRect().top <= line) ?? scenes[0];
  if (current !== scene) {
    scene = current;
    held = null;
    flash = null;
    isPopUpDismissed = false;
    untilMeeting = 4 * 60 + 59;
    $(".say").classList.remove("on");
    root.dataset.time = scene.dataset.time;
    $$(".clock").forEach((item) => (item.textContent = scene.dataset.clock));
    $('meta[name="theme-color"]').content = themeColor[scene.dataset.time];
    if (scene.id === "download") startDownload();
    if (scene.id === "shelf") shakeOnce();
    update();
  }
  // Text fades before it slides under the notch.
  const edge = notch.dataset.mode === "closed" ? 32 : notch.offsetHeight;
  for (const item of $$(".scene:not(.plain) .copy > :not(.words), .words > *")) {
    const { top, bottom } = item.getBoundingClientRect();
    if (bottom < -200 || top > window.innerHeight) continue;
    item.style.opacity = top > edge + 40 ? "" : String(Math.max(0, (top - edge + 10) / 50));
  }
}
let queued = false;
function queue() {
  if (queued) return;
  queued = true;
  requestAnimationFrame(() => {
    queued = false;
    onScroll();
  });
}
addEventListener("scroll", queue, { passive: true });
addEventListener("resize", queue);
notch.addEventListener("transitionend", queue);

// The one unprompted moment: the notch pours open shortly after the page appears.
scene = scenes[0];
held = "closed";
update();
onScroll();
if (scene === scenes[0]) setTimeout(() => scene === scenes[0] && held === "closed" && hold(null), reduceMotion.matches ? 0 : 600);

// Links on the page glide; a link straight to a section jumps there.
addEventListener("load", () => setTimeout(() => root.classList.add("loaded"), 300), { once: true });

// ── Download buttons ──
// The release list (not /releases/latest) answers 200 with an empty list before the first release.
// A full release wins; before there is one, the newest preview is offered with how to open it.
const dmgOf = (release) => release?.assets?.find((asset) => asset.name.endsWith(".dmg"));
fetch(`https://api.github.com/repos/${REPO}/releases?per_page=20`, { headers: { Accept: "application/vnd.github+json" } })
  .then((response) => (response.ok ? response.json() : []))
  .then((releases) => {
    const published = releases.filter((candidate) => !candidate.draft && dmgOf(candidate));
    const release = published.find((candidate) => !candidate.prerelease) ?? published[0];
    const dmg = dmgOf(release);
    if (!dmg) return;
    $$("[data-download], [data-download-href]").forEach((link) => (link.href = dmg.browser_download_url));
    if (!release.prerelease) return;
    $$("[data-download]").forEach((link) => (link.textContent = "Download the preview"));
    $$("[data-download-note]").forEach((note) => {
      note.textContent = `Free for macOS 14 and later on Apple silicon. Version ${release.tag_name.replace(/^v/, "")} isn't notarized yet, so the first time, allow it in System Settings, Privacy & Security.`;
    });
  })
  .catch(() => {});
