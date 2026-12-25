"use strict";

/* Line drawings of rack hardware. One rack unit is 240 by 24, close to the real 19-inch proportion. */
{
  const rect = (x, y, width, height, style, radius = 0) =>
    `<rect class="${style}" x="${x}" y="${y}" width="${width}" height="${height}"${radius ? ` rx="${radius}"` : ""}/>`;
  const repeat = (count, draw) => Array.from({ length: count }, (_, index) => draw(index)).join("");

  // Two rows of sockets in blocks of six columns. `hot` is the one-based number to highlight.
  const sockets = (columns, x, hot, y = 4) =>
    repeat(columns * 2, (index) => {
      const column = Math.floor(index / 2);
      const left = x + column * 7 + Math.floor(column / 6) * 4;
      return rect(left, y + (index % 2) * 9, 5.6, 7, index + 1 === hot ? "hw-hot" : "hw-hole");
    });

  const faces = {
    switch: (height, hot) =>
      sockets(24, 14, hot, height / 2 - 8) +
      rect(204, height / 2 - 7, 24, 6, "hw-hole") +
      rect(204, height / 2 + 2, 24, 6, "hw-hole"),
    panel: (height, hot) => rect(6, 2, 228, height - 4, "hw-light") + sockets(24, 24, hot, height / 2 - 8),
    manager: (height) => repeat(9, (index) => rect(14 + index * 24, 5, 18, height - 10, "hw-hole", 6)),
    fibre: (height) =>
      rect(6, 2, 228, height - 4, "hw-light") + repeat(12, (index) => rect(20 + index * 17, 8, 11, 8, "hw-hole", 1)),
    firewall: (height) =>
      rect(12, 7, 60, height - 14, "hw-vent") + sockets(4, 150, 0) + rect(196, 6, 32, 12, "hw-hole"),
    server: (height) =>
      repeat(
        8,
        (index) =>
          rect(12 + index * 24, 5, 21, height - 10, "hw-bay") + rect(15 + index * 24, height - 11, 15, 2, "hw-hole"),
      ) + rect(210, 7, 18, height - 14, "hw-vent"),
    storage: (height) =>
      repeat(24, (index) =>
        rect(12 + (index % 6) * 36, 6 + Math.floor(index / 6) * ((height - 12) / 4), 33, (height - 20) / 4, "hw-bay"),
      ),
    ups: (height) =>
      rect(14, 10, 130, height - 20, "hw-vent") + rect(168, 14, 48, 24, "hw-hole", 2) + rect(172, 18, 28, 3, "hw-hot"),
    blank: (height) => rect(90, height / 2 - 2, 60, 4, "hw-hole", 2),
    reserved: () => "",
  };

  const faceplate = (item, hot = 0) => {
    const height = item.units * 24;
    const style = item.face === "reserved" ? "hw-reserved" : "hw-body";
    return `<svg class="faceplate" viewBox="0 0 240 ${height}" preserveAspectRatio="none" aria-hidden="true">${rect(0.5, 0.5, 239, height - 1, style, 1.5)}${faces[item.face](height, hot)}</svg>`;
  };

  const rearFace = (item) => {
    const height = item.units * 24;
    const fans = repeat(5, (index) => `<circle class="hw-hole" cx="${100 + index * 26}" cy="${height / 2}" r="8"/>`);
    return `<svg class="faceplate" viewBox="0 0 240 ${height}" preserveAspectRatio="none" aria-hidden="true">${rect(0.5, 0.5, 239, height - 1, "hw-body", 1.5)}${rect(12, height / 2 - 7, 30, 14, "hw-hole", 2)}${rect(48, height / 2 - 7, 30, 14, "hw-hole", 2)}${fans}</svg>`;
  };

  // The socket outline used for ports everywhere. The inner shape tells the states apart without colour.
  const socketMarks = {
    connected: '<path class="jack-plug" d="M7 21V11h3V8h8v3h3v10z"/>',
    free: "",
    reserved: '<path class="jack-line" d="M7 20 20 8M7 14l6-6M14 21l7-7"/>',
    planned: '<circle class="jack-dot" cx="14" cy="15" r="3"/>',
    disabled: '<path class="jack-line" d="m9 10 10 10M19 10 9 20"/>',
  };
  const jack = (state) =>
    `<svg class="jack ${state}" viewBox="0 0 28 26" aria-hidden="true"><path class="jack-frame" d="M4 24V8h4V4h12v4h4v16z"/>${socketMarks[state]}</svg>`;

  const stops = {
    Workstation:
      '<path class="art-solid" d="M18 16h60v40H18z"/><path class="art-screen" d="M23 21h50v30H23z"/><path class="art-solid" d="M8 60h80l-6 8H14z"/>',
    "Wall outlet": `<rect class="art-plate" x="14" y="10" width="68" height="60" rx="4"/><path class="hw-hot" d="M22 52V34h5v-5h12v5h5v18z"/><path class="hw-hole" d="M52 52V34h5v-5h12v5h5v18z"/><path class="art-line" d="M24 60h18M54 60h18"/>`,
    "Patch panel port": `<rect class="art-plate" x="2" y="22" width="92" height="36" rx="2"/>${repeat(5, (index) => `<path class="${index === 2 ? "hw-hot" : "hw-hole"}" d="M${8 + index * 17} 46V34h3v-4h7v4h3v12z"/>`)}<path class="art-line" d="M8 52h78"/>`,
    "Switch port": `<rect class="art-solid" x="2" y="18" width="92" height="44" rx="2"/>${repeat(10, (index) => rect(8 + Math.floor(index / 2) * 13, 24 + (index % 2) * 17, 10, 13, index === 4 ? "hw-hot" : "hw-hole"))}<rect class="hw-hole" x="76" y="24" width="12" height="30"/>`,
  };
  const stop = (kind) => `<svg class="stop-art" viewBox="0 0 96 80" aria-hidden="true">${stops[kind]}</svg>`;

  // A /24 as sixteen rows of sixteen addresses.
  const addressMap = (stateOf, selected) => {
    const cells = repeat(256, (index) => {
      const x = (index % 16) * 20;
      const y = Math.floor(index / 16) * 14;
      const style = index === selected ? "ip-selected" : `ip-${stateOf(index)}`;
      return rect(x + 1, y + 1, 18, 12, style, 1);
    });
    return `<svg class="address-map" viewBox="0 0 320 224" aria-hidden="true">${cells}</svg>`;
  };

  window.NettworkDrawings = { faceplate, rearFace, jack, stop, addressMap };
}
