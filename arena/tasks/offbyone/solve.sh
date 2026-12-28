#!/bin/sh
sed -i.orig 's/s += a\[i - 1 + (i == n)\];/s += a[i - 1];/' sum.c && rm sum.c.orig
