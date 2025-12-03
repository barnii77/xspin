#!/usr/bin/env bash

mkdir -p tmp
nasm -felf64 main.S -o tmp/main.o
ld tmp/main.o -o tmp/main
tmp/main
