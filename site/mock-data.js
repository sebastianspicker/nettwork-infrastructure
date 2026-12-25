"use strict";

/* Sample data for the static demo. Nothing here is fetched from a network or a service. */
{
  const PORT_STATES = { c: "connected", f: "free", r: "reserved", p: "planned", x: "disabled" };
  // One letter per port of SW-BER-04, port 1 first.
  const SWITCH_PORTS = "ccccccccfccccccccpccffrrcccccccccfcccccccccccrfx";

  const pad = (number, length = 2) => String(number).padStart(length, "0");
  const objects = {};
  const add = (item) => {
    objects[item.id] = item;
    return item;
  };

  const place = (id, name, kind, parent, description) => add({ id, name, kind, parent, description, icon: "i-place" });
  place("campus", "Berlin Campus", "Campus", null, "Two buildings, one core room and three access rooms.");
  place("building-a", "Building A", "Building", "campus", "Offices and labs on three levels.");
  place("level-1", "Level 1", "Floor", "building-a", "Reception, archive and the core room.");
  place("room-a01", "Core Room A01", "Room", "level-1", "Campus core and the provider handover.");
  place("level-2", "Level 2", "Floor", "building-a", "Open-plan office 4B and Server Room B04.");
  place("office-4b", "Office 4B", "Room", "level-2", "48 desks, each with a double wall outlet.");
  place("room-b04", "Server Room B04", "Room", "level-2", "Access switching and local servers for Level 2.");

  add({
    id: "rack-b04",
    name: "Rack B04",
    kind: "Rack",
    parent: "room-b04",
    icon: "i-rack",
    height: 42,
    description: "42 U access rack for Building A, Level 2.",
    changed: "Today, 09:15",
  });
  add({
    id: "rack-a01",
    name: "Rack A01",
    kind: "Rack",
    parent: "room-a01",
    icon: "i-rack",
    height: 42,
    description: "Core switching, routing and the provider handover.",
    changed: "Yesterday, 16:42",
  });

  // [id, name, kind, faceplate, lowest unit, height in units, description, visible from the rear]
  const device = (rack, rows) =>
    rows.forEach(([id, name, kind, face, unit, units, description, rear]) =>
      add({
        id,
        name,
        kind,
        face,
        unit,
        units,
        description,
        rear: Boolean(rear),
        rack,
        parent: rack,
        icon: "i-device",
      }),
    );
  device("rack-b04", [
    ["cm-b04-42", "CM-B04-42", "Cable manager", "manager", 42, 1, "Brush strip for the overhead tray."],
    ["sw-ber-04", "SW-BER-04", "Access switch", "switch", 41, 1, "48 ports, 1 Gbit/s, two 10 Gbit/s uplinks.", true],
    ["pp-04", "PP-04", "Patch panel", "panel", 40, 1, "48 Cat6A ports to Office 4B."],
    ["cm-b04-39", "CM-B04-39", "Cable manager", "manager", 39, 1, "Horizontal manager between panel and switch."],
    ["res-b04-38", "Held for CHG-1847", "Reservation", "reserved", 38, 1, "Space for a second access switch."],
    ["fw-ber-02", "FW-BER-02", "Firewall", "firewall", 36, 1, "Lab segment firewall.", true],
    ["odf-04", "ODF-04", "Fibre panel", "fibre", 35, 1, "12 duplex LC ports to Core Room A01."],
    ["srv-ber-12", "SRV-BER-12", "Server", "server", 31, 2, "Virtualisation host.", true],
    ["srv-ber-11", "SRV-BER-11", "Server", "server", 29, 2, "Virtualisation host.", true],
    ["nas-ber-02", "NAS-BER-02", "Storage", "storage", 24, 4, "Backup target for Building A.", true],
    ["kvm-b04", "KVM-B04", "Console", "blank", 20, 1, "Pull-out console."],
    ["bat-ber-02", "BAT-BER-02", "Battery pack", "ups", 4, 3, "Runtime extension for UPS-BER-02.", true],
    ["ups-ber-02", "UPS-BER-02", "UPS", "ups", 1, 3, "3 kVA, feeds both power strips.", true],
  ]);
  device("rack-a01", [
    ["core-sw-01", "core-sw-01", "Core switch", "switch", 38, 2, "Campus core, 100 Gbit/s backbone.", true],
    ["core-rt-01", "core-rt-01", "Router", "firewall", 35, 1, "Provider handover.", true],
    ["odf-01", "ODF-01", "Fibre panel", "fibre", 40, 1, "Backbone fibre to all access rooms."],
    ["ups-ber-01", "UPS-BER-01", "UPS", "ups", 1, 4, "5 kVA, feeds the core.", true],
  ]);

  const cable = (id, type, jacket, metres) => ({ id, type, jacket, metres });
  const addLink = (number, state) => {
    const three = pad(number, 3);
    const live = state === "connected";
    const cables = [
      cable(`DESK-4B-${three}`, "Cat6A patch", "blue", 2),
      cable(`HORIZ-4B-${three}`, "Cat6A U/UTP", "grey", 20 + ((number * 52) % 140) / 10),
      cable(`PATCH-4B-${three}`, "Cat6A patch", "green", 2),
    ];
    const path = [`desk-${number}`, `outlet-${number}`, `pp-04-p${number}`, `sw-04-p${number}`];
    const shared = { link: { path, cables, live }, state, vlan: live ? "120 Users" : null, number };
    const portName = `SW-BER-04 / Gi1/0/${number}`;
    add({
      ...shared,
      id: path[3],
      name: portName,
      kind: "Switch port",
      parent: "sw-ber-04",
      rack: "rack-b04",
      icon: "i-port",
    });
    add({
      ...shared,
      id: path[2],
      name: `PP-04 / ${pad(number)}`,
      kind: "Patch panel port",
      parent: "pp-04",
      rack: "rack-b04",
      icon: "i-port",
    });
    add({
      ...shared,
      id: path[1],
      name: `Outlet 4B.${pad(number)}-A`,
      kind: "Wall outlet",
      parent: "office-4b",
      icon: "i-port",
    });
    if (!live) return;
    const address = `10.42.120.${number}`;
    add({
      ...shared,
      id: path[0],
      name: `Desk 4B-${pad(number)}`,
      kind: "Workstation",
      parent: "office-4b",
      icon: "i-desk",
      address,
    });
    path.slice(1).forEach((id) => (objects[id].address = address));
  };
  [...SWITCH_PORTS].forEach((letter, index) => addLink(index + 1, PORT_STATES[letter]));

  window.NettworkDemo = {
    objects,
    favorites: ["core-sw-01", "desk-17"],
    start: { id: "sw-04-p17", mode: "trace" },
    prefix: {
      cidr: "10.42.120.0/24",
      base: "10.42.120.",
      vlan: "120 Users",
      vrf: "CORP",
      gateway: 254,
      infrastructure: [240, 253],
      upstream: ["SW-BER-04", "Po10", "core-sw-01"],
    },
    workOrders: [
      {
        id: "CHG-1842",
        title: "Move Desk 4B-17 to Outlet 4B.17-A",
        assignee: "Campus technician",
        due: "Today, 11:00",
        status: "In progress",
        about: "sw-04-p17",
      },
      {
        id: "CHG-1847",
        title: "Install a second access switch in U38",
        assignee: "Network team",
        due: "Tomorrow, 10:00",
        status: "Scheduled",
        about: "res-b04-38",
      },
      {
        id: "CHG-1839",
        title: "Relabel the uplinks of core-sw-01",
        assignee: "Network team",
        due: "Yesterday, 16:00",
        status: "Ready for review",
        about: "core-sw-01",
      },
    ],
    events: [
      [
        "Today, 09:15",
        "Note added to CHG-1842",
        "Old outlet is unplugged and labelled.",
        ["sw-04-p17", "desk-17", "rack-b04"],
      ],
      [
        "Today, 09:14",
        "Path documented",
        "Desk 4B-17 to SW-BER-04, 28.4 m in three cables.",
        ["sw-04-p17", "pp-04-p17", "outlet-17", "desk-17"],
      ],
      ["Today, 08:52", "Port 18 planned", "Kept for the second screen dock at Desk 4B-18.", ["sw-04-p18", "sw-ber-04"]],
      [
        "Yesterday, 16:42",
        "Uplink labels checked",
        "TRUNK-BER-001 and 002 match the cable list.",
        ["core-sw-01", "rack-a01"],
      ],
      ["12 August, 14:07", "Panel label corrected", "Position 17 was labelled 71.", ["pp-04-p17", "pp-04"]],
      ["4 August, 10:31", "Rack inventory checked", "13 entries confirmed on site.", ["rack-b04", "room-b04"]],
    ],
  };
}
