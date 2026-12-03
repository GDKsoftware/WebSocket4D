# Contributing to WebSocket4D

Bug reports, fixes and improvements are welcome. This page explains how the repository is laid
out, how to build and test it, and what a pull request needs. For security issues, follow
[SECURITY.md](SECURITY.md) instead of opening a public issue.

## Layout

The folders in `Source/` are layers: `Core` uses only the RTL, `Tls` uses `Core`, the TLS backends
use both, and `Client` may use all of them. Tests mirror that structure, so test units never end
up on a consumer's search path.

```text
Source/
  Core/          protocol: frames, masking, UTF-8, close payload, deflate, zstd, reader,
                 queue (RTL only, no networking; zstd loads libzstd.dll on demand)
  Client/        client, transport, client handshake, URL parsing, mask keys
  Tls/           TLS abstraction: IWsTlsFactory, IWsTlsSession, TWsTlsOptions
    Indy/        default backend (ships with Delphi)
    TaurusTLS/   optional OpenSSL 3 backend
Tests/
  Core/, Client/, Tls/Indy/
                 DUnitX fixtures, one <Unit>.Test.pas per unit, mirroring Source/;
                 WebSocket4D.Tests.dpr is the console runner
  Autobahn/      Autobahn|Testsuite conformance client and its configuration
Samples/
  EchoBench/     local test server, functional checks and throughput benchmark
  DiscordHello/  live gateway: zlib-stream (-zstd for zstd-stream), Hello, heartbeats, ACKs
                 (TaurusTLS; -indy for the default backend)
packages/        runtime packages: WebSocket4D (Core, Tls, Tls/Indy, Client) and
                 WebSocket4D.TaurusTLS (Tls/TaurusTLS)
GDK.WebSocket4D.dspec
                 DPM package spec; builds packages/WebSocket4D.dproj
```

A new unit in `Source/` also goes into its package: add it to the `contains` clause of the
`.dpk` and as a `DCCReference` in the `.dproj` (the IDE does both when you add the unit to the
package). The `.dspec` picks up every `.pas` file in the folders it lists, so it only needs a
change when you add a folder.

[coding-rules.md](coding-rules.md) has the rules that go with this structure.

## Build and test

The library is tested with RAD Studio 13 (37.0) only. It builds for Win32 and Win64; the test
project targets Win64 and needs DUnitX for Win64. If you make it work on 10.3 to 12, say which
version you built and tested with, and keep RAD Studio 13 working.

The tests load real DLLs, so put these next to `bin\Win64\Release\WebSocket4D.Tests.exe` first.
Check the SHA-256 of each zip before you unpack it (`certutil -hashfile <zip> SHA256`):

| DLLs | Download | SHA-256 of the zip |
|---|---|---|
| `libzstd.dll` (folder `dll` in the zip) | `zstd-v1.5.7-win64.zip` from the [zstd v1.5.7 release](https://github.com/facebook/zstd/releases/tag/v1.5.7) | `ACB4E8111511749DC7A3EBEDCA9B04190E37A17AFEB73F55D4425DBF0B90FAD9` |
| `libeay32.dll`, `ssleay32.dll` (OpenSSL 1.0.2u, for the Indy TLS backend tests) | `openssl-1.0.2u-x64_86-win64.zip` from [IndySockets/OpenSSL-Binaries](https://github.com/IndySockets/OpenSSL-Binaries) | `CF6D525DBD75997C7F8F715B77AD5D7171912603730C03EF56ABA7BF2058314D` |

Then build everything and run the tests from the repository root:

```bat
build.bat
```

`build.bat` builds the project group for Win64 and the samples for Win32, then runs the unit
tests. It calls `rsvars.bat` from the default RAD Studio install folder; if yours is installed
elsewhere, change that line locally. The run ends with a DUnitX summary, which should report no
failures, no errors and no leaks.

The project group starts with the two runtime packages, so `build.bat` needs TaurusTLS 1.0.11.53
from GetIt, as the DiscordHello sample does. Building a package writes its BPL and DCP to the RAD
Studio folders under `Public\Documents\Embarcadero\Studio\37.0`, as the IDE does.

Before a pull request that adds or removes units, also build both packages for Win32.

The samples end up in `bin\Win64\Release`. `EchoBench.exe` runs the functional checks and the
benchmark. `DiscordHello.exe 2` waits for two heartbeat ACKs from the live gateway over TaurusTLS,
which needs TaurusTLS 1.0.11.53 from GetIt and the OpenSSL 3 DLLs next to the executable. Add
`-indy` to use the Indy backend instead (with the OpenSSL 1.0.2 DLLs), or `-zstd` to use
zstd-stream instead of zlib-stream (with `libzstd.dll`).

Do not commit binaries: DLLs, executables and build output are ignored on purpose.

## Autobahn|Testsuite

Changes to frame parsing, the handshake, the close handshake or compression should also pass the
Autobahn|Testsuite, the standard WebSocket conformance suite. It is a submodule in
`Tests/Autobahn/autobahn-testsuite`, so run `git submodule update --init` after cloning. The suite
needs Python 2, so it runs in Docker.

Start the test server:

```bat
docker run -d --rm -v "%CD%\Tests\Autobahn\config:/config" -v "%CD%\Tests\Autobahn\reports:/reports" -p 9001:9001 --name ws4d-fuzzingserver crossbario/autobahn-testsuite
```

Run the client against it:

```bat
bin\Win64\Release\AutobahnClient.exe
```

Stop the server:

```bat
docker stop ws4d-fuzzingserver
```

The report lands in `Tests/Autobahn/reports/clients/index.html`; compare it with the result in
the [README](README.md#conformance). If a few cases report "Connect timed out",
that is Docker's port forwarding under load: rerun them, or only their group, through `cases` in
the configuration.

## Pull requests

Open pull requests against `main`. Keep a pull request to one change, because a refactoring and a behaviour change are easier to
review apart. Describe what changed, why, and how you tested it, and for a bug fix include the
case that failed before.

Before you open it, check that `build.bat` succeeds with **no hints and no warnings**, that all
tests pass without leaks, and that new behaviour has tests; a fixed bug needs a test that failed
before the fix. If you changed frame parsing, the handshake, the close handshake or compression,
mention the Autobahn result. Finally, check that the README and `docs/ARCHITECTURE.md` still
describe what the code does.

## Code style

Match the code around your change. [coding-rules.md](coding-rules.md) covers the structure of the
library and the places where the hot path may work differently; everywhere else, the style is
as follows.

Write identifiers, comments and exception messages in English. Use `const` on parameters, and
declare locals inline (`const X = ...`, `var Y := ...`) where they are first needed. Give a
condition a name by putting the comparison in a well-named Boolean before the `if`. Use scoped
enums with qualified values (`TWsState.Open`), and give every `case` over an enum an `else`.
Build strings that contain values with `Format`, and use constants instead of repeating a
literal.

Put `begin` on its own line and `begin`/`end` around the body of every loop, and list one unit per
line in a `uses` clause. Do not use `with`, global routines, or `initialization` and
`finalization` sections. Prefer small private methods to nested routines, and guard clauses to
deep nesting. Raise the exception classes from `WebSocket4D.Exceptions`.

Tests use DUnitX, with one fixture per unit in `Tests/`, mirroring `Source/`. Name tests
`Method_Scenario_ExpectedResult`, and use `[TestCase]` for variants of one test.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/), for example
`fix: websocket4d reject masked server frames`. Mark a breaking change with a `BREAKING CHANGE:`
footer that says how to migrate.

## Licence

By contributing, you agree that your contribution is released under the project's
[MIT License](LICENSE).
