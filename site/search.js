"use strict";

/* Search box with a keyboard-driven result list. */
{
  const FIELDS = ["name", "kind", "address", "vlan", "description"];
  const LIMIT = 8;

  window.NettworkSearch = class {
    constructor({ objects, onSelect, announce }) {
      Object.assign(this, { onSelect, announce });
      this.input = document.querySelector("#search");
      this.list = document.querySelector("#search-results");
      this.index = Object.values(objects).map((item) => ({
        item,
        text: [...FIELDS.map((field) => item[field]), ...(item.link?.cables ?? []).map((cable) => cable.id)]
          .filter(Boolean)
          .join(" ")
          .toLowerCase(),
      }));
      this.input.addEventListener("input", () => this.render());
      this.input.addEventListener("focus", () => this.render());
      this.input.addEventListener("keydown", (event) => this.onKeydown(event));
      this.list.addEventListener("pointerdown", (event) => event.preventDefault());
      this.list.addEventListener("click", (event) => this.choose(event.target.closest("[role=option]")?.dataset.id));
      this.input.addEventListener("blur", () => this.close());
    }

    get options() {
      return [...this.list.querySelectorAll("[role=option]")];
    }

    close() {
      this.list.hidden = true;
      this.input.setAttribute("aria-expanded", "false");
      this.input.removeAttribute("aria-activedescendant");
    }

    choose(id) {
      if (!id) return;
      this.input.value = "";
      this.close();
      this.onSelect(id);
    }

    // Exact names and addresses first, then the shortest match.
    matches(query) {
      const rank = ({ item }) => [item.name, item.address].some((value) => value?.toLowerCase() === query);
      return this.index
        .filter(({ text }) => query.split(/\s+/).every((word) => text.includes(word)))
        .sort((a, b) => rank(b) - rank(a) || a.item.name.length - b.item.name.length)
        .map(({ item }) => item);
    }

    render() {
      const query = this.input.value.trim().toLowerCase();
      this.list.replaceChildren();
      if (!query) return this.close();
      const found = this.matches(query);
      found.slice(0, LIMIT).forEach((item, index) => this.list.append(this.option(item, index)));
      const rest = found.length - LIMIT;
      if (!found.length)
        this.list.append(this.note(`Nothing matches “${this.input.value.trim()}”. Try a port, cable or address.`));
      if (rest > 0) this.list.append(this.note(`${rest} more. Keep typing to narrow the list.`));
      this.list.hidden = false;
      this.input.setAttribute("aria-expanded", "true");
      this.activate(found.length ? 0 : -1);
      this.announce(found.length === 1 ? "1 result" : `${found.length} results`);
    }

    option(item, index) {
      const row = document.createElement("li");
      row.id = `result-${index}`;
      row.dataset.id = item.id;
      row.setAttribute("role", "option");
      const name = document.createElement("strong");
      name.textContent = item.name;
      const kind = document.createElement("small");
      kind.textContent = item.address ? `${item.kind}, ${item.address}` : item.kind;
      row.append(name, kind);
      return row;
    }

    note(text) {
      const row = document.createElement("li");
      row.className = "search-note";
      row.setAttribute("role", "presentation");
      row.textContent = text;
      return row;
    }

    activate(index) {
      this.active = index;
      this.options.forEach((option, position) => option.setAttribute("aria-selected", String(position === index)));
      if (index < 0) return this.input.removeAttribute("aria-activedescendant");
      this.input.setAttribute("aria-activedescendant", `result-${index}`);
      this.options[index].scrollIntoView({ block: "nearest" });
    }

    onKeydown(event) {
      if (event.isComposing) return;
      const count = this.options.length;
      const step = { ArrowDown: 1, ArrowUp: -1 }[event.key];
      if (step && count) {
        event.preventDefault();
        this.activate((this.active + step + count) % count);
      } else if (event.key === "Enter") {
        this.choose(this.options[this.active]?.dataset.id);
      } else if (event.key === "Escape" && this.input.value) {
        event.preventDefault();
        this.input.value = "";
        this.close();
      }
    }
  };
}
