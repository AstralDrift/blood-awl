#!/bin/bash
# as.sh COMMAND...: the command as the ordinary user, in this folder, with the toolchain and nothing else of the environment
# (bawl's tests need a user with limits, and a home folder of their own). The home is ../home of the clone it is called in.
top=$PWD
while [ "$top" != / ] && [ ! -d "$top/home/blooddb" ]; do top=$(dirname "$top"); done
exec runuser -u "${AB_USER:-tester}" -- env -i HOME="$top/home" USER="${AB_USER:-tester}" LANG=C.UTF-8 TERM=xterm-256color \
  PATH=/opt/ab/dotblood/default:/usr/local/bin:/usr/bin:/bin BLOOD_DB="$top/home/blooddb" bash -c 'umask 0; "$@"' _ "$@"
