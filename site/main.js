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
  const { open, activity, peek } = scene.dataset;
  if (held === "closed") show({ activity });
  else show({ panel: held ?? open, activity, peek });
}

function hold(panel) {
  held = panel;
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
    const index = tabs.indexOf(tab);
    const target = { ArrowRight: index + 1, ArrowLeft: index - 1, Home: 0, End: tabs.length - 1 }[event.key];
    if (target === undefined) return;
    event.preventDefault();
    const next = tabs[(target + tabs.length) % tabs.length];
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
let left = 24 * 60 + 59;
setInterval(() => {
  if (document.hidden) return;
  if (left % 4 === 0 && !reduceMotion.matches) $("[data-lyric]").textContent = lyrics[(left / 4) % lyrics.length];
  left = left > 0 ? left - 1 : 25 * 60;
  const text = `${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}`;
  $$("[data-countdown]").forEach((item) => (item.textContent = text));
}, 1000);

// ── The day ──
const themeColor = { morning: "#a9d3f0", forenoon: "#6db4ea", noon: "#55a6e6", afternoon: "#7fbce0", golden: "#f1bf6a", sunset: "#ee8160", night: "#0f1445", late: "#0f1445" };

function onScroll() {
  const line = window.innerHeight * 0.55;
  const current = scenes.findLast((item) => item.getBoundingClientRect().top <= line) ?? scenes[0];
  if (current !== scene) {
    scene = current;
    held = null;
    $(".say").classList.remove("on");
    root.dataset.time = scene.dataset.time;
    $$(".clock").forEach((item) => (item.textContent = scene.dataset.clock));
    $('meta[name="theme-color"]').content = themeColor[scene.dataset.time];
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
