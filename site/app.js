"use strict";

{
  const { objects, favorites, start, workOrders } = window.NettworkDemo;
  const { views, details, ancestors, childrenOf, icon } = window.NettworkViews;
  const MODES = Object.keys(views);
  const $ = (selector) => document.querySelector(selector);
  const $$ = (selector) => [...document.querySelectorAll(selector)];
  const state = { ...start, reversed: false, face: "front", open: new Set(["campus"]) };
  const narrow = { nav: matchMedia("(max-width: 859px)"), details: matchMedia("(max-width: 1179px)") };

  const announce = (message) => ($("#announcer").textContent = message);

  // Rendering replaces markup, so put the focus back on the same control afterwards.
  function keepFocus(render) {
    const key = document.activeElement?.dataset?.key;
    render();
    if (key && !document.activeElement?.dataset?.key)
      $(`[data-key="${CSS.escape(key)}"]`)?.focus({ preventScroll: true });
  }

  // The place in the tree that holds the selected object, when the object itself is not listed there.
  const placeOf = (id) => ancestors(id).findLast((parent) => !parent.unit)?.id;
  const inTree = (item) => !["i-port", "i-desk"].includes(item.icon) && !item.unit;

  function treeItem(item) {
    const children = childrenOf(item.id).filter(inTree);
    const open = state.open.has(item.id);
    const toggle = children.length
      ? `<button type="button" class="tree-toggle" data-toggle="${item.id}" data-key="toggle:${item.id}" aria-expanded="${open}" aria-label="${item.name}, contents">${icon("i-chevron")}</button>`
      : '<span class="tree-toggle"></span>';
    const nested = children.length && open ? `<ul>${children.map(treeItem).join("")}</ul>` : "";
    return `<li><div class="tree-row">${toggle}${navButton(item, "nav", !inTree(objects[state.id]) && item.id === placeOf(state.id))}</div>${nested}</li>`;
  }
  const navButton = (item, scope, around = false) =>
    `<button type="button" class="nav-item${around ? " is-around" : ""}" data-select="${item.id}" data-key="${scope}:${item.id}"${item.id === state.id ? ' aria-current="true"' : ""}>${icon(item.icon)}<span>${item.name}</span></button>`;

  function navigation() {
    const pinned = favorites.map((id) => `<li>${navButton(objects[id], "pin")}</li>`).join("");
    const open = workOrders.map(
      (order) =>
        `<li><button type="button" class="nav-item" data-select="${order.about}" data-key="work:${order.id}">${icon("i-work")}<span>${order.id}</span><small>${order.status}</small></button></li>`,
    );
    return `<h2>Locations</h2><ul class="tree">${treeItem(objects.campus)}</ul><h2>Pinned</h2><ul>${pinned}</ul><h2>Open work</h2><ul>${open.join("")}</ul>`;
  }

  function render() {
    const item = objects[state.id];
    keepFocus(() => {
      $("#navigation").innerHTML = navigation();
      $("#details").innerHTML = details(item);
      $("#view").innerHTML = views[state.mode](item, state);
      $("#object-name").textContent = item.name;
      $("#object-path").innerHTML = ancestors(item.id)
        .map(
          (parent) =>
            `<li><button type="button" class="text-button" data-select="${parent.id}" data-key="path:${parent.id}">${parent.name}</button></li>`,
        )
        .join("");
    });
    $$("[role=tab]").forEach((tab) => {
      const current = tab.dataset.mode === state.mode;
      tab.setAttribute("aria-selected", String(current));
      tab.tabIndex = current ? 0 : -1;
    });
    $("#view").setAttribute("aria-labelledby", `tab-${state.mode}`);
    const grid = $(".port-grid");
    if (grid && !grid.querySelector('[tabindex="0"]')) grid.querySelector(".port").tabIndex = 0;
    document.title = `${item.name} - Nettwork demo`;
  }

  function go(id, mode = state.mode) {
    if (!Object.hasOwn(objects, id) || !MODES.includes(mode)) return;
    const changed = id !== state.id;
    Object.assign(state, { id, mode });
    ancestors(id).forEach((parent) => state.open.add(parent.id));
    const hash = `#${mode}/${id}`;
    if (location.hash !== hash) history.pushState(null, "", hash);
    render();
    announce(changed ? `${objects[id].name} selected` : `${mode} view`);
  }
  function readHash() {
    const [mode, id] = location.hash.slice(1).split("/");
    if (Object.hasOwn(objects, id ?? "") && MODES.includes(mode)) Object.assign(state, { id, mode });
    ancestors(state.id).forEach((parent) => state.open.add(parent.id));
    render();
  }

  const actions = {
    select: (id) => {
      closeDrawer();
      go(id);
    },
    toggle: (id) => {
      if (!state.open.delete(id)) state.open.add(id);
      render();
    },
    face: (face) => {
      state.face = face;
      render();
      announce(`Rack ${face}`);
    },
    order: (id) => {
      const order = workOrders.find((entry) => entry.id === id);
      order.status = order.status === "In progress" ? "Ready for review" : "In progress";
      render();
      announce(`${id}: ${order.status}`);
    },
    action: () => {
      state.reversed = !state.reversed;
      render();
      announce("Path reversed");
    },
    mode: (mode) => go(state.id, mode),
    drawer: (name) => openDrawer(name),
  };

  // Navigation and details sit beside the view on wide windows and open in one dialog on narrow ones.
  function openDrawer(name) {
    if (!narrow[name].matches) {
      const hidden = document.body.classList.toggle("details-hidden");
      labelDetailsButton(!hidden);
      return;
    }
    const drawer = $("#drawer");
    restorePanels();
    $("#drawer-content").replaceChildren($(name === "nav" ? "#navigation" : "#details"));
    drawer.setAttribute("aria-label", name === "nav" ? "Locations" : "Details");
    drawer.dataset.side = name;
    drawer.showModal();
  }
  function labelDetailsButton(shown = !document.body.classList.contains("details-hidden")) {
    const button = $("[data-drawer=details]");
    const beside = !narrow.details.matches;
    button.textContent = beside && shown ? "Hide details" : "Details";
    if (beside) button.setAttribute("aria-expanded", String(shown));
    else button.removeAttribute("aria-expanded");
  }
  function closeDrawer() {
    if ($("#drawer").open) $("#drawer").close();
  }
  function restorePanels() {
    $("#nav-panel").append($("#navigation"));
    $("#details-panel").append($("#details"));
  }

  function onPortKey(event) {
    const port = event.target.closest?.(".port");
    const step = { ArrowRight: 2, ArrowLeft: -2, ArrowDown: 1, ArrowUp: -1 }[event.key];
    if (!port || !step) return;
    event.preventDefault();
    const next = port.closest(".port-grid").querySelector(`[data-port="${Number(port.dataset.port) + step}"]`);
    if (!next) return;
    port.tabIndex = -1;
    next.tabIndex = 0;
    next.focus();
  }
  function onTabKey(event) {
    const tabs = $$("[role=tab]");
    const index = tabs.indexOf(event.target);
    const target = { ArrowRight: index + 1, ArrowLeft: index - 1, Home: 0, End: tabs.length - 1 }[event.key];
    if (index < 0 || target === undefined) return;
    event.preventDefault();
    const tab = tabs[(target + tabs.length) % tabs.length];
    go(state.id, tab.dataset.mode);
    tab.focus();
  }

  const systemDark = matchMedia("(prefers-color-scheme: dark)");
  function applyTheme(theme) {
    const dark = theme ? theme === "dark" : systemDark.matches;
    if (theme) document.documentElement.dataset.theme = theme;
    else delete document.documentElement.dataset.theme;
    $("#theme").setAttribute("aria-label", dark ? "Use light appearance" : "Use dark appearance");
  }
  // Storage can be blocked; the demo then simply follows the system.
  const stored = {
    read: () => {
      try {
        return localStorage.getItem("nettwork-theme");
      } catch {
        return null;
      }
    },
    write: (theme) => {
      try {
        if (theme) localStorage.setItem("nettwork-theme", theme);
        else localStorage.removeItem("nettwork-theme");
      } catch {
        // Nothing to do: the choice lasts until reload.
      }
    },
  };
  function toggleTheme() {
    const dark = (document.documentElement.dataset.theme ?? (systemDark.matches ? "dark" : "light")) === "dark";
    const next = dark ? "light" : "dark";
    const theme = (next === "dark") === systemDark.matches ? null : next;
    stored.write(theme);
    applyTheme(theme);
    announce(`${next} appearance`);
  }

  function bind() {
    document.addEventListener("click", (event) => {
      const names = Object.keys(actions);
      const target = event.target.closest(names.map((name) => `[data-${name}]`).join());
      const name = target && names.find((entry) => entry in target.dataset);
      if (name) actions[name](target.dataset[name]);
    });
    document.addEventListener("keydown", (event) => {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        closeDrawer();
        $("#search").focus();
      }
      onPortKey(event);
    });
    $("[role=tablist]").addEventListener("keydown", onTabKey);
    $("#theme").addEventListener("click", toggleTheme);
    systemDark.addEventListener("change", () => applyTheme(stored.read()));
    // The close event can arrive after the drawer was opened again.
    $("#drawer").addEventListener("close", () => !$("#drawer").open && restorePanels());
    $("#drawer").addEventListener("click", (event) => event.target === event.currentTarget && closeDrawer());
    Object.values(narrow).forEach((query) =>
      query.addEventListener("change", () => {
        closeDrawer();
        labelDetailsButton();
      }),
    );
    window.addEventListener("popstate", readHash);
  }

  applyTheme(stored.read());
  if (!/Mac|iP/.test(navigator.platform)) $("#shortcut").textContent = "Ctrl K";
  new window.NettworkSearch({
    objects,
    announce,
    onSelect: (id) => {
      go(id);
      $("#main").focus();
    },
  });
  bind();
  labelDetailsButton();
  readHash();
}
