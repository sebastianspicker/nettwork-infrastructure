"use strict";

/* Markup for the five views and the detail panel. Every function returns a string and changes nothing. */
{
  const { objects, prefix, workOrders, events } = window.NettworkDemo;
  const { faceplate, rearFace, jack, stop, addressMap } = window.NettworkDrawings;
  const STATES = ["connected", "free", "reserved", "planned", "disabled"];

  const icon = (name) => `<svg class="icon" aria-hidden="true"><use href="#${name}"></use></svg>`;
  const tag = (text) => `<code class="tag">${text}</code>`;
  const sentence = (text) => text[0].toUpperCase() + text.slice(1);
  const select = (id, key, label, extra = "") =>
    `<button type="button" class="text-button" data-select="${id}" data-key="${key}:${id}"${extra}>${label}</button>`;
  const heading = (title, note = "") =>
    `<div class="section-head"><h3>${title}</h3>${note ? `<p>${note}</p>` : ""}</div>`;

  const ancestors = (id) => {
    const chain = [];
    for (let item = objects[objects[id].parent]; item; item = objects[item.parent]) chain.unshift(item);
    return chain;
  };
  const childrenOf = (id) => Object.values(objects).filter((item) => item.parent === id);
  const isWithin = (id, container) => id === container || ancestors(id).some((item) => item.id === container);
  const devicesIn = (rack) => childrenOf(rack).sort((a, b) => b.unit - a.unit);
  const portsOf = (id) => childrenOf(id).filter((item) => item.number);
  const usedUnits = (rack) => devicesIn(rack).reduce((sum, item) => sum + item.units, 0);
  // The rack an object belongs to; places and desks point to the access rack that serves them.
  const rackFor = (item) => objects[item.kind === "Rack" ? item.id : (item.rack ?? "rack-b04")];

  function portGrid(ports, selectedNumber, label) {
    const cell = (port) => {
      const current = port.number === selectedNumber;
      return `<button type="button" class="port" data-select="${port.id}" data-key="port:${port.id}" data-port="${port.number}" tabindex="${current ? 0 : -1}" aria-pressed="${current}" aria-label="Port ${port.number}, ${port.state}">${jack(port.state)}<span>${port.number}</span></button>`;
    };
    const blocks = [0, 12, 24, 36].map(
      (from) =>
        `<div class="port-block">${ports
          .slice(from, from + 12)
          .map(cell)
          .join("")}</div>`,
    );
    const legend = STATES.map((state) => {
      const count = ports.filter((port) => port.state === state).length;
      return `<li>${jack(state)}<span><b>${count}</b> ${state}</span></li>`;
    });
    return `<div class="port-grid" role="group" aria-label="${label}">${blocks.join("")}</div><ul class="legend">${legend.join("")}</ul>`;
  }

  // What the button of a work order does next, by its current status.
  const NEXT_STEP = { Scheduled: "Start work", "In progress": "Mark ready for review", "Ready for review": "Reopen" };

  function workOrderRows(orders) {
    if (!orders.length) return '<p class="empty">No open work here.</p>';
    const row = (order) => {
      const ready = order.status === "Ready for review";
      return `<li class="order"><div>${tag(order.id)}<strong>${order.title}</strong><p>${order.assignee}, due ${order.due.toLowerCase()}</p></div><span class="order-status ${ready ? "is-ready" : ""}">${icon(ready ? "i-check" : "i-clock")}${order.status}</span><div class="order-actions">${select(order.about, `order-${order.id}`, "Show object")}<button type="button" class="button" data-order="${order.id}" data-key="order:${order.id}">${NEXT_STEP[order.status]}</button></div></li>`;
    };
    return `<ul class="orders">${orders.map(row).join("")}</ul>`;
  }

  function spaceBar(rack) {
    const devices = devicesIn(rack.id);
    const taken = new Map(
      devices.flatMap((item) => Array.from({ length: item.units }, (_, index) => [item.unit + index, item])),
    );
    const cells = Array.from({ length: rack.height }, (_, index) => {
      const item = taken.get(index + 1);
      return `<i class="${item ? (item.face === "reserved" ? "held" : "used") : ""}"></i>`;
    });
    return `<div class="space-bar" aria-hidden="true">${cells.join("")}</div><div class="space-scale" aria-hidden="true"><span>U1</span><span>U${rack.height}</span></div>`;
  }

  function overview(item) {
    const rack = rackFor(item);
    const used = usedUnits(rack.id);
    const ports = portsOf("sw-ber-04");
    const orders = workOrders.filter(
      (order) => isWithin(order.about, item.id) || rackFor(objects[order.about]) === rack,
    );
    const switchSection =
      rack.id === "rack-b04"
        ? `<section>${heading("Ports on SW-BER-04", "Select a port to see what it connects to.")}${portGrid(ports, item.number, "Ports on SW-BER-04")}</section>`
        : "";
    return `<section>${heading(`Space in ${rack.name}`, `${used} of ${rack.height} rack units used, ${rack.height - used} free.`)}${spaceBar(rack)}</section>${switchSection}<section>${heading("Open work")}${workOrderRows(orders)}</section>`;
  }

  function rackRow(entry, item, rear, selectedPort) {
    const active = entry.id === item.id || entry.id === item.parent;
    const art = rear ? (entry.rear ? rearFace(entry) : "") : faceplate(entry, active ? selectedPort : 0);
    return `<li style="--units:${entry.units}"><button type="button" class="rack-entry" data-select="${entry.id}" data-key="rack:${entry.id}" aria-pressed="${active}"><span class="rack-unit">${entry.unit + entry.units - 1}</span><span class="rack-art">${art}</span><span class="rack-name"><strong>${entry.name}</strong><span class="visually-hidden">, </span><small>${entry.kind}, ${unitRange(entry)}${rear && !entry.rear ? ", not visible from the rear" : ""}</small></span></button></li>`;
  }

  function rackElevation(rack, item, face) {
    const rows = [];
    let unit = rack.height;
    for (const entry of devicesIn(rack.id)) {
      const top = entry.unit + entry.units - 1;
      if (top < unit) rows.push(freeRow(unit, top + 1));
      rows.push(rackRow(entry, item, face === "rear", item.number));
      unit = entry.unit - 1;
    }
    if (unit > 0) rows.push(freeRow(unit, 1));
    return `<ol class="rack">${rows.join("")}</ol>`;
  }
  const freeRow = (top, bottom) => {
    const units = top - bottom + 1;
    return `<li style="--units:${units}"><div class="rack-entry is-free"><span class="rack-unit">${top}</span><span class="rack-art"></span><span class="rack-name"><small>${units === 1 ? "1 unit free" : `${units} units free`}</small></span></div></li>`;
  };

  function physical(item, state) {
    const rack = rackFor(item);
    const device = item.unit ? item : objects[item.parent]?.unit ? objects[item.parent] : null;
    const ports = device ? portsOf(device.id) : [];
    const faceButton = (face) =>
      `<button type="button" data-face="${face}" data-key="face:${face}" aria-pressed="${state.face === face}">${sentence(face)}</button>`;
    const detail = ports.length
      ? `<section>${heading(`Ports on ${device.name}`)}${portGrid(ports, item.number, `Ports on ${device.name}`)}</section>`
      : "";
    return `${detail}<section><div class="section-head with-control"><h3>${rack.name}, ${rack.height} U</h3><div class="segmented" role="group" aria-label="Rack side">${faceButton("front")}${faceButton("rear")}</div></div>${rackElevation(rack, item, state.face)}</section>`;
  }

  function logical(item) {
    const ports = portsOf("sw-ber-04");
    const byAddress = new Map(ports.filter((port) => port.address).map((port) => [port.number, port]));
    const held = new Set(
      ports.filter((port) => ["reserved", "planned"].includes(port.state)).map((port) => port.number),
    );
    const [from, to] = prefix.infrastructure;
    const stateOf = (index) => {
      if (index === 0 || index === 255) return "edge";
      if (byAddress.has(index)) return "assigned";
      return index === prefix.gateway || (index >= from && index <= to) || held.has(index) ? "reserved" : "free";
    };
    const counts = { assigned: 0, reserved: 0, free: 0, edge: 0 };
    for (let index = 0; index < 256; index += 1) counts[stateOf(index)] += 1;
    const facts = [
      ["VLAN", prefix.vlan],
      ["VRF", prefix.vrf],
      ["Gateway", `${prefix.base}${prefix.gateway}`],
      ["Uplink", `${prefix.upstream[0]} ${prefix.upstream[1]} to ${prefix.upstream[2]}`],
    ];
    const selected = item.address
      ? `${item.name} uses ${item.address}.`
      : `${item.name} has no address in this prefix.`;
    const key = [
      ["assigned", counts.assigned],
      ["reserved", counts.reserved],
      ["free", counts.free],
    ]
      .map(([name, count]) => `<li><i class="swatch ip-${name}"></i><span><b>${count}</b> ${name}</span></li>`)
      .join("");
    return `<section>${heading(prefix.cidr, selected)}<div class="address-layout">${addressMap(stateOf, item.address ? item.number : -1)}<div><ul class="legend stacked">${key}</ul><dl class="facts">${facts.map(([name, value]) => `<dt>${name}</dt><dd>${value}</dd>`).join("")}</dl></div></div></section>`;
  }

  function cableRun(item, reversed) {
    // A port without a connected device has no workstation, so its path starts at the outlet.
    const stops = item.link.path.map((id) => objects[id]).filter(Boolean);
    const cables = item.link.cables.slice(1 - stops.length);
    if (reversed) [stops, cables].forEach((list) => list.reverse());
    const stopItem = (point) =>
      `<li class="run-stop"><button type="button" data-select="${point.id}" data-key="run:${point.id}" aria-pressed="${point.id === item.id}">${stop(point.kind)}<strong>${point.name}</strong><small>${point.kind}</small></button></li>`;
    const cableItem = (run) =>
      `<li class="run-cable jacket-${run.jacket}"><i class="cable-line" aria-hidden="true"></i><span class="cable-label">${tag(run.id)}<small>${run.type}, ${run.jacket}, ${run.metres} m</small></span></li>`;
    const parts = stops.map((point, index) => stopItem(point) + (cables[index] ? cableItem(cables[index]) : ""));
    const metres = cables.reduce((sum, run) => sum + run.metres, 0);
    return {
      markup: `<ol class="cable-run">${parts.join("")}</ol>`,
      length: `${cables.length} cables, ${Math.round(metres * 10) / 10} m in total.`,
      ends: `${stops[0].name} to ${stops.at(-1).name}`,
    };
  }

  function trace(item, state) {
    if (!item.link) {
      return `<section>${heading("Choose a port to trace", `${item.name} is not part of a cable path.`)}${portGrid(portsOf("sw-ber-04"), 0, "Ports on SW-BER-04")}</section>`;
    }
    const run = cableRun(item, state.reversed);
    const summary = item.link.live
      ? run.length
      : `The port is ${item.state}. The cable is documented, but no device is connected.`;
    return `<section><div class="section-head with-control"><div><h3>${run.ends}</h3><p>${summary}</p></div><button type="button" class="button" data-action="reverse" data-key="reverse">${icon("i-swap")}Reverse</button></div>${run.markup}</section><section>${heading("Recent changes on this path")}${eventRows(item, 3)}</section>`;
  }

  function eventRows(item, limit = events.length) {
    const related = events.filter(([, , , about]) =>
      about.some((id) => isWithin(id, item.id) || item.link?.path.includes(id)),
    );
    if (!related.length) return `<p class="empty">No changes recorded for ${item.name}.</p>`;
    const row = ([time, title, detail]) =>
      `<li><time>${time}</time><div><strong>${title}</strong><p>${detail}</p></div></li>`;
    return `<ol class="events">${related.slice(0, limit).map(row).join("")}</ol>`;
  }
  const history = (item) => `<section>${heading("Change history", "Newest first.")}${eventRows(item)}</section>`;

  const unitRange = ({ unit, units }) => (units > 1 ? `U${unit} to U${unit + units - 1}` : `U${unit}`);

  function details(item) {
    const link = (id) => id && select(id, "detail", objects[id].name);
    const rows = [
      ["State", item.state && `<span class="port-state">${jack(item.state)}${sentence(item.state)}</span>`],
      ["Address", item.address && tag(item.address)],
      ["VLAN", item.vlan],
      ["Rack", link(item.rack)],
      ["Position", item.unit && unitRange(item)],
      ["Ports", portsOf(item.id).length],
      ["Part of", link(item.parent)],
      ["Last change", item.changed],
    ];
    const facts = rows.filter(([, value]) => value).map(([name, value]) => `<dt>${name}</dt><dd>${value}</dd>`);
    const about = item.description ? `<p>${item.description}</p>` : "";
    return `<h2>${item.name}</h2><p class="kind">${item.kind}</p>${about}<dl class="facts">${facts.join("")}</dl>`;
  }

  window.NettworkViews = {
    views: { overview, physical, logical, trace, history },
    details,
    ancestors,
    childrenOf,
    icon,
  };
}
