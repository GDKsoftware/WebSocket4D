# Contributing to WebSocket4D

Bug reports, fixes and improvements are welcome. This page explains how the repository is laid
out, how to build and test it, and what a pull request needs. For security issues, follow
[SECURITY.md](SECURITY.md) instead of opening a public issue.

## Layout

The folders in `Source/` are layers: `Core` uses only the RTL, `Socket` uses `Core`, `Tls` and
`Platform` use `Core` and `Socket`, the TLS backends also use `Tls`, and `Client` may use all of
them. Tests mirror that structure, so test units never end
up on a consumer's search path.

```text
Source/
  Core/          protocol: frames, masking, UTF-8, close payload, deflate, zstd, reader,
                 queue (RTL only, no networking; zstd loads libzstd on demand)
  Client/        client, transport, client handshake, URL parsing, mask keys
  Socket/        IWsSocket, IWsSocketFactory, and the Winsock and Linux sockets
  Platform/      IWsPlatform and its implementations, one unit per platform
  Tls/           TLS abstraction: IWsTlsFactory, IWsTlsSession, TWsTlsOptions
    Indy/        default backend on Windows (ships with Delphi)
    TaurusTLS/   OpenSSL 3 backend; the only one on Linux
  WebSocket4D.Defaults.pas
                 TWsDefaults: platform and TLS backend for the target; in no package
Tests/
  Core/, Client/, Socket/, Tls/, Tls/Indy/
                 DUnitX fixtures, one <Unit>.Test.pas per unit, mirroring Source/
                 (WebSocket4D.Client.TlsServer.Test.pas, which needs Indy's TLS server,
                 is listed for Windows only);
                 WebSocket4D.Tests.dpr is the console runner
  Autobahn/      Autobahn|Testsuite conformance client and its configuration
Samples/
  EchoBench/     local test server, functional checks and throughput benchmark
  DiscordHello/  live gateway: zlib-stream (-zstd for zstd-stream), Hello, heartbeats, ACKs
                 (TaurusTLS; -indy for the platform's default backend, Indy on Windows)
packages/        runtime packages: WebSocket4D (Core, Socket, Platform, Tls, Client, and
                 Tls/Indy on Windows) and WebSocket4D.TaurusTLS (Tls/TaurusTLS)
GDK.WebSocket4D.dspec
                 DPM package spec; builds packages/WebSocket4D.dproj
```

A new unit in `Source/` also goes into its package: add it to the `contains` clause of the
`.dpk` and as a `DCCReference` in the `.dproj` (the IDE does both when you add the unit to the
package). A unit for one platform goes inside the `{$IFDEF}` block of that platform in the
`.dpk` and in the `.dpr` files. `WebSocket4D.Defaults` is the exception: it is in no package. The `.dspec` picks up every `.pas` file in the folders it lists, so it only needs a
change when you add a folder.

[coding-rules.md](coding-rules.md) has the rules that go with this structure, including where
code for one platform may go.

## Build and test

The library is tested with RAD Studio 13 (37.0) only. It builds for Win32, Win64 and Linux64; the
test project targets Win64 and Linux64 and needs DUnitX for those platforms. If you make it work on 10.3 to 12, say which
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

Before a pull request that adds or removes units, also build both packages for Win32, and the
`WebSocket4D` package for Linux64 if you have a Linux SDK (see [Linux](#linux)).

The samples end up in `bin\Win64\Release`. `EchoBench.exe` runs the functional checks and the
benchmark. `DiscordHello.exe 2` waits for two heartbeat ACKs from the live gateway over TaurusTLS,
which needs TaurusTLS 1.0.11.53 from GetIt and the OpenSSL 3 DLLs next to the executable. Add
`-indy` to use the platform's default backend instead, which on Windows is Indy (with the OpenSSL
1.0.2 DLLs) and on Linux TaurusTLS, or `-zstd` to use zstd-stream instead of zlib-stream (with
`libzstd.dll`).

Do not commit binaries: DLLs, executables and build output are ignored on purpose.

### Linux

The test project, DiscordHello, EchoBench and AutobahnClient also build for Linux64. Building
needs the Linux platform of RAD Studio and a Linux 64-bit SDK, which the SDK Manager creates from
a machine or WSL distribution that runs PAServer. On Linux the tests use the TaurusTLS backend,
so TaurusTLS's `Source` folder must be on the Linux64 library path. Five tests are left out there:
the Indy loader tests and the two client tests that need Indy's TLS server, all of which are
Windows only.

To build the tests, run this from a RAD Studio command prompt in the repository root:

```bat
msbuild Tests\WebSocket4D.Tests.dproj /t:Build /p:Config=Release /p:Platform=Linux64
```

The tests need the distribution's OpenSSL 3 and zstd libraries, which Ubuntu installs by default.
To run them, open the repository folder in WSL or copy the binary to the Linux machine, and run:

```sh
./bin/Linux64/Release/WebSocket4D.Tests
```

As on Windows, the DUnitX summary should report no failures and no errors.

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
