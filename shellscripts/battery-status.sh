#!/usr/bin/env bash
set -u

if [[ ${1:-} == --monitor ]]; then
    battery=/sys/class/power_supply/BAT0
    if [[ ! -r "$battery/status" || ! -r "$battery/capacity" ]]; then
        echo 'Battery BAT0 not found.' >&2
        exit 1
    fi
    for ((sample=1; sample<=10; sample++)); do
        read -r status < "$battery/status"
        read -r capacity < "$battery/capacity"
        flow='unavailable'
        if [[ -r "$battery/current_now" && -r "$battery/voltage_now" ]]; then
            read -r current < "$battery/current_now"
            read -r voltage < "$battery/voltage_now"
            flow=$(awk -v c="$current" -v v="$voltage" 'BEGIN {printf "%.2f W", c*v/1000000000000}')
        fi
        case "$status" in
            Charging) direction=inflow ;;
            Discharging) direction=outflow ;;
            *) direction=idle ;;
        esac
        printf -v filled '%*s' "$sample" ''
        printf -v empty '%*s' "$((10-sample))" ''
        printf '\r\033[K[%s%s] %d/10  Battery %s%%  Net battery power %s: %s' "${filled// /#}" "${empty// /-}" "$sample" "$capacity" "$direction" "$flow"
        (( sample == 10 )) || sleep 1
    done
    printf '\n\n'
    bash "$0"
    exit
elif (( $# )); then
    echo "Usage: $0 [--monitor]" >&2
    exit 1
fi

battery=/sys/class/power_supply/BAT0
if [[ ! -r "$battery/status" ]]; then
    echo 'Battery BAT0 not found.' >&2
    exit 1
fi

external=0
for supply in /sys/class/power_supply/*; do
    [[ -r "$supply/type" && -r "$supply/online" ]] || continue
    read -r type < "$supply/type"
    read -r online < "$supply/online"
    if [[ "$type" != Battery && "$online" == 1 ]]; then external=1; fi
done
read -r status < "$battery/status"
read -r capacity < "$battery/capacity"

display_status=$status
if (( external )) && [[ "$status" == "Not charging" || "$status" == Full ]]; then display_status=Idle; fi
printf 'Battery: %s%%\nBattery status: %s\nExternal power: ' "$capacity" "$display_status"
if (( external )); then echo connected; else echo disconnected; fi

if [[ -r "$battery/current_now" && -r "$battery/voltage_now" ]]; then
    read -r current < "$battery/current_now"
    read -r voltage < "$battery/voltage_now"
    case "$status" in
        Charging) direction="inflow to battery" ;;
        Discharging) direction="outflow from battery" ;;
        *) direction="flow magnitude (idle)" ;;
    esac
    awk -v c="$current" -v v="$voltage" -v d="$direction" 'BEGIN {printf "Net power %s: %.2f W\n", d, c*v/1000000000000}'
fi


for supply in /sys/class/power_supply/ucsi-source-psy-*; do
    [[ -r "$supply/online" && -r "$supply/voltage_now" && -r "$supply/current_max" ]] || continue
    read -r online < "$supply/online"
    [[ "$online" == 1 ]] || continue
    read -r voltage < "$supply/voltage_now"
    read -r max_current < "$supply/current_max"
    awk -v v="$voltage" -v c="$max_current" 'BEGIN {printf "USB-C reported limit: %.1f W\n", v*c/1000000000000}'
done
echo "Live charger input and total system demand: unavailable"

if (( ! external )); then
    echo 'Verdict: Not Charging — external power is disconnected.'
else
    case "$status" in
        Charging) echo 'Verdict: Charging — battery charge is increasing at the current load.' ;;
        Discharging) echo 'Verdict: Draining — battery is supplying power despite external power.' ;;
        Full) echo 'Verdict: Idle — external power is connected and the battery is full.' ;;
        'Not charging') echo 'Verdict: Idle — external power is connected; the battery is holding or charging is paused.' ;;
        *) echo 'Verdict: Unknown — battery status does not establish the direction of charge.' ;;
    esac
fi
