# Vertex Blueprint Packages

A Vertex Blueprint Package is a ZIP archive with a .vbp extension. The panel imports and validates packages, chooses the image and allocations, and resolves variables. It sends vNode the resolved installation and application instructions. vNode has no package catalogue and does not receive ZIP archives.

## Package layout

    Minecraft Paper.vbp
    ├── Blueprint.toml
    ├── Scripts/
    │   └── Install.sh
    ├── Configuration/
    │   └── Server.properties
    └── Resources/
        └── README.md

Only Blueprint.toml is mandatory. Files referenced by the manifest must exist under their exact names. Use PascalCase for package files and directories. Archive paths use forward slashes and are case-sensitive for references. The validator rejects ambiguous casing across the archive.

| Section | Fields |
| --- | --- |
| blueprint | Required format = 1, reverse-DNS identifier, name and version. Optional description, author, icon and readme. Icon and README references are under Resources/. |
| environment | Guest image alias, optional architecture and instance_type (container or virtual-machine). The panel maps these to its Incus image source and platform choices. |
| requirements | Suggested memory_mib, storage_mib and vcpus. The panel applies these through ordinary instance configuration. |
| installation | script under Scripts/, shell (default /bin/sh), timeout in seconds (default 600, range 1–3600), assets (referenced files) and optional environment. |
| application | name, optional user and group, executable, arguments, absolute guest working_directory, environment, stop_command and start_automatically (default false). |
| variables.NAME | name, description, type (string, integer or boolean), default, editable (default true), choices and optional integer min and max. Variables with no default require a value. Noneditable variables require a default. |
| network.ports | Named TCP or UDP port declarations. These describe what an app listens on. The panel selects vNode networks and pools and sends them in the [instance networking request](networking.md). |
| menus | Optional ordered list of panel menus. Each entry declares a scope, a name and its items. |

The library accepts metadata-only packages. Resolving a package for provisioning requires an installation, an application, or both. An installation script runs only when vNode executes the resolved result inside its guest. Import, validation, inspection and extraction never run it.

Variable placeholders take the form ${NAME} in executable, arguments, working directory, stop command and environment values. They are substituted once. Application arguments are separate process arguments. The installation script remains byte-for-byte unchanged and receives resolved variables through its guest environment. Variable values can include literal shell syntax or newlines. Installation assets are staged under VNODE_ASSET_DIR and the script starts in that directory.

## Panel menus

Each `[[menus]]` starts a menu. Each following `[[menus.items]]` belongs to that menu.
The panel assigns IDs and preserves declaration order within each scope.
Use `scope = "instance"` for the guest or `scope = "application"` for the
application declared by this package. Application menus require `[application]`.

```toml
[[menus]]
scope = "instance"
name = "System"

[[menus.items]]
type = "readonly"
name = "Kernel release"
script = "Scripts/Kernel.sh"
timeout_seconds = 5
```

See the [complete example with both scopes](../examples/Menus/Blueprint.toml).

| Field | Rules |
| --- | --- |
| `name` | A single line of 1–50 characters. Optional for a separator. |
| `description` | Optional, up to 2,048 characters for menus or 1,000 for items. |
| `type` | One of `input_int`, `input_str`, `select`, `bool`, `slider`, `button`, `label`, `readonly`, `progress`, `badge`, `separator`. |
| `script` | Omit for labels and separators. Every other item requires a file under `Scripts/`. |
| `timeout_seconds` | 1–300 seconds, default 30. |
| `options` | Optional table of JSON-compatible settings for the control. |
| `accent_color` | Optional six hexadecimal digits without a leading #. |
| `confirm`, `destructive` | Booleans, both default to false. Destructive actions require confirmation. |
| `confirmation_msg` | Optional message of up to 500 characters. Requires `confirm = true`. |

Menu scripts must be nonblank UTF-8 text up to 256 KiB each, without NUL bytes.
Multiple items can reference the same script. Each reference counts against
the combined script limit (`Limits::total_bytes`). Keep menu scripts separate
from installation scripts and assets.

Read definitions from `package.manifest().menus` and request each item's source
with `package.menu_script(item)?`. The reader preserves the script text, including
shell variables. Packing, inspecting and resolving never execute it.
`Package::resolve` and `vbp resolve` omit menus and their scripts from vNode instructions.
Existing packages without menus still use format 1. Older readers that reject
unknown fields need an update to import packages declaring menus.

## Package tooling

    cargo run -p vertex-blueprint --bin vbp -- pack 'examples/Minecraft Paper' 'Minecraft Paper.vbp'
    cargo run -p vertex-blueprint --bin vbp -- inspect 'Minecraft Paper.vbp'
    cargo run -p vertex-blueprint --bin vbp -- extract 'Minecraft Paper.vbp' './Extracted Paper'
    cargo run -p vertex-blueprint --bin vbp -- resolve 'Minecraft Paper.vbp' ACCEPT_EULA=true MEMORY_MIB=2048 > provisioning.json

Read the [Minecraft EULA](https://www.minecraft.net/eula) before selecting ACCEPT_EULA=true for the Paper example. Use a new destination for pack and extract. The example ships as both [editable source](../examples/Minecraft%20Paper/Blueprint.toml) and a [ready-to-import archive](../examples/Minecraft%20Paper.vbp). It pins the [Paper build](https://docs.papermc.io/misc/downloads-service/) and verifies its SHA-256 checksum while installing.

Rust callers use Package::read or Package::from_directory with Limits, inspect the Manifest and file list, and pass typed values to Package::resolve. Use Package::new to assemble an archive in memory. The default untrusted archive limits are 32 MiB compressed, 24 MiB unpacked, 8 MiB per file, 64 KiB for the manifest, and 256 archive entries. VBP v1 uses a single ZIP32 archive with stored or deflate compression. The reader rejects unsafe paths, link and special-file entries, duplicates, overlapping entries, and declared or actual size overruns. Extraction creates a new directory under a parent controlled by the caller and writes regular files without restoring modes from the archive. Pack from a source directory controlled by the caller.

## Application identity

```toml
[application]
name = "Minecraft Paper"
user = "minecraft"
group = "minecraft"
executable = "/usr/bin/java"
working_directory = "/opt/minecraft-paper"
arguments = ["-jar", "Server.jar", "nogui"]
```

The installer runs as guest root and must provision accounts and grant access to the working directory. Studio and the CLI never create accounts. The resolver copies user and group unchanged into the application JSON. Use literal guest account names of 1–32 ASCII letters, digits, underscores or hyphens starting with a letter or underscore. Numeric IDs, placeholders and root are rejected.

With a user alone the application uses its primary group. A group requires a user. Missing accounts or a resolved UID or GID of zero fail startup. Omitting both fields retains guest-root execution. The installer remains trusted root code even when the application is unprivileged.
