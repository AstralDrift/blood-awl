#!/bin/sh
sed -i.orig 's/stock.get(name) + qty/stock.get(name, 0) + qty/' inventory.py && rm inventory.py.orig
