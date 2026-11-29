# with-swap [gigabytes] [--] command…
#
# Runs a command with a temporary swap file and removes the file afterwards, however the command ends.
# For builds that need more memory than the machine has: compiling Rust (omp's native part, for one)
# typically wants 8 to 16 GB beyond the MacBook's 15 GB. Default 16.
#
#   with-swap sudo nixos-rebuild switch --impure --flake .#macbook-pro --max-jobs 1
#   with-swap 8 -- cargo build --release
size=16
case "${1:-}" in
  '' | *[!0-9]*) ;;
  *) size=$1; shift ;;
esac
[ "${1:-}" != "--" ] || shift
if [ $# -eq 0 ]; then
  echo "with-swap [gigabytes] [--] command…   (a temporary swap file for the length of the command; default 16)" >&2
  exit 2
fi

# Left behind by a run that was cut off (a power cut, a kill -9): not in use, so safe to clear.
for old in /var/swap-on-demand.*; do
  [ -e "$old" ] || continue
  swapon --show=NAME --noheadings | grep -qxF "$old" || sudo rm -f "$old"
done

free=$(df --output=avail -BG /var | tail -n 1 | tr -dc '0-9')
if [ "$free" -lt $((size + 10)) ]; then
  echo "with-swap: /var has ${free} GB free; a ${size} GB swap file would leave too little" >&2
  exit 1
fi

file=/var/swap-on-demand.$$
cleanup() {
  sudo swapoff "$file" 2>/dev/null || true
  sudo rm -f "$file"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

sudo fallocate -l "${size}G" "$file"
sudo chmod 600 "$file"
sudo mkswap -q "$file"
sudo swapon "$file"
echo "with-swap: ${size} GB of swap for the length of this command" >&2

"$@"
