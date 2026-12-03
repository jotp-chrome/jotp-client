#!/bin/bash
# Build release
bash scripts/build.sh prod

tar -cvzf release.tar.gz release/*
