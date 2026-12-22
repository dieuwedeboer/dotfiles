# shellcheck shell=bash
# Load the Monarchy library. Sourced from install.sh.

_monarchy_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/monarchy" && pwd)
# First: every line below speaks in the voice it sets, and monarchy_log
# formats its stdout copy with its escapes.
# shellcheck source=monarchy/ui.sh
source "$_monarchy_dir/ui.sh"
# shellcheck source=monarchy/common.sh
source "$_monarchy_dir/common.sh"
# shellcheck source=monarchy/users.sh
source "$_monarchy_dir/users.sh"
# shellcheck source=monarchy/blacklist.sh
source "$_monarchy_dir/blacklist.sh"
# shellcheck source=monarchy/prefix.sh
source "$_monarchy_dir/prefix.sh"
# shellcheck source=monarchy/overlay.sh
source "$_monarchy_dir/overlay.sh"
# shellcheck source=monarchy/pacman.sh
source "$_monarchy_dir/pacman.sh"
# shellcheck source=monarchy/pkgbuild.sh
source "$_monarchy_dir/pkgbuild.sh"
# shellcheck source=monarchy/update.sh
source "$_monarchy_dir/update.sh"
# shellcheck source=monarchy/packages.sh
source "$_monarchy_dir/packages.sh"
# shellcheck source=monarchy/sessions.sh
source "$_monarchy_dir/sessions.sh"
# shellcheck source=monarchy/portals.sh
source "$_monarchy_dir/portals.sh"
# shellcheck source=monarchy/privilege.sh
source "$_monarchy_dir/privilege.sh"
# shellcheck source=monarchy/settings.sh
source "$_monarchy_dir/settings.sh"
# shellcheck source=monarchy/plugins.sh
source "$_monarchy_dir/plugins.sh"
# shellcheck source=monarchy/user.sh
source "$_monarchy_dir/user.sh"
# shellcheck source=monarchy/sddm.sh
source "$_monarchy_dir/sddm.sh"
# shellcheck source=monarchy/greetd.sh
source "$_monarchy_dir/greetd.sh"
# shellcheck source=monarchy/splash.sh
source "$_monarchy_dir/splash.sh"
# shellcheck source=monarchy/boot-loader.sh
source "$_monarchy_dir/boot-loader.sh"
unset _monarchy_dir
