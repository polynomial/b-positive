#!/bin/sh
# With options, it runs the app with them. Without, it shows the app's window on port 6080, behind a
# password that is new each time.
set -eu
[ $# -eq 0 ] || exec ./app "$@"
password=$(tr -dc 'a-hjkmnp-z2-9' </dev/urandom | head -c 8)
printf '%s' "$password" | tigervncpasswd -f >/tmp/password
Xtigervnc :1 -geometry "${SCREEN:-1500x860}" -depth 24 -SecurityTypes VncAuth -PasswordFile /tmp/password -localhost -AlwaysShared -Log '*:stderr:0' &
until [ -S /tmp/.X11-unix/X1 ]; do sleep 0.1; done
export DISPLAY=:1
matchbox-window-manager -use_titlebar no &
websockify --web /usr/share/novnc 6080 localhost:5901 2>/dev/null &
echo "Open http://localhost:6080/vnc.html#autoconnect=1&resize=scale&password=$password"
if [ -f place.json ]; then exec ./app; else exec ./app --demo; fi
