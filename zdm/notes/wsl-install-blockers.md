# Installing ZDM 26.1 on Ubuntu (WSL2) — an unsupported platform

Oracle ships ZDM for Oracle Linux. `zdminstall.sh` performs RPM-based OS and package
checks that cannot succeed on Ubuntu regardless of whether the software is present.

This is not a recommendation to run ZDM this way — it is unsupported and should never be
done for a production migration. It is documented because working out *why* each check
failed required reading the installer, and because the same reasoning applies whenever an
Oracle tool's platform gate is stricter than its actual runtime requirements.

Consolidated fixes: [`../patches/wsl_fixes.sh`](../patches/wsl_fixes.sh)

---

## The blockers, in the order they surfaced

### 1. `dash` vs `bash`
On Ubuntu `/bin/sh` is `dash`, not `bash`. The installer uses bash-only constructs.
Invoke explicitly: `bash ./zdminstall.sh ...` rather than `./zdminstall.sh` or `sh`.

### 2. Argument names are not what you would guess
```
Invalid option 'zdmbase=<path>/zdmbase'
```
The parameter is `oraclebase`, not `zdmbase`, and the `-zdm` flag is **required** despite
appearing under "Optional Parameters". Correct invocation:

```bash
bash ./zdminstall.sh setup \
  oraclehome=/path/to/zdmhome \
  oraclebase=/path/to/zdmbase \
  ziploc=/path/to/V1055491-01.zip \
  -zdm
```

`ziploc` must point at the **downloaded media zip**, not at a path you assume it unpacks to.

Lesson: `setup -help` gives the authoritative argument list. Read it before guessing.

### 3. Missing `/etc/system-release`
The installer reads this file to identify the OS. Ubuntu has no such file — it uses
`/etc/os-release`. Create one declaring an Oracle Linux release.

### 4. `Package expect is not installed` — despite `expect` being installed
```
$ which expect
/usr/bin/expect
$ expect -v
expect version 5.45.4
   ...yet the installer still reports it missing
```

`checkInstalledPackage()` runs `rpm -q <package>` and greps for "not installed". On a
dpkg system `rpm` is absent or returns nothing useful, so **every** package check fails
no matter what is installed. The function is patched to rely on its own `which` test:

```bash
function checkInstalledPackage() {
    packageName=$1
    which $packageName > /dev/null 2>&1 || return 1
#    output=`$rpmCmd -q $packageName | $grepCmd "not installed"`
#    if [ "$output" != "" ]; then
#        return 1
#    fi
    return 0;
}
```

### 5. Library-only packages have no binary to find
Once the check falls back to `which`, packages that ship libraries rather than
executables — `glibc-devel`, `libnsl`, `ncurses-libs` — can never pass, because there is
no binary of that name to locate. Two steps: install the Debian equivalents
(`libc6-dev`, `libnsl-dev`, `libncurses6`), then place a trivial always-succeeding
executable of each RPM name on `PATH` so the check resolves.

This is the crux of the whole exercise. The dependencies genuinely are satisfied; only
the *detection mechanism* is platform-specific. Faking the detection is defensible;
faking a dependency that is actually absent would not be.

### 6. Hostname case mismatch
ZDM writes paths using the hostname in one case and reads them in another
(`HOSTNAME` vs `hostname` — visible in the log path `zdmbase/crsdata/<lowercase-host>/...`
alongside the uppercase log prefix). Resolved with a symlink so both spellings resolve.

---

## Verifying it actually worked

Installation succeeding is not the same as ZDM working. The proof is a completed
migration — job 8, `Current status: SUCCEEDED`, in
[`../evidence/job8_phases.txt`](../evidence/job8_phases.txt).

One residual effect worth noting: CPAT reported only 2992 MB available and recommended
8 GB. WSL's default memory allocation is a fraction of the host's. Raise it via
`.wslconfig` if running CPAT for real.
