// SPDX-License-Identifier: MPL-2.0
"use strict";

// Keep the native page slugs in sync with the per-platform screenshot folders.
const byId = id => document.getElementById(id);
const pages = byId("pages");
const devices = [...document.querySelectorAll("#tour [data-device]")];
const screenImage = byId("screen");
const viewer = byId("viewer");
const stories = {
  today: [byId("story").textContent, byId("caption").textContent],
  activity: ["Give every charge a place.", "See holds alongside posted charges. Connect a read-only account, import an Apple Card statement or record a purchase yourself. Review uncertain matches before adding them."],
  "cash-flow": ["See the low point coming.", "Follow the checking balance from payday to the next bill. Adjust the dates or try a transfer to see which change covers a shortfall."],
  "spending-plan": ["Count groceries once.", "Set aside $200 for groceries. When the $186.50 purchase posts, match it to the plan and put the remaining $13.50 back into your budget."],
  household: ["Keep a running tab.", "Set a usual split for each card and override it for individual charges. Record a partial payment or carry the unpaid share forward."],
  "group-ledgers": ["Plan a trip together.", "Budget for a wedding, a trip or a family event. Add estimates, convert currencies and see who owes whom after refunds and repayments."],
  "net-worth": ["See what’s yours.", "Track the cash, investments and home equity you own alongside what you owe. Change a holding’s price and see how the total changes."],
  "savings-goals": ["Put a date on a goal.", "Choose a target and see how much to save each month. Compare pooling your savings with funding each goal separately."],
  "debt-payoff": ["See what an extra payment buys.", "Compare payment amounts across cards and loans. Check how each option changes the payoff date and total interest."],
  "emergency-fund": ["How long would savings last?", "Set aside cash for card balances, account for prepaid bills and see how many months of expenses your liquid reserves could cover."],
  mortgage: ["Look past the next payment.", "Follow principal, interest and equity year by year. Compare homes or see what happens if you pay a little extra each month."],
  retirement: ["What if you retire earlier?", "Change the year you stop working, the amount you contribute or the return you expect. Compare projections in today’s dollars."],
  welcome: ["Start with a sample.", "Try the fictional household, create your own budget, import an encrypted backup or open a statement someone shared with you."],
  "today-dark": ["Check in after dark.", "Choose light or dark mode, or follow the appearance of your device. The allowance and the first checking shortfall stay together."],
};

let device = matchMedia("(max-width: 760px)").matches ? "iphone" : "mac";
function updateTour() {
  const page = pages.selectedOptions[0];
  const file = "screens/" + device + "/" + page.value + ".png";
  const title = page.text + " on " + devices.find(b => b.dataset.device === device).textContent;
  const counter = (pages.selectedIndex + 1) + " of " + pages.length;
  for (const button of devices) button.setAttribute("aria-pressed", button.dataset.device === device);
  document.querySelector(".stage").dataset.device = device;
  byId("enlarge").href = file;
  byId("enlarge").hidden = false;
  byId("image-error").hidden = true;
  screenImage.alt = title + " with sample data";
  if (screenImage.getAttribute("src") !== file) screenImage.src = file;
  [byId("story").textContent, byId("caption").textContent] = stories[page.value];
  byId("position").textContent = counter;
  if (viewer.open) {
    byId("original").href = file;
    byId("zoom").src = file;
    byId("zoom").alt = screenImage.alt;
    byId("zoom-title").textContent = title;
    byId("zoom-position").textContent = counter;
  }
}
function step(delta) {
  pages.selectedIndex = (pages.selectedIndex + delta + pages.length) % pages.length;
  updateTour();
}
pages.addEventListener("change", updateTour);
document.querySelectorAll("[data-device]").forEach(button => {
  button.addEventListener("click", () => {
    device = button.dataset.device;
    if (button.dataset.tour) pages.value = button.dataset.tour;
    updateTour();
  });
});
document.querySelectorAll("[data-step]").forEach(button => {
  button.addEventListener("click", () => step(Number(button.dataset.step)));
});
byId("enlarge").addEventListener("click", e => {
  if (!viewer.showModal || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
  e.preventDefault();
  viewer.showModal();
  updateTour();
});
byId("dismiss").addEventListener("click", () => viewer.close());
viewer.addEventListener("keydown", e => {
  if (e.key === "ArrowLeft") step(-1);
  if (e.key === "ArrowRight") step(1);
});
screenImage.addEventListener("error", () => {
  byId("enlarge").hidden = true;
  byId("image-error").hidden = false;
});
byId("retry").addEventListener("click", () => {
  updateTour();
  screenImage.src = byId("enlarge").href;
});
updateTour();

// Only attach a source after a play request. Always open in HD.
const film = byId("film");
const video = film.querySelector("video");
const qualities = [...film.querySelectorAll("[data-quality]")];
function showQuality(choice, time, play) {
  for (const button of qualities) button.setAttribute("aria-pressed", button === choice);
  byId("film-error").hidden = true;
  video.preload = "metadata";
  video.src = choice.dataset.quality;
  video.onloadedmetadata = () => {
    if (time) video.currentTime = time;
  };
  // A browser can decline scripted playback. Its native play button stays available.
  if (play) video.play().catch(() => {});
}
video.addEventListener("error", () => { byId("film-error").hidden = false; });
byId("peek").addEventListener("click", event => {
  if (!film.showModal || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  film.showModal();
  showQuality(qualities[0], 0, true);
});
for (const button of qualities) {
  button.addEventListener("click", () => {
    if (button.getAttribute("aria-pressed") === "true") return;
    showQuality(button, video.ended ? 0 : video.currentTime, !video.paused);
  });
}
byId("close-film").addEventListener("click", () => film.close());
film.querySelector('a[href="#forecast"]').addEventListener("click", () => film.close());
film.addEventListener("close", () => {
  video.pause();
  video.preload = "none";
  video.removeAttribute("src");
  video.load();
});

// June closing balances from Plan.demo.daily, in whole dollars.
// The simulated transfer affects every day's balance and never changes the budget.
const june = [[1,1660], [3,1985], [5,1835], [7,1560], [9,1475], [10,1290],
  [12,3340], [13,2990], [21,-510], [26,1415]];
const transfer = byId("transfer");
const low = Math.min(...june.map(([, amount]) => amount));
const money = amount => "$" + amount.toLocaleString("en-US");
const y = amount => 194 - amount * 0.043;
function updateForecast() {
  const extra = Number(transfer.value);
  const minimum = low + extra;
  const covered = minimum >= 0;
  const line = june.map(([day, amount], i) =>
    (i === 0 ? "M58 " : "H" + (58 + 466 * (day - 1) / 29) + "V") + y(amount + extra)
  ).join("") + "H524";
  byId("balance").setAttribute("d", line);
  byId("fill").setAttribute("d", line + "V194H58Z");
  byId("marker").setAttribute("cy", y(minimum));
  document.querySelector(".forecast").classList.toggle("covered", covered);
  byId("status").textContent = covered ? "Covered on June 21" : "Short on June 21";
  const formatted = (covered ? "" : "−") + money(Math.abs(minimum));
  byId("low").textContent = formatted;
  byId("plot-title").textContent = "Sample June checking forecast. Lowest balance " + formatted + " on June 21.";
  byId("dollars").value = money(extra);
  transfer.setAttribute("aria-valuetext", money(extra));
  byId("cover").textContent = extra ? "Reset transfer" : "Try a $510 transfer";
}
transfer.addEventListener("input", updateForecast);
byId("cover").addEventListener("click", () => {
  transfer.value = Number(transfer.value) ? 0 : -low;
  updateForecast();
});
updateForecast();

// A horizontal swipe changes pages without interfering with vertical scrolling.
for (const area of [byId("enlarge"), byId("zoom")]) {
  let start;
  area.addEventListener("touchstart", event => {
    start = event.touches.length === 1 ? event.touches[0] : null;
  }, { passive: true });
  area.addEventListener("touchend", event => {
    if (!start) return;
    const end = event.changedTouches[0];
    const dx = end.clientX - start.clientX;
    const dy = end.clientY - start.clientY;
    if (Math.abs(dx) > 50 && Math.abs(dx) > 2 * Math.abs(dy)) step(dx < 0 ? 1 : -1);
    start = null;
  });
}
screenImage.addEventListener("load", () => screenImage.classList.add("reveal"));
screenImage.addEventListener("animationend", () => screenImage.classList.remove("reveal"));
