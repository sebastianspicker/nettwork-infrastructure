<!-- markdownlint-disable MD013 -->

# Nettwork

> **Archived proof of concept.** This repository is no longer maintained and is provided "as is", without warranty or support. It shows that network inventory, cabling, racks and IP address management for a small organisation can be done with open-source software on iPhone, iPad and Mac, instead of buying a commercial DCIM or IPAM product. **Alternatives:** [NetBox](https://github.com/netbox-community/netbox), [Nautobot](https://github.com/nautobot/nautobot), [phpIPAM](https://phpipam.net/). See [Alternatives](#alternatives).

Network inventory, cabling, racks, and IP address management.

Nettwork helps you document what is in a network, where it lives, and how it
connects. It brings equipment inventory, cable paths, racks, floor plans, IP
address management (IPAM), and work orders into a SwiftUI app for iPhone, iPad,
and Mac.

> _Claude was used to polish and proof-read the code and documentation of this repository._

<details>
<summary>Status and limitations</summary>

Archived proof of concept. Nettwork shows that network inventory, cabling, racks and
IP address management for a small organisation can be done with open-source software on
iPhone, iPad and Mac, instead of buying a commercial DCIM or IPAM product. It is no longer
maintained and is provided "as is". The source is a template to review and adapt, rather
than a ready-to-deploy management product. Review and test it before reuse; responsibility
for adapting it lies with you. The browser demo uses sample
data; the default native app needs an organization-provided CloudKit
workspace, configuration and access policies.

**Disclaimer.** The demo does not validate a production workspace, its
access controls or its data. Check synchronization, permissions and recovery
in your own environment before relying on it, and take responsibility for
the inventory and operational decisions you make from it.

</details>

The native app requires an organization-provided CloudKit workspace and
configuration. This repository contains the source and a separate browser demo
with sample data. A default native build opens without a connected workspace;
it is not a ready-to-deploy installation.

[Try the live demo](https://sebastianspicker.github.io/nettwork-infrastructure/) ·
[Screenshot tour](#screenshot-tour) ·
[Build the app](#build-the-native-app) ·
[Configuration](docs/CONFIGURATION.md) ·
[Contributing](CONTRIBUTING.md)

## What it covers

- Browse equipment and ports by location, with racks and floor plans for context.
- Follow physical connections from an endpoint through outlets, panels, and switches.
- Document prefixes, addresses, VLANs, and routing contexts.
- Plan changes through work orders, resource reservations, and audit records.
- Scan asset labels on iOS, enter them manually on macOS, and generate PDF labels.
- Review CSV imports and archive restores before activating them in an empty workspace.

Configured native builds use CloudKit for shared workspace state and SwiftData
for the local mirror and pending changes. See the
[architecture guide](docs/ARCHITECTURE.md) for the data model, authorization,
and synchronization behavior.

```mermaid
flowchart LR
    Demo[Browser demo with sample data] --> Explore[Explore inventory and connections]
    Native[Configured native app] --> Local[Local workspace mirror]
    Local <--> Cloud[Organization CloudKit workspace]
    Native --> Work[Document assets and plan work orders]
```

The browser demo and the organization's native workspace are separate. The
demo is a way to explore the interface without connecting production data.

## Try the browser demo

Open the [live demo](https://sebastianspicker.github.io/nettwork-infrastructure/) to explore
the sample workspace. It needs no Apple account or native build.

To run the same demo locally, start a server from the repository root with
Python 3:

```sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory site
```

Open <http://127.0.0.1:4173/>. Browse the location tree, select an object, switch
between the five views, and follow a connection path. Every connected port of the
sample switch has its own path. Changes to work orders stay in browser memory and
reset when you reload; the browser only remembers a light or dark choice.

Search by port, device, cable label such as `HORIZ-4B-017`, VLAN, or the sample
address `10.42.120.17`. Use the arrow keys to move through matches, Enter to select
one, and Escape to clear the search. The arrow keys also move between ports.

The demo is maintained separately from SwiftUI. Its inventory, connection
status, event history, and work orders are bundled examples, with no live
network discovery, backend, or CloudKit connection.

## Screenshot tour

These are captures of the **browser demo with sample data**, not the native
app or a live network. Open an image to see it at full size.

### Explore a location

The overview shows used rack space, the state of every switch port, and open
work, alongside the location tree and the details of the selected object.

![Browser demo overview with rack space, a 48-port grid, open work, and the location tree](docs/screenshots/demo-overview.png)

### Inspect the rack

The physical view draws the rack to scale, front and rear, so you can relate a
port to its device, its rack unit, and the neighboring hardware.

![Browser demo physical view showing the port grid and a rack elevation drawn to scale](docs/screenshots/demo-physical.png)

### Read the address space

The logical view maps every address of the sample prefix and marks the one the
selected object uses.

![Browser demo logical view showing assigned, reserved, and free addresses of a prefix](docs/screenshots/demo-logical.png)

### Follow a cable path

Trace a sample desk connection through its outlet, patch panel, and switch
port, with the label, type, and length of every cable.

![Browser demo trace from a desk through an outlet and patch panel to a switch](docs/screenshots/demo-trace.png)

### Use a smaller screen

On a phone the cable path runs from top to bottom, and the location tree and
details open as panels.

<!-- markdownlint-disable-next-line MD033 -->
<img src="docs/screenshots/demo-mobile.png" alt="Browser demo cable path in a narrow mobile viewport" width="390">

## Build the native app

You need macOS, full Xcode with the iOS 18 and macOS 15 SDKs or newer, Swift 6,
and XcodeGen 2.46 or newer. From the repository root:

```sh
make generate
open Nettwork.xcodeproj
```

Choose `Nettwork macOS` to run on Mac or `Nettwork` for an iOS Simulator.
To try the app offline with a workspace stored on the device, choose
`Nettwork Alpha Local` (iOS) or `Nettwork macOS Alpha Local` instead; see
[Alpha Local runtime](docs/CONFIGURATION.md#alpha-local-runtime).
`project.yml` defines the targets and settings; regenerate the project after
changing it. The generated `.xcodeproj` is ignored by Git.

To run the local CI checks, install Node.js 22.13 or newer and the additional
tools listed in [Development](docs/DEVELOPMENT.md), then run:

```sh
npm ci --ignore-scripts --no-audit --no-fund
make verify-source
make verify-package
make verify-native
```

The native gate builds the macOS and iOS Simulator apps without signing. These checks do not require a production CloudKit setup.

## Connect an organization workspace

The default identifiers use `com.example`; no developer team or production
provider is supplied. Running against a real workspace requires registered
bundle IDs, signing, a CloudKit container and schema, storage locations,
access policies, and a configuration provider compiled into the app.

Start with [Production configuration](docs/CONFIGURATION.md). This integration
requires application code as well as build settings. An `.env` file alone does
not configure the app, and an unconfigured startup does not create a usable
local workspace; only the Alpha Local configuration does.

## Repository guide

| Path | Contents |
| --- | --- |
| `NettworkApp/` | SwiftUI screens, app composition, and Apple-platform adapters |
| `Packages/NettworkCore/` | Swift libraries for the model, changes, persistence, sync, content safety, transfer, feature contracts, and production workspace services |
| `site/` | Static browser demo and sample data |
| `Design/Brand/` | Mark, wordmark, palette, and asset generation rules |
| `scripts/` | Validation, icon generation, and benchmark tools |

## Documentation

- [Development](docs/DEVELOPMENT.md): setup, commands, tests, and CI.
- [Architecture](docs/ARCHITECTURE.md): modules, data flows, and extension points.
- [Production configuration](docs/CONFIGURATION.md): organization integration and deployment checks.
- [NettworkCore](Packages/NettworkCore/README.md): library products and compatibility contracts.
- [Performance](docs/PERFORMANCE.md): dated local measurements and their limits.
- [Brand assets](Design/Brand/README.md): icon and color maintenance.
- [Contributing](CONTRIBUTING.md): reporting problems and preparing changes.
- [Security](SECURITY.md): sensitive reports and configuration handling.

## Alternatives

Nettwork is archived. These projects are maintained and cover related ground.

| Project | What it is | Type | Link |
| --- | --- | --- | --- |
| NetBox | IPAM and DCIM source of truth | open source | [GitHub](https://github.com/netbox-community/netbox) |
| Nautobot | Network source of truth and automation | open source | [GitHub](https://github.com/nautobot/nautobot) |
| phpIPAM | Web IP address management | open source | [phpipam.net](https://phpipam.net/) |

## License

[MIT](LICENSE).

## Repository naming

The repository is now [`nettwork-infrastructure`](https://github.com/sebastianspicker/nettwork-infrastructure), previously `nettwork`. The product name and existing runtime, package, and data identifiers remain unchanged. The demo is at [the new Pages address](https://sebastianspicker.github.io/nettwork-infrastructure/).
