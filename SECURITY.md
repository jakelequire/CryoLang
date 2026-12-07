# Security policy

## Supported versions

Security fixes go into the newest release, including a pre-release such as
1.0.0-rc.2. Older releases are not patched; upgrade to the newest one.

## What counts

A security issue is one that lets input an attacker controls do harm through
Cryo itself, for example:

- the standard library reading or writing out of bounds, or releasing memory
  twice, on input it accepts: a parser (`json`, `toml`, `yaml`, `url`), the
  HTTP or TLS code, path handling;
- a program that writes no `unsafe` compiling to code that reads freed or
  uninitialised memory in a way the compiler claims to prevent (section 15.5
  of [the language reference](docs/cryo.md) says what 1.0 checks and what it
  does not yet);
- the installers (`install.sh`, `install.ps1`, the MSI and the `.deb`)
  writing outside the directory they install to, or running something they
  downloaded without checking it;
- `cryo fetch` running code from a dependency, or writing outside the
  dependency cache.

A crash of the compiler on a program it is given is a bug, not a security
issue: report it as an issue.

## Reporting one

Report it privately, through this repository's **Security** tab ->
**Report a vulnerability**. Please do not open a public issue for it.

Say what is affected, how to reproduce it (a program, an input, or the steps
of an install), and what happens. You will get an answer within a week, and
a fix, or a plan for one, is published with a release note once it ships.
