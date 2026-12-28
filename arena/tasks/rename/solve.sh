#!/bin/sh
sed -i.orig 's/calc_total/order_total/g' app/*.py && rm app/*.orig
