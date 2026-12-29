name = "moonbitstack/moonroll"

version = "0.3.0"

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
  "moonbitstack/mooncrypt@0.9.0",
  "moonbitstack/moonnet@0.7.0",
  "moonbitstack/moonquic@0.7.0",
  "moonbitstack/moonrtc@0.4.0",
  "moonbitstack/moonstl@0.8.0",
  "moonbitstack/moonsync@0.4.0",
  "moonbitstack/moonvar@0.6.0",
}
