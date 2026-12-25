#!/bin/bash
# A fresh clone for one replicate. Usage: new_run.sh ROOT COND TASK REP   (ROOT holds A.git B.git C.git and db/, a Blood store
# that has built the tree). Prints its random id: ROOT/runs/ID/{bawl/, home/, origin.git, meta}. No path in it names the condition.
set -eu
ROOT=$(realpath "$1") U=${AB_USER:-tester}
id=$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')
R=$ROOT/runs/$id
mkdir -p "$R/home"
cp -r "$ROOT/$2.git" "$R/origin.git"
git clone -q "$R/origin.git" "$R/bawl"
cp -a "$ROOT/db" "$R/home/blooddb"
ln -s /opt/ab/dotblood "$R/home/.blood"
git -C "$R/bawl" config user.name AstralDrift
git -C "$R/bawl" config user.email "$(sed -n "s/^OWN='AstralDrift <\(.*\)>'$/\1/p" "$R/bawl/tests/attribution.sh")"
printf 'cond=%s\ntask=%s\nrep=%s\nbase=%s\n' "$2" "$3" "$4" "$(git -C "$R/bawl" rev-parse HEAD)" >"$R/meta"
chown -R "$U:$U" "$R"
echo "$id"
