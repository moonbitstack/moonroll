name = "moonbitstack/moonroll"

version = "0.4.0"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonroll"

license = "Apache-2.0"

keywords = [
  "rollback",
  "netcode",
  "ggpo",
  "deterministic",
  "lockstep",
  "input-prediction",
  "state-synchronization",
  "snapshot-interpolation",
  "synctest",
  "multiplayer",
  "p2p",
  "quic-datagram",
  "webrtc-datachannel",
  "shared-memory",
]

description = "Deterministic GGPO rollback netcode, SyncTest, snapshot delta replication, and QUIC/WebRTC transports for MoonBit."

source = "src"

import {
  "moonbitstack/mooncrypt@0.9.1",
  "moonbitstack/moonnet@0.7.1",
  "moonbitstack/moonquic@0.7.1",
  "moonbitstack/moonrtc@0.5.0",
  "moonbitstack/moonstl@0.8.1",
  "moonbitstack/moonsync@0.4.1",
  "moonbitstack/moonvar@0.6.0",
}
