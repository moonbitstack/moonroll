// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Opt-in WebRTC DataChannel `@spec.Transport` driver for browser P2P rollback.
///
/// Opens two `moonrtc/dc` channels over a single SCTP association: an unordered
/// partial-reliability channel (`rollback-input`) for per-frame inputs and a
/// reliable ordered channel (`rollback-sync`) for state snapshots.
pub struct RtcTransport {
  peer_id : Int32
  assoc : @sctp.Association
  dc : @dc.Manager
  unreliable_channel : Int32
  reliable_channel : Int32
  mut sent_unreliable : Int32
  mut sent_reliable : Int32
  outbox : Array[(Int32, Bytes)]
  inbox : Array[(Int32, Bytes)]
}

///|
/// Create a WebRTC DataChannel rollback transport for `peer_id`.
///
/// When `is_offerer` is `true`, initiates the SCTP handshake and opens both
/// `rollback-input` (partial-reliable unordered) and `rollback-sync` (reliable)
/// DataChannels, queuing their wire packets in `outbox`.
pub fn RtcTransport::new(
  peer_id~ : Int32,
  is_offerer~ : Bool = true,
  local_port~ : Int32 = 5000,
  remote_port~ : Int32 = 5000,
) -> RtcTransport {
  let assoc = @sctp.Association::new(local_port~, remote_port~)
  let dc = @dc.Manager::new(assoc, is_offerer)
  let outbox : Array[(Int32, Bytes)] = []
  if is_offerer {
    outbox.push((peer_id, assoc.initiate()))
  }
  let (unrel_ch, unrel_open) = dc.open_channel(
    "rollback-input",
    protocol="moonroll-v1",
    channel_type=@dc.ChannelType::PartialReliableRexmitUnordered,
  )
  let (rel_ch, rel_open) = dc.open_channel(
    "rollback-sync",
    protocol="moonroll-v1",
    channel_type=@dc.ChannelType::Reliable,
  )
  outbox.push((peer_id, unrel_open))
  outbox.push((peer_id, rel_open))
  {
    peer_id,
    assoc,
    dc,
    unreliable_channel: unrel_ch.id,
    reliable_channel: rel_ch.id,
    sent_unreliable: 0,
    sent_reliable: 0,
    outbox,
    inbox: [],
  }
}

///|
/// Send a snapshot or resync payload over the reliable ordered DataChannel.
pub fn RtcTransport::send_reliable(
  self : RtcTransport,
  peer : Int32,
  payload : Bytes,
) -> Unit {
  let pkt = self.dc.send_binary(self.reliable_channel, payload)
  self.sent_reliable += 1
  self.outbox.push((peer, pkt))
}

///|
/// Drain all pending SCTP wire packets waiting to be sent over ICE/DTLS.
pub fn RtcTransport::drain_wire(self : RtcTransport) -> Array[(Int32, Bytes)] {
  let out = self.outbox.copy()
  self.outbox.clear()
  out
}

///|
/// Feed an incoming SCTP wire packet from the remote peer, enqueue any decoded
/// binary DataChannel payloads into `inbox`, and return protocol reply packets
/// (INIT-ACK, COOKIE-ECHO, SACK, or DCEP ACK).
pub fn RtcTransport::receive_sctp(
  self : RtcTransport,
  packet : BytesView,
) -> Result[Array[Bytes], String] {
  let replies = self.assoc.handle_packet(packet) catch {
    e => return Err(Show::to_string(e))
  }
  let (dc_replies, events) = self.dc.poll_events()
  for r in dc_replies {
    replies.push(r)
  }
  for ev in events {
    match ev.binary {
      Some(bin) => self.inbox.push((self.peer_id, bin))
      None => ()
    }
  }
  Ok(replies)
}

///|
/// Pump all queued SCTP/DataChannel packets between `left` and `right` until
/// both wire queues are empty (bounded by `max_rounds`). Returns the total
/// number of wire packets delivered.
pub fn exchange(
  left : RtcTransport,
  right : RtcTransport,
  max_rounds~ : Int32 = 16,
) -> Result[Int32, String] {
  let mut delivered = 0
  for _ in 0..<max_rounds {
    let l_pkts = left.drain_wire()
    let r_pkts = right.drain_wire()
    if l_pkts.is_empty() && r_pkts.is_empty() {
      break
    }
    for pkt in l_pkts {
      match right.receive_sctp(pkt.1[:]) {
        Ok(replies) => {
          delivered += 1
          for rep in replies {
            right.outbox.push((right.peer_id, rep))
          }
        }
        Err(msg) => return Err(msg)
      }
    }
    for pkt in r_pkts {
      match left.receive_sctp(pkt.1[:]) {
        Ok(replies) => {
          delivered += 1
          for rep in replies {
            left.outbox.push((left.peer_id, rep))
          }
        }
        Err(msg) => return Err(msg)
      }
    }
  }
  Ok(delivered)
}

///|
/// Send a rollback input payload over the partial-reliable unordered
/// DataChannel and queue the resulting SCTP packet in `outbox`.
pub impl @spec.Transport for RtcTransport with fn send(self, peer, payload) {
  let pkt = self.dc.send_binary(self.unreliable_channel, payload)
  self.sent_unreliable += 1
  self.outbox.push((peer, pkt))
}

///|
/// Drain all decoded `(peer, payload)` binary messages received over WebRTC
/// DataChannels and clear the inbox.
pub impl @spec.Transport for RtcTransport with fn recv(self) {
  let out = self.inbox.copy()
  self.inbox.clear()
  out
}
