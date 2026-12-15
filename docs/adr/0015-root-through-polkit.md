# Root through one polkit authorisation per run

A Monarchy run that has a desktop asks for root once, in Omarchy's polkit
dialog, and holds it in `monarchy-root` until the run ends. Every `sudo` the
run makes -- Monarchy's own, `omarchy-update`'s, its migrations', paru's and
makepkg's -- reaches that helper through a `sudo` shim first on `PATH`. A TTY,
SSH, or a box without the helper installed yet keeps using `sudo` in the
terminal as before.

## Why

`sudo` waits on a terminal. A run without one -- the Omarchy menu's update, an
agent driving `monarchy-update` -- either fails at the first `sudo` or, under
a pseudo-terminal, sits on a password prompt nobody can see. On 1 December
2026 a run did exactly that inside `omarchy-update`'s own `script` pty, after
the local packages had landed 4.6.0rc1 and before the system upgrade, and the
shell crash-looped on the half-upgraded tree.

A graphical askpass would fix the hang, but sudo's cached credential belongs
to one tty or one parent process: Omarchy's update re-runs itself in a new
pty and asks again, and without a tty every child asks again. It also means a
second password dialog that is not Omarchy's. Omarchy's dialog is a polkit
agent, which checks the password itself and never hands it to the caller, so
it cannot sit in front of `sudo`. The privileged work has to go through
polkit instead.

## Decision

- `pkexec /usr/lib/monarchy/monarchy-root` once, at the start of the run.
  `monarchy/org.monarchy.root.policy` gives it its own action
  (`org.monarchy.root`, `auth_admin`, no keep) so the dialog says Monarchy,
  and the run asks the shell's `omarchy.polkit expect` to label it.
- The helper listens on a socket in root-owned `/run/monarchy-root`, owned by
  and readable only by the invoking user. A request must come from that uid
  (`SO_PEERCRED`) and carry the token the run passed on the helper's stdin.
  The command runs with the caller's own stdin, stdout and stderr (passed
  over the socket), its working directory, sudo's `env_reset` environment and
  `secure_path`, and its exit status comes back.
- The helper exits when the run's shell does (a pidfd on it) or on an
  explicit stop. Not when its stdin closes: the run's shell closes that pipe
  whenever it execs. A killed run leaves no root
  process behind; that was the reason a temporary `NOPASSWD` drop-in was
  refused (`monarchy_sudo_hold`).
- AUR builds still never see a held authorisation. Before the AUR pass the
  helper is stopped and proved stopped (its socket is gone), and the shim
  then gives each of their `sudo` calls a `pkexec` of its own. The boot check
  after it does the same.

## Considered

- **Graphical `SUDO_ASKPASS` under a pty.** Smallest change; one dialog for
  Monarchy, another for each nested pty, none of them Omarchy's.
- **`run0` with a polkit rule granting `auth_admin_keep`.** Less code, but
  the rule loosens authorisation for every caller of that action system-wide,
  whether the keep covers child processes was not established, and `run0`'s
  environment and tty handling differ from `sudo`'s.
- **A temporary `NOPASSWD` sudoers drop-in.** Outlives a killed run.

## Consequences

- While a run is live, any process of the invoking user that can read the
  token from a run process's environment can run commands as root. That is
  the same reach a cached sudo credential gives a process on the same tty,
  and it ends with the run.
- The shim covers the `sudo` forms its callers use (a command, `-n`, `-v`,
  `-k`, `-E`, `--preserve-env`, `-u`). Anything else falls through to the
  real `sudo`, which on a run without a terminal fails rather than hangs.
- The `privilege` unit installs the helper, the shim and the policy. The
  first run on a box installs them with `sudo`; every run after that asks
  through polkit.
- With the Omarchy shell down there is no agent. The run says so and stops
  before changing anything; a terminal run gets past it. `polkit-kde-agent`
  was the other way past it until Plasma was removed on 15 December 2026.
