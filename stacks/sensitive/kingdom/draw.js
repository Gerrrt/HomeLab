// The drawing of the kingdom (ADR-0235): where every building stands, the great
// wall, the cables and the signs. Two pages draw it, the map at
// kingdom.matrix.elysium (kingdom.js) and the office wall (wall.js, ADR-0244),
// so neither can fall behind the other. It asks nothing and knows no state:
// each page sets the classes map.css colours.

import { LANDMARKS, el, kit, J } from "./landmarks.js";

export const spot = {}; // where each building stands on the drawing
let pick = null;
let label = (id) => id;

const CENTRE = [980, 647];
const RX = 960;
const RY = 565;
const BIG = 1.42;
const ZONES = {
  win: ["Winterfell", "management", "#e5484d"],
  hicks: ["Hicks", "trusted", "#f0862e"],
  casa: ["CasaBonita", "media", "#e8c53a"],
  skids: ["Skids", "smart home", "#4a90e8"],
  degens: ["Degens", "guest", "#a56be0"],
  lab: ["ImaginationLAN", "lab, on Saruman", "#3fae63"],
  range: ["ImaginationLAN", "attack range", "#3fae63"],
};
// Each district: its middle, how many buildings to a row, the size of one plot,
// and who stands there, back to front. Tall ones go at the back, or where the
// plot behind is empty (""), so nothing hides a neighbour.
const CITY = {
  win: [965, 372, 2, [112, 64], ["oracle", "trinity", "prometheus", "mjolnir"]],
  hicks: [470, 420, 2, [112, 65], ["desks", "devbox-linux", "heimdall", "devbox-win"]],
  casa: [328, 702, 3, [110, 64], ["smaug", "tvs", "consoles"]],
  skids: [628, 972, 3, [110, 64], ["cameras", "lights", "sensors"]],
  degens: [715, 690, 1, [110, 64], ["guests"]],
  lab: [1470, 575, 4, [104, 66], ["Saruman", "ramuh", "alexander", "bahamut", "siren", "leviathan", "garuda", "golem", "phoenix", "odin", "titan", "carbuncle", "eden", "fenrir", "dots", "dotgibson"]],
  range: [1200, 920, 4, [108, 62], ["ragnarok", "grendel", "", "fimbulwinter", "gjallarhorn", "fafnir", "targets", "gandalf"]],
};
const text = (parent, words, x, y, cls) => {
  const t = el("text", { x, y, class: cls }, parent);
  t.textContent = words;
  return t;
};

function stand(svg, id, x, y) {
  spot[id] = [x, y];
  const g = el("g", { class: "node", id: `n-${id}`, transform: `translate(${x} ${y})` }, svg);
  if (!pick) return g;
  g.setAttribute("tabindex", 0);
  g.setAttribute("role", "button");
  g.addEventListener("click", () => pick(id));
  g.addEventListener("keydown", (e) => {
    if (e.key !== "Enter" && e.key !== " ") return;
    e.preventDefault();
    pick(id);
  });
  return g;
}
function building(parent, id, transform) {
  const [, colour, draw] = LANDMARKS[id];
  const g = el("g", { class: "bld", transform, style: { "--m": colour } }, parent);
  const k = kit(g);
  k.g = g;
  draw(k);
}
function landmark(svg, id, x, y) {
  const h = LANDMARKS[id][0] * BIG;
  const g = stand(svg, id, x, y - h);
  el("rect", { class: "hit", x: -50, y: -8, width: 100, height: h + 52, rx: 6 }, g);
  building(g, id, `translate(0 ${h}) scale(${BIG})`);
  return g;
}
// A building's name, at its foot, with room under it for a word when there is
// something to say. Every name is drawn after every building, so none is hidden.
const tag = (svg, id, x, y, side = "") => {
  const g = el("g", { class: "tag-of", id: `t-${id}`, "aria-hidden": "true" }, svg);
  text(g, label(id), x, y, `nm ${side}`);
  text(g, "", x, y + 21, `word ${side}`);
};
const cable = (parent, id, d) => {
  el("path", { class: "link", d }, parent);
  el("path", { class: "link live still", "data-to": id, d }, parent);
};

// The great wall: an ellipse of short stretches with a watchtower every so
// often. The back half is drawn before the city and the front half after it.
function wall(parent, front) {
  const n = 120;
  const turn = (q) => (q * 2 * Math.PI) / n;
  const g = el("g", { class: "bld", style: { "--m": LANDMARKS.morpheus[1] } }, parent);
  const k = kit(g);
  const at = (q, o) => [CENTRE[0] + (RX + o) * Math.cos(turn(q)), CENTRE[1] + (RY + o * 0.56) * Math.sin(turn(q))];
  const tall = (q) => 32 + 5 * Math.sin(turn(q) * 7);
  const lift = (p, z) => [p[0], p[1] - z];
  const stretches = [...Array(n).keys()].filter((q) => Math.sin(turn(q + 0.5)) > 0 === front);
  stretches.sort((a, b) => at(a + 0.5, 0)[1] - at(b + 0.5, 0)[1]);
  for (const q of stretches) {
    const [a, b, c, d] = [at(q, 8), at(q + 1, 8), at(q, -14), at(q + 1, -14)];
    const [h1, h2] = [tall(q), tall(q + 1)];
    const [f1, f2] = front ? [a, b] : [c, d];
    const side = Math.cos(turn(q + 0.5)) * (front ? 1 : -1) > 0 ? "f2" : "f1";
    k.raw(side, `M${J([f1, f2, lift(f2, h2), lift(f1, h1)])}Z`);
    k.raw("f3", `M${J([lift(a, h1), lift(b, h2), lift(d, h2), lift(c, h1)])}Z`);
    for (const [u, v] of front ? [[c, d], [a, b]] : [[a, b], [c, d]]) k.raw("teeth", `M${J([lift(u, h1 + 3), lift(v, h2 + 3)])}`);
    if (q % 8 !== 4 || q === 84 || q === 92) continue; // the gate stands between those two
    const t = at(q + 0.5, -3);
    const tower = kit(el("g", { transform: `translate(${t[0]} ${t[1] + 4})` }, g));
    tower.box(0, 0, 0, 30, 30, 48, 26, 26, 16).box(0, 0, 48, 31, 31, 5);
    for (const [e, f] of [[-12, -12], [12, -12], [-12, 12], [12, 12]]) tower.box(e, f, 53, 6, 6, 6);
  }
}

// Draws the whole map into `svg`, once. `onPick` is called with a building's id
// when someone chooses it; without one, nothing on the map can be chosen.
export function drawMap(svg, map, onPick) {
  pick = onPick || null;
  label = (id) => map.buildings[id].label;
  svg.setAttribute("viewBox", "0 0 1960 1240");
  const [cx, cy] = CENTRE;
  const ground = el("g", {}, svg);
  for (let k = 0; k < 90; k++) {
    const [x, y] = [(k * 397) % 1960, 8 + ((k * 211) % 1225)];
    if (((x - cx) / RX) ** 2 + ((y - cy) / RY) ** 2 > 1.12) el("circle", { class: "star", cx: x, cy: y, r: k % 7 ? 1.1 : 2 }, ground);
  }
  el("ellipse", { class: "land", cx, cy, rx: RX, ry: RY }, ground);

  // The back of the wall and the gate go down first.
  const gate = [cx, cy - RY + 14];
  const m = stand(svg, "morpheus", gate[0], gate[1] - 60);
  wall(el("g", { transform: `translate(${-gate[0]} ${60 - gate[1]})` }, m), false);
  building(m, "morpheus", "translate(0 60) scale(1.15)");
  el("rect", { class: "hit", x: -52, y: -62, width: 104, height: 210, rx: 6 }, m);
  const lens = el("g", { transform: "translate(0 6) scale(1.1)" }, m);
  el("circle", { class: "lens", r: 23 }, lens);
  el("circle", { class: "lens2", r: 18 }, lens);
  const eye = el("g", { class: "gaze", id: "eye" }, lens);
  el("circle", { class: "iris", r: 9 }, eye);
  el("circle", { class: "pupil", r: 4 }, eye);

  const net = landmark(svg, "internet", cx + 330, cy - RY + 2);
  svg.insertBefore(net, m);

  const cables = el("g", {}, svg);
  for (const q of [0.2, 0.44, 0.68, 0.88]) el("ellipse", { class: "ring", cx, cy, rx: RX * q, ry: RY * q }, cables);
  cable(cables, "internet", `M${cx + 320} 50L${cx} 90`);
  cable(cables, "morpheus", `M${CENTRE}V100`);

  const streets = el("g", {}, svg);
  const all = [["neo", cx, cy - 12]];
  for (const z in CITY) {
    const [x, y, across, [c, e], plots] = CITY[z];
    const who = plots.filter(Boolean);
    const deep = Math.ceil(plots.length / across);
    const at = (a, b) => [x + (a - b) * c - ((across - deep) * c) / 2, y + (a + b) * e - ((across + deep) * e) / 2];
    const k = [at(0, 0), at(across, 0), at(across, deep), at(0, deep)];
    const near = [...k].sort((a, b) => Math.hypot(a[0] - cx, (a[1] - cy) * 1.8) - Math.hypot(b[0] - cx, (b[1] - cy) * 1.8))[0];
    // A district's cable is lit while anything in it is known to be on.
    cable(cables, who.join(" "), `M${CENTRE}L${near}`);
    el("path", { class: "plat2", d: `M${k[3]}L${k[2]}L${k[1]}v14L${k[2][0]} ${k[2][1] + 14}L${k[3][0]} ${k[3][1] + 14}Z` }, streets);
    el("path", { class: "plat", d: `M${k.join("L")}Z` }, streets);
    let grid = "";
    for (let a = 1; a < across; a++) grid += `M${at(a, 0)}L${at(a, deep)}`;
    for (let b = 1; b < deep; b++) grid += `M${at(0, b)}L${at(across, b)}`;
    if (grid) el("path", { class: "street", d: grid }, streets);
    el("path", { d: `M${k[3]}L${k[2]}`, stroke: ZONES[z][2], "stroke-width": 5, fill: "none" }, streets);
    // The network's name, painted on the ground along its front edge.
    const sign = el("g", { class: "zone", transform: `matrix(.868 ${((0.868 * e) / c).toFixed(3)} 0 1 ${k[3][0] + 6} ${k[3][1] + 38})` }, streets);
    const t = text(sign, ZONES[z][0], 0, 0, "");
    el("tspan", { class: "sub", dx: 8 }, t).textContent = ZONES[z][1];
    plots.forEach((id, q) => id && all.push([id, ...at((q % across) + 0.5, Math.floor(q / across) + 0.5)]));
  }
  all.sort((a, b) => a[2] - b[2]);
  for (const [id, x, y] of all) landmark(svg, id, x, y);

  const front = el("g", { class: "node", id: "wallfront", "aria-hidden": "true" }, svg);
  wall(front, true);
  if (pick) front.addEventListener("click", () => pick("morpheus"));
  for (const [id, x, y] of all) tag(svg, id, x, y + 42);
  tag(svg, "morpheus", gate[0], gate[1] + 66);
  tag(svg, "internet", cx + 382, cy - RY - 40, "left");

  // Strangers who walk up to the wall and get turned away. Decoration.
  const strangers = el("g", { id: "strangers", class: "still" }, svg);
  [[60, 120, 150, 235], [1905, 120, 1800, 240], [50, 1110, 200, 960], [1915, 1110, 1765, 960]].forEach(([x, y, u, v], q) =>
    el("circle", { r: 6, cx: x, cy: y, style: { "--dx": `${u - x}px`, "--dy": `${v - y}px`, "animation-delay": `${q * 2.3}s` } }, strangers));
}

// morpheus's eye turns to a point on the drawing.
export function gaze(x, y) {
  const [a, b] = spot.morpheus;
  const d = Math.hypot(x - a, y - b) || 1;
  const k = Math.min(1, d / 60);
  document.getElementById("eye").style.transform = `translate(${(((x - a) / d) * 10 * k).toFixed(1)}px, ${(((y - b) / d) * 4.5 * k).toFixed(1)}px)`;
}
