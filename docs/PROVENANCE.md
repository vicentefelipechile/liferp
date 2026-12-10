# Provenance and third-party dependencies

## LifeRP

LifeRP is an independent implementation written for Mapping Latam. The project deliberately avoids copying DarkRP code, renamed snippets, assets, UI, translations or 1:1 behavior implementations. Compatibility with DarkRP internals is not a goal.

The planning document references a fixed DarkRP revision to describe behavior, module boundaries and operational problems. That reference is evidence for decisions only; its source files are not vendored, required or called at runtime.

Development rules:

- Implement from requirements, invariants and use cases.
- Keep gameplay APIs under `LifeRP.<Module>.<Function>`.
- Do not add hidden compatibility layers that emulate another gamemode's internals.
- Record external dependencies and their licenses.
- Keep personal data, credentials and Mapping Latam operational profiles out of the repository.

## CAMI

Permissions are delegated to CAMI (`glua/CAMI`, MIT) and a CAMI-compatible admin mod. CAMI is **not** included in this repository or in LifeRP packages. Server operators install it separately and are responsible for its version and license compliance.

LifeRP only:

- Registers privileges through the public CAMI API.
- Queries `CAMI.PlayerHasAccess` asynchronously for panel actions.
- Accepts CAMI's synchronous answer where an immediate hook decision is required.
- Falls back to GMod's built-in admin groups only when CAMI is absent, so a server can still boot and be repaired.

LifeRP does not ship an internal admin-grant database, usergroups or a second permission hierarchy.

## Loretta

`Loretta.CodeAnalysis.Lua` (MIT, LorettaDevs) is used as a build-time GLua parser/validator in `tools/LorettaCheck`. It is fetched through NuGet and is not bundled with the runtime gamemode. No Loretta-generated gamemode code is part of this pilot. See [LORETTA.md](LORETTA.md).

## Engine APIs

Standard Garry's Mod APIs used by the project include hooks, entities, `sql`, `net`, Derma, `util`, `file`, `timer`, `ents`, `weapons`, `player` and `chat`. These are engine facilities, not DarkRP code.

## Assets

Pilot item models are stock Garry's Mod/HL2 model paths. No third-party textures, icons, sounds or map assets are bundled. If future content is added, record its source, author, license and Workshop/GMA requirements in this file before shipping.

## License

LifeRP is MIT licensed. The third-party dependencies retain their own terms. Do not add a dependency without documenting it here and verifying that its license is compatible with the distribution.
