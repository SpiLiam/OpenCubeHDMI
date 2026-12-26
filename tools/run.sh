#!/bin/sh
# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
# Runs the checks in a container, so that only Docker is needed.
#   tools/run.sh test            the signal checks
#   tools/run.sh speed [seed]    place and route with the open tools
# GOWIN_IDE=folder  the IDE folder of the Gowin tool: "test" then also runs the whole design with Gowin's models
# OSS_CAD=folder    oss-cad-suite for Linux, needed by "speed" (a Docker volume name works too)
set -e
here=$(cd "$(dirname "$0")/.." && (pwd -W 2>/dev/null || pwd))
export MSYS_NO_PATHCONV=1
docker build -q -t opencubehdmi-tools - < "$here/tools/Dockerfile" > /dev/null
set -- "$1" "$2" "$here"
docker run --rm -v "$3:/work" ${GOWIN_IDE:+-v "$GOWIN_IDE:/gowin:ro"} ${OSS_CAD:+-v "$OSS_CAD:/oss:ro"} \
    -e SUITE="$SUITE" opencubehdmi-tools sh "/work/tools/$1.sh" $2
