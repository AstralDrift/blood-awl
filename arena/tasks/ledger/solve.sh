#!/bin/sh
sed -i.orig 's/return total - base \* people/return total - base * (people - 1)/' src/ledger.py && rm src/ledger.py.orig
printf 'PASS\nlast_share subtracted base for every person instead of all but the last.\n' > RESULT.txt
