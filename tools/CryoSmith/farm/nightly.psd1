# The nightly CryoSmith farm, as scripts/smith-farm-nightly.ps1 runs it.
# Paths are absolute, or relative to the repository's root.
@{
    # How long batches start for; a batch is never cut short.
    Hours        = 6

    # The seeds, first and last.  A farm started again over the same
    # findings directory skips what its farm.log holds, so each night
    # carries on where the last stopped.
    FirstSeed    = 1
    LastSeed     = 100000000

    # Generation options, after `--`.
    Generation   = @('--swarm')

    # The compiler's interpreter as a configuration of its own.
    Interpret    = $true

    # The compiler under test's `cryo fmt` laying each program out again
    # from a disturbed layout, built as a configuration of its own.
    Format       = $true

    # The reference compilers built and run beside the compiler under test.
    References   = @('bin/cryo.exe')

    # Crash-fuzzer mutations per batch; 0 runs none.
    Mutations    = 0

    # The Linux arm.  LinuxFromSelfhost takes it from the copy of this
    # checkout that selfhost-check's Linux arm runs from inside WSL: that
    # copy's stage-3 compiler and its stdlib, so the arm tests the compiler
    # as the last selfhost-check run here built it.  The farm refuses to
    # start when that compiler does not run.  Otherwise LinuxCompiler and
    # LinuxStdlib name a Linux compiler and its stdlib by their paths inside
    # WSL; all three empty or off leaves the arm out.
    LinuxFromSelfhost = $true
    LinuxCompiler = ''
    LinuxStdlib   = ''

    # Each build's, run's and interpretation's memory cap, in MiB.
    MemoryCap    = 4096

    # Where the farm works and what it keeps.  Outside the repository: the
    # findings outlive every checkout.
    Work         = '%LOCALAPPDATA%/cryo-smith-farm/work'
    Findings     = '%LOCALAPPDATA%/cryo-smith-farm/findings'

    # The host file the farm reads from the findings directory, written
    # there when it is missing: the commit the farm stays under, the commit
    # it stops at, what one job is counted as (the memory cap) and the most
    # its jobs hold together.
    FarmHost     = @(
        'ceiling 44 GiB'
        'hard-limit 52 GiB'
        'per-job 4 GiB'
        'cap 16 GiB'
    )
}
