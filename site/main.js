// NotchDeck launch page: the hero notch melts open like the app, the tab bar swaps screenshots,
// and the download buttons point at the latest GitHub release once there is one.
"use strict";

document.documentElement.classList.remove("no-js");

const REPO = "RonakShishangia/NotchDeck";

// ── The melt ─────────────────────────────────────────────────────────────────────────────────
// Positions are shares of the app's 1760 × 600 px render: the closed notch, and the open panel.
const NOTCH = { left: 39.148, width: 21.705, height: 10.667 };
const PANEL = { left: 12.955, width: 74.09, height: 84.667 };

const deck = document.querySelector(".deck");
const button = deck.querySelector(".notch");
const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
let animations = [];
let isOpen = false;
let openedByHoverAt = 0;
let closeTimer = 0;

function rect(box) {
  return { left: `${box.left}%`, width: `${box.width}%`, height: `${box.height}%` };
}

function inset(box, radius) {
  const side = box.left;
  const bottom = 100 - box.height;
  return `inset(0% ${side}% ${bottom}% ${side}% round 0 0 ${radius}px ${radius}px)`;
}

function buildMelt() {
  animations.forEach((animation) => animation.cancel());
  const width = deck.getBoundingClientRect().width;
  const closedRadius = (width * 20) / 1760;
  const openRadius = (width * 50) / 1760;
  document.querySelector("#goo feGaussianBlur").setAttribute("stdDeviation", Math.max(3, width * 0.006).toFixed(1));

  const timing = { duration: 1000, fill: "both", easing: "linear" };
  const flood = "cubic-bezier(.32,.72,.25,1)";
  const drop = (left, start) => [
    { offset: 0, top: "4%", left, transform: "scale(.2)" },
    { offset: start, top: "8%", left, transform: "scale(.3)" },
    { offset: Math.min(start + 0.25, 0.7), top: "82%", left, transform: "scale(1)", easing: "ease-in" },
    { offset: Math.min(start + 0.4, 0.88), top: "90%", left, transform: "scale(.4)" },
    { offset: 1, top: "84%", left, transform: "scale(0)" },
  ];

  animations = [
    deck.querySelector(".slab").animate(
      [
        { offset: 0, ...rect(NOTCH), borderRadius: `0 0 ${closedRadius}px ${closedRadius}px` },
        { offset: 0.16, left: "38.4%", width: "23.2%", height: "13%", easing: flood },
        { offset: 0.52, left: "15.5%", width: "69%", height: "72%", easing: flood },
        { offset: 0.74, ...rect({ ...PANEL, height: 87.5 }), borderRadius: `0 0 ${openRadius}px ${openRadius}px` },
        { offset: 0.88, ...rect(PANEL) },
        { offset: 1, ...rect(PANEL), borderRadius: `0 0 ${openRadius}px ${openRadius}px` },
      ],
      timing,
    ),
    deck.querySelector(".heat").animate(
      [{ opacity: 0 }, { offset: 0.14, opacity: 0.95 }, { offset: 0.5, opacity: 0.85 }, { offset: 0.82, opacity: 0 }, { opacity: 0 }],
      timing,
    ),
    deck.querySelector(".d1").animate(
      [
        { offset: 0, top: "4%", transform: "scale(.2)" },
        { offset: 0.16, top: "15%", transform: "scale(1.15)", easing: "ease-in" },
        { offset: 0.32, top: "27%", transform: "scale(.9)" },
        { offset: 0.6, top: "80%", transform: "scale(.6)" },
        { offset: 1, top: "84%", transform: "scale(0)" },
      ],
      timing,
    ),
    deck.querySelector(".d2").animate(drop("27%", 0.3), timing),
    deck.querySelector(".d3").animate(drop("69%", 0.36), timing),
    deck.querySelector(".glow").animate(
      [{ opacity: 0 }, { offset: 0.3, opacity: 1 }, { offset: 0.62, opacity: 0.55 }, { offset: 0.92, opacity: 0 }, { opacity: 0 }],
      timing,
    ),
    deck.querySelector(".goo").animate(
      [{ opacity: 1 }, { offset: 0.58, opacity: 1 }, { offset: 0.96, opacity: 0, easing: "ease-out" }, { opacity: 0 }],
      timing,
    ),
    deck.querySelector(".shot").animate(
      [
        { offset: 0, clipPath: inset(NOTCH, closedRadius), opacity: 0 },
        { offset: 0.4, clipPath: inset({ left: 18, width: 64, height: 60 }, openRadius), opacity: 0, easing: flood },
        { offset: 0.66, clipPath: inset(PANEL, openRadius), opacity: 1 },
        { offset: 1, clipPath: inset(PANEL, openRadius), opacity: 1 },
      ],
      timing,
    ),
  ];
  animations.forEach((animation) => {
    animation.pause();
    animation.currentTime = isOpen ? 1000 : 0;
  });
}

function setOpen(open, { viaHover = false } = {}) {
  clearTimeout(closeTimer);
  if (open === isOpen) return;
  isOpen = open;
  if (open && viaHover) openedByHoverAt = performance.now();
  deck.dataset.open = String(open);
  button.setAttribute("aria-expanded", String(open));
  button.setAttribute("aria-label", open ? "Close the notch" : "Open the notch");
  if (reduceMotion.matches) return; // CSS fades instead

  // Like the app: reversing mid-melt plays backwards from where it is.
  deck.classList.add("is-melting");
  for (const animation of animations) {
    animation.updatePlaybackRate(open ? 1 : -1.15);
    animation.play();
  }
  Promise.all(animations.map((animation) => animation.finished))
    .then(() => deck.classList.remove("is-melting"))
    .catch(() => {});
}

function setUp() {
  deck.classList.toggle("reduced", reduceMotion.matches);
  if (reduceMotion.matches) {
    animations.forEach((animation) => animation.cancel());
    animations = [];
  } else {
    buildMelt();
  }
}

setUp();
reduceMotion.addEventListener("change", setUp);
new ResizeObserver(() => {
  if (!reduceMotion.matches && !deck.classList.contains("is-melting")) buildMelt();
}).observe(deck);

const isMouse = (event) => event.pointerType === "mouse" || event.pointerType === "pen";

button.addEventListener("pointerenter", (event) => {
  if (isMouse(event)) setOpen(true, { viaHover: true });
});
button.addEventListener("click", () => {
  // A click right after the hover that opened it shouldn't snap it shut.
  if (isOpen && performance.now() - openedByHoverAt < 900) return;
  setOpen(!isOpen);
});
for (const zone of [deck.querySelector(".panel-zone"), button]) {
  zone.addEventListener("pointerleave", (event) => {
    if (!isMouse(event) || !isOpen) return;
    clearTimeout(closeTimer);
    closeTimer = setTimeout(() => {
      if (!deck.querySelector(".panel-zone:hover, .notch:hover")) setOpen(false);
    }, 220);
  });
  zone.addEventListener("pointerenter", () => clearTimeout(closeTimer));
}
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape" && isOpen) setOpen(false);
});

// The one unprompted moment: melt open shortly after the page appears.
window.addEventListener("load", () => setTimeout(() => setOpen(true), 650), { once: true });

// ── Tabs ─────────────────────────────────────────────────────────────────────────────────────
const tabs = [...document.querySelectorAll('[role="tab"]')];
const panel = document.getElementById("tabpanel");
const tabShot = panel.querySelector(".tabshot");

function select(tab, focus) {
  for (const other of tabs) {
    const selected = other === tab;
    other.setAttribute("aria-selected", String(selected));
    other.tabIndex = selected ? 0 : -1;
  }
  panel.setAttribute("aria-labelledby", tab.id);
  panel.querySelector(".tabtitle").textContent = tab.dataset.title;
  panel.querySelector(".tabtext").textContent = tab.dataset.text;
  const src = `assets/${tab.dataset.shot}.jpg`;
  if (!tabShot.src.endsWith(src)) {
    tabShot.classList.add("is-swapping");
    const next = new Image();
    next.src = src;
    next.decode().catch(() => {}).finally(() => {
      tabShot.src = src;
      tabShot.alt = `The ${tab.dataset.title} tab.`;
      tabShot.classList.remove("is-swapping");
    });
  }
  if (focus) tab.focus();
}

for (const tab of tabs) {
  tab.addEventListener("click", () => select(tab, false));
  tab.addEventListener("keydown", (event) => {
    const index = tabs.indexOf(tab);
    const moves = { ArrowRight: index + 1, ArrowLeft: index - 1, Home: 0, End: tabs.length - 1 };
    if (!(event.key in moves)) return;
    event.preventDefault();
    select(tabs[(moves[event.key] + tabs.length) % tabs.length], true);
  });
}

// ── Notch navigation ─────────────────────────────────────────────────────────────────────────
// The section links hang from the top of the window like a closed notch once the hero's notch has
// scrolled out of view.
new IntersectionObserver(([entry]) => {
  document.documentElement.classList.toggle("past-hero", !entry.isIntersecting);
}).observe(deck);

// ── Download buttons ─────────────────────────────────────────────────────────────────────────
// The release list (not /releases/latest) answers 200 with an empty list before the first release.
// A full release wins; before there is one, the newest preview is offered with how to open it.
const dmgOf = (release) => release?.assets?.find((asset) => asset.name.endsWith(".dmg"));
fetch(`https://api.github.com/repos/${REPO}/releases?per_page=20`, { headers: { Accept: "application/vnd.github+json" } })
  .then((response) => (response.ok ? response.json() : []))
  .then((releases) => {
    const published = releases.filter((candidate) => !candidate.draft && dmgOf(candidate));
    const release = published.find((candidate) => !candidate.prerelease) ?? published[0];
    const dmg = dmgOf(release);
    const links = document.querySelectorAll("[data-download]");
    const shortLinks = document.querySelectorAll("[data-download-href]"); // keep their short label
    const notes = document.querySelectorAll("[data-download-note]");
    if (dmg) {
      const version = release.tag_name.replace(/^v/, "");
      links.forEach((link) => {
        link.href = dmg.browser_download_url;
        link.textContent = release.prerelease ? `Download preview ${version}` : `Download NotchDeck ${version}`;
      });
      shortLinks.forEach((link) => {
        link.href = dmg.browser_download_url;
      });
      if (release.prerelease) {
        notes.forEach((note) => {
          note.textContent =
            "Free for macOS 14 and later on Apple silicon. This preview isn't notarized yet: the first time you open it, " +
            "go to System Settings, Privacy & Security, and click Open Anyway.";
        });
      }
      return;
    }
    links.forEach((link) => {
      link.href = `https://github.com/${REPO}`;
      link.textContent = "Get the source on GitHub";
    });
    notes.forEach((note) => {
      note.textContent = "The first signed download is on its way. Until then you can build NotchDeck from source with make install.";
    });
  })
  .catch(() => {});
