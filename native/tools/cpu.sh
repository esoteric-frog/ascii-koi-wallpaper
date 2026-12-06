#!/bin/bash
# CPU use of Koi Wallpaper over N seconds (default 60), as % of one core, from the process CPU time
# (not ps's %cpu column, which averages over the process life). Also prints WindowServer's share.
N=${1:-60}
t() { ps -o time= -p "$1" | awk -F'[:.]' '{ if (NF==3) print $1*60+$2+$3/100; else print $1*3600+$2*60+$3+$4/100 }'; }
P=$(pgrep -f "Koi Wallpaper.app/Contents/MacOS/KoiWallpaper" | head -1); W=$(pgrep -x WindowServer)
[ -z "$P" ] && { echo "Koi Wallpaper is not running"; exit 1; }
a=$(t $P); w=$(t $W); sleep "$N"; b=$(t $P); x=$(t $W)
awk -v a="$a" -v b="$b" -v w="$w" -v x="$x" -v n="$N" 'BEGIN { printf "KoiWallpaper %.2f%% of one core, WindowServer %.2f%% (over %d s)\n", (b-a)/n*100, (x-w)/n*100, n }'
