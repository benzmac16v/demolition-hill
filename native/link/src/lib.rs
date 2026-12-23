// SPDX-License-Identifier: GPL-3.0-or-later
//! Carries the game's UDP packets between a host and friends anywhere on the
//! internet. iroh finds a direct path through both routers, or falls back to
//! a relay; either way it's encrypted end to end. The game itself only sees
//! ENet on this machine:
//!
//!   friend's game <-UDP-> link <== internet ==> link <-UDP-> host's game

mod code;
mod pieces;
mod thinning;

use std::ffi::{c_char, CStr};
use std::net::{Ipv4Addr, SocketAddr};
use std::sync::atomic::{AtomicI32, AtomicU16, AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;

use iroh::endpoint::{presets, Connection, QuicTransportConfig};
use iroh::{Endpoint, SecretKey};
use pieces::{Joiner, Splitter};
use thinning::Thinner;
use tokio::net::UdpSocket;
use tokio::runtime::Runtime;
use tokio::time::{sleep, timeout};

const ALPN: &[u8] = b"demo-hill/udp/1";
#[cfg(test)]
const STARTING: i32 = 0; // what a new Status holds
const READY: i32 = 1;
const FAILED: i32 = 2;
const ROUTE_UNKNOWN: i32 = 0;
const ROUTE_DIRECT: i32 = 1;
const ROUTE_RELAY: i32 = 2;

/// More than the game lets in, so it can tell the 17th that it's full.
const MAX_FRIENDS: usize = 24;
const ONLINE_WAIT: Duration = Duration::from_secs(20);
/// A new lobby takes a few seconds to become findable, so keep trying.
const JOIN_WAIT: Duration = Duration::from_secs(25);
const CLOSE_WAIT: Duration = Duration::from_millis(600);
/// Old positions are worthless: drop them rather than queue them.
const SEND_BUFFER: usize = 48 * 1024;

#[derive(Default)]
struct Status {
    state: AtomicI32,
    port: AtomicU16,
    route: AtomicI32,
}

pub struct Link {
    runtime: Option<Runtime>,
    endpoint: Arc<tokio::sync::Mutex<Option<Endpoint>>>,
    status: Arc<Status>,
}

impl Link {
    fn start<F, Fut>(run: F) -> Option<Self>
    where
        F: FnOnce(Arc<tokio::sync::Mutex<Option<Endpoint>>>, Arc<Status>) -> Fut,
        Fut: std::future::Future<Output = Option<()>> + Send + 'static,
    {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("internet-link")
            .enable_all()
            .build()
            .ok()?;
        let endpoint = Arc::new(tokio::sync::Mutex::new(None));
        let status = Arc::new(Status::default());
        let work = run(endpoint.clone(), status.clone());
        let ending = status.clone();
        runtime.spawn(async move {
            work.await;
            // Only comes back once the link is no use any more.
            ending.state.store(FAILED, Ordering::Release);
        });
        Some(Self { runtime: Some(runtime), endpoint, status })
    }

    pub fn host(code: String, game_port: u16) -> Option<Self> {
        Self::start(|slot, status| serve(code, game_port, slot, status))
    }

    pub fn join(code: String) -> Option<Self> {
        Self::start(|slot, status| visit(code, slot, status))
    }
}

impl Drop for Link {
    fn drop(&mut self) {
        let Some(runtime) = self.runtime.take() else { return };
        let slot = self.endpoint.clone();
        runtime.block_on(async {
            let _ = timeout(CLOSE_WAIT, async {
                if let Some(endpoint) = slot.lock().await.take() {
                    endpoint.close().await;
                }
            })
            .await;
        });
        runtime.shutdown_timeout(CLOSE_WAIT);
    }
}

async fn secret(code: String) -> Option<SecretKey> {
    let key = tokio::task::spawn_blocking(move || code::key(&code)).await.ok()??;
    Some(SecretKey::from_bytes(&key))
}

fn builder() -> iroh::endpoint::Builder {
    let builder = Endpoint::builder(presets::N0).transport_config(transport());
    // For testing how the game plays when no direct path can be found.
    if std::env::var_os("DEMOHILL_RELAY_ONLY").is_some() {
        builder.clear_ip_transports()
    } else {
        builder
    }
}

fn transport() -> QuicTransportConfig {
    QuicTransportConfig::builder()
        .keep_alive_interval(Duration::from_secs(4))
        .datagram_send_buffer_size(SEND_BUFFER)
        .build()
}

async fn serve(
    code: String,
    game_port: u16,
    slot: Arc<tokio::sync::Mutex<Option<Endpoint>>>,
    status: Arc<Status>,
) -> Option<()> {
    let endpoint = builder()
        .secret_key(secret(code).await?)
        .alpns(vec![ALPN.to_vec()])
        .bind()
        .await
        .ok()?;
    *slot.lock().await = Some(endpoint.clone());
    timeout(ONLINE_WAIT, endpoint.online()).await.ok()?;
    status.state.store(READY, Ordering::Release);

    let friends = Arc::new(AtomicUsize::new(0));
    while let Some(incoming) = endpoint.accept().await {
        if friends.load(Ordering::Relaxed) >= MAX_FRIENDS {
            incoming.refuse();
            continue;
        }
        friends.fetch_add(1, Ordering::Relaxed);
        let friends = friends.clone();
        tokio::spawn(async move {
            if let Ok(Ok(connection)) = timeout(Duration::from_secs(10), incoming).await {
                let _ = to_game(connection, game_port).await;
            }
            friends.fetch_sub(1, Ordering::Relaxed);
        });
    }
    None
}

/// Host: each friend gets a socket of their own, so the game tells them apart.
async fn to_game(connection: Connection, game_port: u16) -> std::io::Result<()> {
    let socket = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).await?;
    socket.connect((Ipv4Addr::LOCALHOST, game_port)).await?;
    carry(&connection, &socket, None).await;
    Ok(())
}

async fn visit(
    code: String,
    slot: Arc<tokio::sync::Mutex<Option<Endpoint>>>,
    status: Arc<Status>,
) -> Option<()> {
    let host = secret(code).await?.public();
    let endpoint = builder().bind().await.ok()?;
    *slot.lock().await = Some(endpoint.clone());
    let connection = timeout(JOIN_WAIT, async {
        loop {
            match endpoint.connect(host, ALPN).await {
                Ok(connection) => return connection,
                Err(_) => sleep(Duration::from_secs(1)).await,
            }
        }
    })
    .await
    .ok()?;
    let socket = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).await.ok()?;
    status.port.store(socket.local_addr().ok()?.port(), Ordering::Release);
    status.state.store(READY, Ordering::Release);
    carry(&connection, &socket, Some(&status)).await;
    None
}

/// Passes packets both ways until the connection ends. With a `status` this
/// is the friend's end: the game there is whoever speaks first on `socket`.
async fn carry(connection: &Connection, socket: &UdpSocket, status: Option<&Status>) {
    let game = tokio::sync::OnceCell::<SocketAddr>::new();
    let outward = async {
        let mut splitter = Splitter::default();
        let mut thinner = Thinner::default();
        let mut buffer = vec![0u8; 65536];
        loop {
            // Windows and Linux both report a closed port on the next read.
            let Ok((length, from)) = socket.recv_from(&mut buffer).await else {
                sleep(Duration::from_millis(5)).await;
                continue;
            };
            if status.is_some() && *game.get_or_init(|| async { from }).await != from {
                continue;
            }
            let (route, delay) = path(connection);
            if route == ROUTE_RELAY && !thinner.passes(length, delay) {
                continue;
            }
            let room = connection.max_datagram_size().unwrap_or(0);
            for piece in splitter.split(&buffer[..length], room) {
                let _ = connection.send_datagram(piece); // lost, like any UDP packet
            }
        }
    };
    let inward = async {
        let mut joiner = Joiner::default();
        while let Ok(datagram) = connection.read_datagram().await {
            let Some(packet) = joiner.join(datagram) else { continue };
            let _ = match (status, game.get()) {
                (None, _) => socket.send(&packet).await,
                (Some(_), Some(game)) => socket.send_to(&packet, game).await,
                (Some(_), None) => continue,
            };
        }
    };
    let watch = async {
        loop {
            if let Some(status) = status {
                status.route.store(path(connection).0, Ordering::Release);
            }
            sleep(Duration::from_millis(500)).await;
        }
    };
    tokio::select! {
        () = outward => {}
        () = inward => {}
        () = watch => {}
    }
}

/// The way packets go just now, and how long there and back takes.
fn path(connection: &Connection) -> (i32, Duration) {
    for path in connection.paths().iter() {
        if path.is_selected() {
            return (if path.is_relay() { ROUTE_RELAY } else { ROUTE_DIRECT }, path.rtt());
        }
    }
    (ROUTE_UNKNOWN, Duration::ZERO)
}

// --- C interface: include/dh/link/link.h --------------------------------------

/// Reads a C string that is a valid code.
///
/// # Safety
/// `typed` is null or a zero-terminated string.
unsafe fn read_code(typed: *const c_char) -> Option<String> {
    if typed.is_null() {
        return None;
    }
    code::clean(unsafe { CStr::from_ptr(typed) }.to_str().ok()?)
}

fn hand_over(link: Option<Link>) -> *mut Link {
    link.map_or(std::ptr::null_mut(), |link| Box::into_raw(Box::new(link)))
}

/// # Safety
/// `out` has room for DH_LINK_CODE_SIZE bytes.
#[no_mangle]
pub unsafe extern "C" fn dh_link_new_code(out: *mut c_char) -> bool {
    let Some(code) = code::generate() else { return false };
    unsafe {
        std::ptr::copy_nonoverlapping(code.as_ptr().cast(), out, code::LENGTH);
        *out.add(code::LENGTH) = 0;
    }
    true
}

/// # Safety
/// `typed` is null or a zero-terminated string.
#[no_mangle]
pub unsafe extern "C" fn dh_link_is_code(typed: *const c_char) -> bool {
    unsafe { read_code(typed) }.is_some()
}

/// # Safety
/// `typed` is null or a zero-terminated string.
#[no_mangle]
pub unsafe extern "C" fn dh_link_host(typed: *const c_char, game_port: u16) -> *mut Link {
    hand_over(unsafe { read_code(typed) }.and_then(|code| Link::host(code, game_port)))
}

/// # Safety
/// `typed` is null or a zero-terminated string.
#[no_mangle]
pub unsafe extern "C" fn dh_link_join(typed: *const c_char) -> *mut Link {
    hand_over(unsafe { read_code(typed) }.and_then(Link::join))
}

/// # Safety
/// `link` came from dh_link_host or dh_link_join and hasn't been closed.
#[no_mangle]
pub unsafe extern "C" fn dh_link_state(link: *const Link) -> i32 {
    unsafe { &*link }.status.state.load(Ordering::Acquire)
}

/// # Safety
/// As dh_link_state.
#[no_mangle]
pub unsafe extern "C" fn dh_link_port(link: *const Link) -> u16 {
    unsafe { &*link }.status.port.load(Ordering::Acquire)
}

/// # Safety
/// As dh_link_state.
#[no_mangle]
pub unsafe extern "C" fn dh_link_route(link: *const Link) -> i32 {
    unsafe { &*link }.status.route.load(Ordering::Acquire)
}

/// # Safety
/// As dh_link_state; `link` is gone afterwards. Null is allowed.
#[no_mangle]
pub unsafe extern "C" fn dh_link_close(link: *mut Link) {
    if !link.is_null() {
        drop(unsafe { Box::from_raw(link) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Instant;

    fn wait_for(link: &Link) -> i32 {
        let start = Instant::now();
        while link.status.state.load(Ordering::Acquire) == STARTING && start.elapsed() < Duration::from_secs(40) {
            std::thread::sleep(Duration::from_millis(50));
        }
        link.status.state.load(Ordering::Acquire)
    }

    /// Needs the internet: cargo test -- --ignored --nocapture
    #[test]
    #[ignore]
    fn friend_with_the_code_exchanges_packets_with_the_host() {
        let game = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        game.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
        let code = code::generate().unwrap();
        let start = Instant::now();
        let host = Link::host(code.clone(), game.local_addr().unwrap().port()).unwrap();
        assert_eq!(wait_for(&host), READY);
        println!("host ready after {:?}", start.elapsed());
        let start = Instant::now();
        let friend = Link::join(code).unwrap();
        assert_eq!(wait_for(&friend), READY);
        println!("joined after {:?}", start.elapsed());

        let client = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        client.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
        client.connect(("127.0.0.1", friend.status.port.load(Ordering::Acquire))).unwrap();
        let mut buffer = [0u8; 2000];
        for length in [10usize, 1160, 1400] {
            let packet: Vec<u8> = (0..length).map(|i| (i * 7) as u8).collect();
            client.send(&packet).unwrap();
            let (got, from) = game.recv_from(&mut buffer).unwrap();
            assert_eq!(&buffer[..got], &packet[..]);
            let start = Instant::now();
            game.send_to(&packet, from).unwrap();
            let got = client.recv(&mut buffer).unwrap();
            assert_eq!(&buffer[..got], &packet[..]);
            println!("{length} bytes back in {:?}", start.elapsed());
        }
        std::thread::sleep(Duration::from_secs(1));
        println!("route {}", friend.status.route.load(Ordering::Acquire));
        let start = Instant::now();
        drop(host);
        drop(friend);
        println!("closed in {:?}", start.elapsed());
    }

    /// What the host sends in a full lobby: 550 bytes 30 times a second to
    /// each of FRIENDS (default 15).
    #[test]
    #[ignore]
    fn full_lobby_of_traffic_arrives() {
        const COUNT: usize = 900;
        let friends = std::env::var("FRIENDS").map_or(15, |n| n.parse().unwrap());
        let game = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        let code = code::generate().unwrap();
        let host = Link::host(code.clone(), game.local_addr().unwrap().port()).unwrap();
        assert_eq!(wait_for(&host), READY);
        let now = || std::time::UNIX_EPOCH.elapsed().unwrap().as_micros();
        let mut buffer = [0u8; 2000];
        let guests: Vec<_> = (0..friends)
            .map(|_| {
                let link = Link::join(code.clone()).unwrap();
                assert_eq!(wait_for(&link), READY);
                let client = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
                client.connect(("127.0.0.1", link.status.port.load(Ordering::Acquire))).unwrap();
                client.send(b"hello").unwrap();
                (link, client, game.recv_from(&mut buffer).unwrap().1)
            })
            .collect();
        std::thread::scope(|scope| {
            for (link, client, _) in &guests {
                scope.spawn(move || {
                    client.set_read_timeout(Some(Duration::from_secs(4))).unwrap();
                    let mut buffer = [0u8; 2000];
                    let mut late = Vec::new();
                    while let Ok(got) = client.recv(&mut buffer) {
                        assert_eq!(got, 550);
                        let sent = u128::from_le_bytes(buffer[..16].try_into().unwrap());
                        late.push((now() - sent) as f64 / 1000.0);
                    }
                    late.sort_by(f64::total_cmp);
                    let at = |q: f64| late[((late.len() - 1) as f64 * q) as usize];
                    let route = link.status.route.load(Ordering::Acquire);
                    let arrived = 100.0 * late.len() as f64 / COUNT as f64;
                    println!("route {route} arrived {arrived:.0}% delay median {:.0} 95% {:.0} worst {:.0} ms", at(0.5), at(0.95), at(1.0));
                    assert!(arrived > if route == ROUTE_DIRECT { 95.0 } else { 20.0 });
                    assert!(at(0.5) < 400.0);
                });
            }
            for _ in 0..COUNT {
                for (_, _, address) in &guests {
                    let mut packet = [0u8; 550];
                    packet[..16].copy_from_slice(&now().to_le_bytes());
                    game.send_to(&packet, address).unwrap();
                }
                std::thread::sleep(Duration::from_micros(33_333));
            }
        });
    }
}
