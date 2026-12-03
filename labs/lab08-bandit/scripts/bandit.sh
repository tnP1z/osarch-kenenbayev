#!/usr/bin/env bash
# Connect to one Bandit level: ./scripts/bandit.sh <level>

if [ "$#" -ne 1 ]; then
    echo "usage: $0 <level>" >&2
    exit 1
fi

level="$1"

if ! [[ "$level" =~ ^[0-9]+$ ]]; then
    echo "error: level must be a number, got '$level'" >&2
    exit 1
fi

ssh "bandit${level}@bandit.labs.overthewire.org" -p 2220
