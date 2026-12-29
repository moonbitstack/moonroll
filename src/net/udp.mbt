///|
/// Sans-I/O peer-addressed UDP datagram transport adapter implementing
/// `@spec.Transport` and `@moonsync.Closable`. Real OS socket pumps bind to
/// `drain_outbox` and `deliver` without pulling async runtimes into core targets.
pub struct UdpTransport {
  peer_addrs : Map[Int32, String]
  outbox : Array[(String, Bytes)]
  inbox : Array[(Int32, Bytes)]
  mut closed : Bool
}

///|
/// Create a new Sans-I/O UDP transport adapter.
pub fn UdpTransport::new() -> UdpTransport {
  { peer_addrs: Map([]), outbox: [], inbox: [], closed: false, }
}

///|
/// Register a peer ID to its remote UDP endpoint string (e.g. `"127.0.0.1:7001"`).
pub fn UdpTransport::register_peer(
  self : UdpTransport,
  peer : Int32,
  addr : String,
) -> Unit {
  self.peer_addrs[peer] = addr
}

///|
/// Remove a registered peer mapping.
pub fn UdpTransport::unregister_peer(self : UdpTransport, peer : Int32) -> Unit {
  self.peer_addrs.remove(peer)
}

///|
/// Drain all pending `(remote_addr, datagram)` pairs to be sent on a socket.
pub fn UdpTransport::drain_outbox(
  self : UdpTransport,
) -> Array[(String, Bytes)] {
  let out = self.outbox.copy()
  self.outbox.clear()
  out
}

///|
/// Deliver an incoming UDP datagram from `peer` into the transport inbox.
pub fn UdpTransport::deliver(
  self : UdpTransport,
  peer : Int32,
  datagram : Bytes,
) -> Unit {
  if !self.closed {
    self.inbox.push((peer, datagram))
  }
}

///|
/// Check whether the transport has been closed.
pub fn UdpTransport::is_closed(self : UdpTransport) -> Bool {
  self.closed
}

///|
/// Enqueue a datagram addressed to `peer`'s registered UDP endpoint.
/// Messages to unknown peers or after close are silently dropped.
pub impl @spec.Transport for UdpTransport with fn send(self, peer, payload) {
  if self.closed {
    return
  }
  match self.peer_addrs.get(peer) {
    Some(addr) => self.outbox.push((addr, payload))
    None => ()
  }
}

///|
/// Drain all delivered `(peer, payload)` datagrams and clear the inbox.
pub impl @spec.Transport for UdpTransport with fn recv(self) {
  let out = self.inbox.copy()
  self.inbox.clear()
  out
}

///|
/// Close the transport and discard queued outbound datagrams.
pub impl @moonsync.Closable for UdpTransport with fn close_sync(self) {
  self.closed = true
  self.outbox.clear()
}
