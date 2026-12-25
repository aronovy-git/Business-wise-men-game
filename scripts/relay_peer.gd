class_name RelayPeer
extends MultiplayerPeerExtension

## RelayPeer — a MultiplayerPeer that relays turn-based game traffic through a
## public MQTT broker, so players behind CGNAT / different Wi-Fi networks can
## play without port forwarding or a game server of our own.
##
## Transport: hand-written MQTT 3.1.1 client (no credentials, QoS 1
## publish/subscribe, PUBACK handling, PINGREQ keepalive, Last Will presence)
## over TLS to broker.hivemq.com:8883. If the TCP connection or the TLS
## handshake fails *before* the MQTT CONNECT is sent, it retries once over
## plain TCP 1883 (see allow_plain_fallback). Fallback is deliberately not
## attempted after CONNECT: the Last Will is armed by then, and an ungraceful
## drop would publish a spurious "bye" that kicks the room.
##
## Topology is a star, exactly like ENet client/server: the host has unique
## id 1, clients get a random positive id, clients only ever talk to the host.
## _is_server_relay_supported() returns true, so SceneMultiplayer itself
## relays client broadcast RPCs through the host; this peer does no
## client-to-client forwarding of its own.
##
## Topics (room code is upper-cased, [A-Z0-9_-], 4..32 chars):
##   pravednik/v3/<ROOM>/to_host     clients -> host   (data)
##   pravednik/v3/<ROOM>/to_clients  host -> clients   (data/welcome/kick)
##   pravednik/v3/<ROOM>/presence    hello/bye/host_hello/host_bye (+ Will)
##
## Handshake: host subscribes, then is CONNECTION_CONNECTED ("host_ready").
## A client subscribes and publishes hello (retrying every 2.5 s); the host
## accepts the client's id, publishes welcome, and only then emits
## peer_connected(client_id). The client stays CONNECTION_CONNECTING until
## the welcome arrives, then flips to CONNECTION_CONNECTED and emits
## peer_connected(1) — SceneMultiplayer turns that into connected_to_server.
## If no welcome arrives within 70 s the client disconnects, which
## SceneMultiplayer reports as connection_failed (wrong code / no host).
## v4.5: transport loss (minimise/lock/network) auto-reconnects with the
## same room code and unique id, backoff 1..15 s, window 120 s; a client
## seeing host_bye waits for the host to return instead of failing at once.
##
## Packets travel in a binary envelope (magic, type, from, to, channel, mode,
## sequence, chunk index/count, total length, then raw payload bytes).
## Payloads over 60000 bytes are chunked into 32768-byte pieces and
## reassembled by the receiver. Every envelope carries a per-sender sequence
## number and receivers drop duplicates, because QoS 1 can redeliver.
## Transfer mode/channel are preserved in the envelope, but everything is
## sent QoS 1 regardless of mode: this is a turn-based game, reliability
## matters more than saving a PUBACK.
##
## Usage:
##   var peer := RelayPeer.new()
##   peer.relay_status.connect(func(text): print(text))
##   var err := peer.create_host(RelayPeer.generate_room_code()) # or create_client(code)
##   if err == OK:
##       multiplayer.multiplayer_peer = peer
## create_host/create_client return as soon as connecting starts; watch
## relay_status / get_connection_status() for readiness. Note that
## SceneMultiplayer also emits connection_failed on the *host* if MQTT setup
## fails before host_ready, so drive host UI from relay_status. A small internal
## Timer polls the socket even before the peer is assigned to
## multiplayer.multiplayer_peer; call close() when done so it is freed.
##
## relay_status texts are machine-readable "key" or "key:detail" strings:
##   connecting_tls / connecting_plain / tls_failed_fallback_plain:<why>
##   mqtt_connected, host_ready:<ROOM>, waiting_for_host:<ROOM>
##   host_seen, connected:<ROOM>, peer_joined:<id>, peer_left:<id>
##   another_host_in_room, disconnected:<why>, closed, error:<why>
##
## Security note: this is a *public* broker with no authentication. The room
## code is the only secret — anyone who knows or guesses it can join the room
## and inject packets (the envelope "from" field is not authenticated). Use a
## long random room code (generate_room_code) and never send anything
## sensitive. The plain-TCP fallback additionally exposes traffic to the
## local network path; set allow_plain_fallback = false to forbid it.

signal relay_status(text: String)

const TOPIC_PREFIX := "pravednik/v3/"
const MAX_CLIENTS := 32
const MAX_PACKET_SIZE := 16 * 1024 * 1024
const CHUNK_THRESHOLD := 60000
const CHUNK_SIZE := 32768
const MAX_MQTT_PACKET := 256 * 1024
const MAX_OUT_BUFFER := 32 * 1024 * 1024
const MAX_IN_QUEUE := 8192
const KEEPALIVE_SECONDS := 30
const PING_INTERVAL_MSEC := 20000
const BROKER_SILENCE_LIMIT_MSEC := 60000
const CONNECT_STAGE_TIMEOUT_MSEC := 10000
const HELLO_RETRY_MSEC := 2500
const WELCOME_TIMEOUT_MSEC := 70000
const RECONNECT_WINDOW_MSEC := 120000
const HOST_HELLO_INTERVAL_MSEC := 5000
const ROOM_CODE_LENGTH := 8
const ROOM_CODE_ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const REASSEMBLY_TIMEOUT_MSEC := 30000
const HEADER_SIZE := 32
const ENVELOPE_VERSION := 1

# Envelope types.
const MSG_HELLO := 1
const MSG_WELCOME := 2
const MSG_BYE := 3
const MSG_DATA := 4
const MSG_KICK := 5
const MSG_HOST_HELLO := 6
const MSG_HOST_BYE := 7
const MSG_REJECT := 8

enum State { IDLE, TCP_CONNECTING, TLS_HANDSHAKING, MQTT_CONNECTING, SUBSCRIBING, ACTIVE, CLOSED, RECONNECT_WAIT }

## Broker settings; set before create_host()/create_client() if needed.
var broker_host: String = "broker.hivemq.com"
var broker_tls_port: int = 8883
var broker_plain_port: int = 1883
var use_tls: bool = true
var allow_plain_fallback: bool = true
## Optional private CA chain for TLS (e.g. a self-hosted broker). Null uses
## the system trust store, which is right for broker.hivemq.com.
var tls_trusted_chain: X509Certificate = null

var room_code: String = ""
var last_status: String = ""

var _state: int = State.IDLE
var _is_host: bool = false
var _unique_id: int = 0
var _mqtt_ready: bool = false # CONNACK + SUBACK received.
var _welcomed: bool = false # Client only: host accepted us.
var _attempt_tls: bool = true
var _tried_fallback: bool = false
var _generation: int = 0 # Bumped on close/reset to abort re-entrant poll loops.

var _tcp: StreamPeerTCP = null
var _tls: StreamPeerTLS = null
var _stream: StreamPeer = null # _tls when TLS is up, otherwise _tcp.
var _timer: Timer = null
var _timer_pending: bool = false # Deferred add_child to the tree root in flight.
var _timer_cancelled: bool = false
var _timer_retry_msec: int = 0

var _in_buffer := PackedByteArray()
var _out_buffer := PackedByteArray()
var _transport_error: bool = false
var _mqtt_packet_id: int = 0
var _inflight: Dictionary = {} # MQTT packet id -> sent msec (awaiting PUBACK).
var _seq: int = 0

var _last_external_poll_msec: int = -100000
var _stage_deadline_msec: int = 0
var _last_send_msec: int = 0
var _last_recv_msec: int = 0
var _next_hello_msec: int = 0
var _welcome_deadline_msec: int = 0
var _ever_ready: bool = false
var _intentional_close: bool = false
var _reconnect_deadline_msec: int = 0
var _next_reconnect_msec: int = 0
var _reconnect_backoff_msec: int = 1000
var _next_host_hello_msec: int = 0
var _host_present: bool = false
var _host_wait_deadline_msec: int = 0

var _clients: Dictionary = {} # Host: client id -> last seen msec.
var _refuse_new_connections: bool = false

var _target_peer: int = 0
var _transfer_channel: int = 0
var _transfer_mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE

var _in_queue: Array[Dictionary] = [] # {data, peer, channel, mode}
var _last_packet_peer: int = 0
var _last_packet_channel: int = 0
var _last_packet_mode: int = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _current_packet_valid: bool = false

var _seen: Dictionary = {} # "from:seq:chunk" -> true (QoS 1 dedup).
var _seen_queue: Array[String] = []
var _reassembly: Dictionary = {} # "from:seq" -> partial packet info.

var _rng := RandomNumberGenerator.new()


static func generate_room_code(length: int = ROOM_CODE_LENGTH) -> String:
	# Unambiguous alphabet (no I/L/O/0/1) for reading aloud / typing.
	var alphabet := ROOM_CODE_ALPHABET
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var code := ""
	for i in clampi(length, ROOM_CODE_LENGTH, ROOM_CODE_LENGTH):
		code += alphabet[rng.randi_range(0, alphabet.length() - 1)]
	return code


static func is_valid_room_code(code: String) -> bool:
	if code.length() != ROOM_CODE_LENGTH:
		return false
	for ch in code:
		if not ROOM_CODE_ALPHABET.contains(ch):
			return false
	return true


static func mask_room_code(code: String) -> String:
	if code.length() < 4:
		return "***"
	return code.substr(0, 2) + "***" + code.substr(code.length() - 2)


func create_host(p_room_code: String) -> Error:
	return _create(true, p_room_code)


func create_client(p_room_code: String) -> Error:
	return _create(false, p_room_code)


func _create(p_is_host: bool, p_room_code: String) -> Error:
	if _state != State.IDLE and _state != State.CLOSED:
		return ERR_ALREADY_IN_USE
	var normalized := _normalize_room_code(p_room_code)
	if normalized.is_empty():
		return ERR_INVALID_PARAMETER
	_reset()
	_is_host = p_is_host
	room_code = normalized
	if _is_host:
		_unique_id = 1
	else:
		_unique_id = generate_unique_id()
		while _unique_id <= 1:
			_unique_id = _rng.randi_range(2, 2147483646)
	_attempt_tls = use_tls
	_tried_fallback = false
	_ensure_timer()
	return _start_attempt(_attempt_tls)


# ---------------------------------------------------------------------------
# MultiplayerPeerExtension virtuals
# ---------------------------------------------------------------------------

func _poll() -> void:
	_last_external_poll_msec = _now()
	_poll_internal()


func _on_timer_timeout() -> void:
	# The timer only drives the socket until SceneMultiplayer starts polling
	# us (i.e. the peer is assigned to multiplayer.multiplayer_peer). After
	# that it must stand down: peer_connected has to be emitted from inside
	# SceneMultiplayer's own poll(), like ENet does, or its peer bookkeeping
	# races the packets that follow.
	if _now() - _last_external_poll_msec < 150:
		return
	_poll_internal()


func _poll_internal() -> void:
	if _state == State.IDLE or _state == State.CLOSED:
		return
	if _state == State.RECONNECT_WAIT:
		if _now() > _reconnect_deadline_msec:
			_terminal_fail_now("reconnect_timeout")
			return
		if _now() >= _next_reconnect_msec:
			_tried_fallback = false
			_start_attempt(use_tls)
		return
	if _timer == null and _now() >= _timer_retry_msec:
		_ensure_timer()
	var generation := _generation

	if _state == State.TCP_CONNECTING:
		_tcp.poll()
		match _tcp.get_status():
			StreamPeerTCP.STATUS_CONNECTED:
				if _attempt_tls:
					_tls = StreamPeerTLS.new()
					var err := _tls.connect_to_stream(_tcp, broker_host,
							TLSOptions.client(tls_trusted_chain))
					if err != OK:
						_fail_before_connect("tls_start_failed_%d" % err)
						return
					_stream = _tls
					_state = State.TLS_HANDSHAKING
					_stage_deadline_msec = _now() + CONNECT_STAGE_TIMEOUT_MSEC
				else:
					_stream = _tcp
					_on_transport_ready()
			StreamPeerTCP.STATUS_ERROR:
				_fail_before_connect("tcp_connect_failed")
				return
			_:
				if _now() > _stage_deadline_msec:
					_fail_before_connect("tcp_connect_timeout")
					return
	elif _state == State.TLS_HANDSHAKING:
		_tls.poll()
		match _tls.get_status():
			StreamPeerTLS.STATUS_CONNECTED:
				_on_transport_ready()
			StreamPeerTLS.STATUS_ERROR, StreamPeerTLS.STATUS_ERROR_HOSTNAME_MISMATCH:
				_fail_before_connect("tls_handshake_failed")
				return
			StreamPeerTLS.STATUS_DISCONNECTED:
				_fail_before_connect("tls_disconnected")
				return
			_:
				if _now() > _stage_deadline_msec:
					_fail_before_connect("tls_handshake_timeout")
					return

	if _state == State.MQTT_CONNECTING or _state == State.SUBSCRIBING or _state == State.ACTIVE:
		_poll_stream()
		if generation != _generation or _state == State.CLOSED:
			return
		if _transport_error:
			_terminal_fail("connection_lost", false)
			return
		if (_state == State.MQTT_CONNECTING or _state == State.SUBSCRIBING) and _now() > _stage_deadline_msec:
			_terminal_fail("mqtt_handshake_timeout", false)
			return
		_flush_out()
		if _mqtt_ready:
			if _now() - _last_send_msec >= PING_INTERVAL_MSEC:
				_send_raw(PackedByteArray([0xC0, 0x00])) # PINGREQ
				_flush_out()
			if _now() - _last_recv_msec > BROKER_SILENCE_LIMIT_MSEC:
				_terminal_fail("broker_timeout", false)
				return
		if _is_host and _mqtt_ready and _now() >= _next_host_hello_msec:
			_next_host_hello_msec = _now() + HOST_HELLO_INTERVAL_MSEC
			_send_control(_topic_presence(), MSG_HOST_HELLO, 0, "host_hello")
			_flush_out()
		if not _is_host and _mqtt_ready and not _welcomed:
			if _now() > _welcome_deadline_msec:
				_terminal_fail("host_not_found_timeout", true)
				return
			if _now() >= _next_hello_msec:
				_send_hello()
		if not _is_host and _mqtt_ready and _welcomed and not _host_present:
			if _host_wait_deadline_msec > 0 and _now() > _host_wait_deadline_msec:
				_server_gone_now("host_did_not_return")
				return
			if _now() >= _next_hello_msec:
				_send_hello()
		_expire_reassembly()
		_prune_inflight()


func _close() -> void:
	_intentional_close = true
	if _state == State.IDLE or _state == State.CLOSED:
		_stop_timer()
		_cleanup_socket()
		_state = State.CLOSED
		return
	var peers := _known_peer_ids()
	if _mqtt_ready:
		# Graceful bye first (TCP ordering means the broker forwards it
		# before processing DISCONNECT, which suppresses the Last Will).
		if _is_host:
			_send_control(_topic_presence(), MSG_HOST_BYE, 0, "host_closed")
		else:
			_send_control(_topic_presence(), MSG_BYE, 0, "client_closed")
		_send_raw(PackedByteArray([0xE0, 0x00])) # DISCONNECT
		_flush_out()
	_generation += 1
	_state = State.CLOSED
	_mqtt_ready = false
	_welcomed = false
	_clients.clear()
	_cleanup_socket()
	_stop_timer()
	_set_status("closed")
	for peer_id in peers:
		peer_disconnected.emit(peer_id)


func _disconnect_peer(p_peer: int, _p_force: bool = false) -> void:
	if _is_host:
		if _clients.has(p_peer):
			if _mqtt_ready:
				_send_control(_topic_to_clients(), MSG_KICK, p_peer, "kicked_by_host")
				_flush_out()
			_clients.erase(p_peer)
			_set_status("peer_left:%d" % p_peer)
			peer_disconnected.emit(p_peer)
	elif p_peer == 1 and _state != State.CLOSED and _state != State.IDLE:
		# A client only has the host; disconnecting from it closes the peer.
		_close()


func _get_available_packet_count() -> int:
	if not _in_queue.is_empty():
		# A new packet cycle: get_packet_peer()/channel/mode now peek at the
		# front of the queue. SceneMultiplayer reads the sender *before*
		# calling get_packet(), so peeking must work, not just reporting the
		# last popped packet.
		_current_packet_valid = false
	return _in_queue.size()


func _get_packet_script() -> PackedByteArray:
	if _in_queue.is_empty():
		return PackedByteArray()
	var packet: Dictionary = _in_queue.pop_front()
	_last_packet_peer = packet["peer"]
	_last_packet_channel = packet["channel"]
	_last_packet_mode = packet["mode"]
	_current_packet_valid = true
	return packet["data"]


func _put_packet_script(p_buffer: PackedByteArray) -> Error:
	if _state != State.ACTIVE or not _mqtt_ready or (not _is_host and not _welcomed):
		return ERR_UNCONFIGURED
	if p_buffer.size() > MAX_PACKET_SIZE:
		return ERR_INVALID_PARAMETER
	var targets: Array[int] = [] # Envelope "to" values to publish.
	var topic := ""
	if _is_host:
		topic = _topic_to_clients()
		if _target_peer == 0:
			if _clients.is_empty():
				return OK
			targets.append(0)
		elif _target_peer == 1:
			return OK # Addressed to ourselves; nothing to relay.
		elif _target_peer > 1:
			if not _clients.has(_target_peer):
				return ERR_INVALID_PARAMETER
			targets.append(_target_peer)
		else: # Negative: broadcast to everyone except -_target_peer.
			for client_id in _clients.keys():
				if client_id != -_target_peer:
					targets.append(client_id)
			if targets.is_empty():
				return OK
	else:
		topic = _topic_to_host()
		if _target_peer == 0:
			targets.append(0)
		elif _target_peer == 1:
			targets.append(1)
		elif _target_peer < 0:
			if _target_peer == -1:
				return OK # Broadcast except the host = nobody we can reach.
			targets.append(0)
		else:
			# Star topology: clients cannot address each other directly,
			# same as an ENet client. Use a broadcast RPC and let
			# SceneMultiplayer relay it through the host.
			return ERR_INVALID_PARAMETER
	for to_id in targets:
		var err := _send_data(topic, to_id, p_buffer)
		if err != OK:
			return err
	_flush_out()
	return OK


func _get_packet_peer() -> int:
	if not _current_packet_valid and not _in_queue.is_empty():
		return _in_queue[0]["peer"]
	return _last_packet_peer


func _get_packet_channel() -> int:
	if not _current_packet_valid and not _in_queue.is_empty():
		return _in_queue[0]["channel"]
	return _last_packet_channel


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	if not _current_packet_valid and not _in_queue.is_empty():
		return _in_queue[0]["mode"] as MultiplayerPeer.TransferMode
	return _last_packet_mode as MultiplayerPeer.TransferMode


func _get_unique_id() -> int:
	return _unique_id


func _set_target_peer(p_peer: int) -> void:
	_target_peer = p_peer


func _set_transfer_channel(p_channel: int) -> void:
	_transfer_channel = p_channel


func _set_transfer_mode(p_mode: MultiplayerPeer.TransferMode) -> void:
	_transfer_mode = p_mode


func _get_transfer_channel() -> int:
	return _transfer_channel


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _transfer_mode as MultiplayerPeer.TransferMode


func _is_server() -> bool:
	return _is_host


func _is_server_relay_supported() -> bool:
	return true


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	if _state == State.ACTIVE and (_is_host or _welcomed):
		return MultiplayerPeer.CONNECTION_CONNECTED
	if _state == State.IDLE or _state == State.CLOSED:
		return MultiplayerPeer.CONNECTION_DISCONNECTED
	return MultiplayerPeer.CONNECTION_CONNECTING


func _set_refuse_new_connections(p_enable: bool) -> void:
	_refuse_new_connections = p_enable


func _is_refusing_new_connections() -> bool:
	return _refuse_new_connections


func _get_max_packet_size() -> int:
	return MAX_PACKET_SIZE


# ---------------------------------------------------------------------------
# Connection management
# ---------------------------------------------------------------------------

func _reset() -> void:
	_generation += 1
	_state = State.IDLE
	_is_host = false
	_unique_id = 0
	_mqtt_ready = false
	_welcomed = false
	_in_buffer.clear()
	_out_buffer.clear()
	_transport_error = false
	_inflight.clear()
	_clients.clear()
	_in_queue.clear()
	_seen.clear()
	_seen_queue.clear()
	_reassembly.clear()
	_target_peer = 0
	_transfer_channel = 0
	_transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	_last_packet_peer = 0
	_last_packet_channel = 0
	_last_packet_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	_current_packet_valid = false
	_refuse_new_connections = false
	_last_external_poll_msec = -100000
	_ever_ready = false
	_intentional_close = false
	_reconnect_deadline_msec = 0
	_next_reconnect_msec = 0
	_reconnect_backoff_msec = 1000
	_next_host_hello_msec = 0
	_host_present = false
	_host_wait_deadline_msec = 0
	_rng.randomize()
	_seq = _rng.randi_range(1, 1000000)


func _start_attempt(p_use_tls: bool) -> Error:
	_cleanup_socket()
	_attempt_tls = p_use_tls
	_transport_error = false
	_in_buffer.clear()
	_out_buffer.clear()
	_tcp = StreamPeerTCP.new()
	var port := broker_tls_port if p_use_tls else broker_plain_port
	_set_status("connecting_tls" if p_use_tls else "connecting_plain")
	var err := _tcp.connect_to_host(broker_host, port)
	if err == OK:
		_tcp.set_no_delay(true)
	if err != OK:
		# Synchronous failure (e.g. DNS). Same fallback rules as async.
		if p_use_tls and allow_plain_fallback and not _tried_fallback:
			_tried_fallback = true
			_set_status("tls_failed_fallback_plain:connect_error_%d" % err)
			return _start_attempt(false)
		_state = State.CLOSED
		_set_status("error:connect_failed_%d" % err)
		_stop_timer()
		return err
	_state = State.TCP_CONNECTING
	_stage_deadline_msec = _now() + CONNECT_STAGE_TIMEOUT_MSEC
	return OK


## Failure before MQTT CONNECT was sent: the Last Will is not armed yet, so
## falling back from TLS to plain TCP cannot disturb the room.
func _fail_before_connect(reason: String) -> void:
	if _attempt_tls and allow_plain_fallback and not _tried_fallback:
		_tried_fallback = true
		_set_status("tls_failed_fallback_plain:%s" % reason)
		_start_attempt(false)
	else:
		_terminal_fail(reason, false)


## v4.5: most failures are transient (minimise/lock/network/broker drop):
## schedule an auto-reconnect with the same code/id for up to 120 s instead
## of killing the room. Only after the window (or intentional close / kick /
## reject) is the failure terminal.
func _terminal_fail(reason: String, notify_peers: bool) -> void:
	if _intentional_close or reason.begins_with("rejected_by_host") or reason == "host_not_found_timeout":
		_terminal_fail_now(reason, notify_peers)
		return
	_schedule_reconnect(reason)


func _schedule_reconnect(reason: String) -> void:
	if _state == State.CLOSED:
		return
	if _reconnect_deadline_msec == 0:
		_reconnect_deadline_msec = _now() + RECONNECT_WINDOW_MSEC
	if _now() > _reconnect_deadline_msec:
		_terminal_fail_now("reconnect_timeout:" + reason)
		return
	_generation += 1
	_state = State.RECONNECT_WAIT
	_mqtt_ready = false
	_transport_error = false
	_in_buffer.clear()
	_out_buffer.clear()
	_cleanup_socket()
	_ensure_timer()
	_next_reconnect_msec = _now() + _reconnect_backoff_msec
	_set_status("reconnecting:%s" % reason)
	_reconnect_backoff_msec = mini(_reconnect_backoff_msec * 2, 15000)


func _terminal_fail_now(reason: String, notify_peers: bool = false) -> void:
	if _state == State.CLOSED:
		return
	var peers := _known_peer_ids()
	if notify_peers and _mqtt_ready:
		if _is_host:
			_send_control(_topic_presence(), MSG_HOST_BYE, 0, reason)
		else:
			_send_control(_topic_presence(), MSG_BYE, 0, reason)
		_send_raw(PackedByteArray([0xE0, 0x00])) # DISCONNECT
		_flush_out()
	_generation += 1
	_state = State.CLOSED
	_mqtt_ready = false
	_welcomed = false
	_clients.clear()
	_cleanup_socket()
	_stop_timer()
	_reconnect_deadline_msec = 0
	_set_status("error:%s" % reason)
	for peer_id in peers:
		peer_disconnected.emit(peer_id)


## The host went away (host_bye / kick) while we are a client.
## v4.5: host_left (minimise/lock/Will) is not terminal: keep the peer,
## keep hello-ing, wait up to 120 s for host_hello/welcome to return.
func _server_gone(reason: String) -> void:
	if reason == "host_left" and not _intentional_close:
		_host_present = false
		_host_wait_deadline_msec = _now() + RECONNECT_WINDOW_MSEC
		_next_hello_msec = 0
		_set_status("waiting_host_return")
		if _mqtt_ready:
			_send_hello()
		return
	_server_gone_now(reason)


func _server_gone_now(reason: String) -> void:
	if _state == State.CLOSED or _state == State.IDLE:
		return
	var was_welcomed := _welcomed
	if _mqtt_ready:
		_send_raw(PackedByteArray([0xE0, 0x00])) # DISCONNECT; host already gone.
		_flush_out()
	_generation += 1
	_state = State.CLOSED
	_mqtt_ready = false
	_welcomed = false
	_cleanup_socket()
	_stop_timer()
	_set_status("disconnected:%s" % reason)
	if was_welcomed:
		peer_disconnected.emit(1)


func _known_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	if _is_host:
		for client_id in _clients.keys():
			ids.append(client_id)
	elif _welcomed:
		ids.append(1)
	return ids


func _cleanup_socket() -> void:
	if _tls != null:
		_tls.disconnect_from_stream()
		_tls = null
	if _tcp != null:
		_tcp.disconnect_from_host()
		_tcp = null
	_stream = null


func _ensure_timer() -> void:
	if _timer != null and is_instance_valid(_timer):
		return
	_timer = null
	_timer_pending = false
	_timer_cancelled = false
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		_timer_retry_msec = _now() + 1000
		return
	var root := (loop as SceneTree).root
	if root == null:
		_timer_retry_msec = _now() + 1000
		return
	var timer := Timer.new()
	timer.wait_time = 0.05
	timer.one_shot = false
	timer.timeout.connect(_on_timer_timeout)
	_timer = timer
	_timer_pending = true
	# Deferred: create_* is often called from _ready(), while the root is
	# still busy setting up children and add_child() would fail.
	root.add_child.call_deferred(timer)
	_finish_timer_attach.call_deferred()


func _finish_timer_attach() -> void:
	_timer_pending = false
	if _timer == null or not is_instance_valid(_timer):
		_timer = null
		return
	if _timer_cancelled or _state == State.IDLE or _state == State.CLOSED:
		_stop_timer()
		if _state != State.IDLE and _state != State.CLOSED:
			_ensure_timer() # A new session started before the deferred add ran.
		return
	if _timer.is_inside_tree():
		_timer.start()
	else:
		_timer.free()
		_timer = null
		_timer_retry_msec = _now() + 1000


func _stop_timer() -> void:
	if _timer != null and is_instance_valid(_timer):
		_timer.stop()
		if _timer_pending:
			# The deferred add_child is still queued with this timer as its
			# argument; freeing it now would error. _finish_timer_attach
			# runs right after and frees it instead.
			_timer_cancelled = true
			return
		if _timer.is_inside_tree():
			_timer.queue_free()
		else:
			_timer.free()
	_timer = null
	_timer_pending = false
	_timer_cancelled = false


func _on_transport_ready() -> void:
	_state = State.MQTT_CONNECTING
	_stage_deadline_msec = _now() + CONNECT_STAGE_TIMEOUT_MSEC
	_last_recv_msec = _now()
	_send_connect()
	_flush_out()


func _set_status(text: String) -> void:
	last_status = text
	relay_status.emit(text)


func _now() -> int:
	return Time.get_ticks_msec()


func _normalize_room_code(p_room_code: String) -> String:
	var code := p_room_code.strip_edges().to_upper().replace("-", "").replace(" ", "")
	return code if is_valid_room_code(code) else ""


func _topic_to_host() -> String:
	return TOPIC_PREFIX + room_code + "/to_host"


func _topic_to_clients() -> String:
	return TOPIC_PREFIX + room_code + "/to_clients"


func _topic_presence() -> String:
	return TOPIC_PREFIX + room_code + "/presence"


# ---------------------------------------------------------------------------
# MQTT 3.1.1 wire format
# ---------------------------------------------------------------------------

func _send_connect() -> void:
	# Last Will: presence bye, QoS 1, not retained. Fires only on ungraceful
	# drop (crash, network loss, keepalive expiry), never after DISCONNECT.
	var will_type := MSG_HOST_BYE if _is_host else MSG_BYE
	var will_payload := _make_envelope(will_type, 0, 0, MultiplayerPeer.TRANSFER_MODE_RELIABLE,
			0, 0, 1, 0, "last_will".to_utf8_buffer())
	var client_id := "pv3-%s-%08x" % ["h" if _is_host else "c", _rng.randi()]
	var body := PackedByteArray()
	body.append_array(_utf8_field("MQTT"))
	body.append(4) # Protocol level 3.1.1.
	body.append(0x02 | 0x04 | 0x08) # Clean session + Will flag + Will QoS 1.
	body.append((KEEPALIVE_SECONDS >> 8) & 0xFF)
	body.append(KEEPALIVE_SECONDS & 0xFF)
	body.append_array(_utf8_field(client_id))
	body.append_array(_utf8_field(_topic_presence()))
	body.append((will_payload.size() >> 8) & 0xFF)
	body.append(will_payload.size() & 0xFF)
	body.append_array(will_payload)
	_send_raw(_mqtt_packet(0x10, body))


func _send_subscribe() -> void:
	var topics: Array[String] = []
	if _is_host:
		topics = [_topic_to_host(), _topic_presence()]
	else:
		topics = [_topic_to_clients(), _topic_presence()]
	var body := PackedByteArray()
	var packet_id := _next_mqtt_packet_id()
	body.append((packet_id >> 8) & 0xFF)
	body.append(packet_id & 0xFF)
	for topic in topics:
		body.append_array(_utf8_field(topic))
		body.append(1) # Requested QoS 1.
	_send_raw(_mqtt_packet(0x82, body))


func _publish(topic: String, payload: PackedByteArray) -> Error:
	var body := PackedByteArray()
	body.append_array(_utf8_field(topic))
	var packet_id := _next_mqtt_packet_id()
	body.append((packet_id >> 8) & 0xFF)
	body.append(packet_id & 0xFF)
	body.append_array(payload)
	var err := _send_raw(_mqtt_packet(0x32, body)) # PUBLISH, QoS 1.
	if err == OK:
		_inflight[packet_id] = _now()
	return err


func _send_puback(packet_id: int) -> void:
	_send_raw(PackedByteArray([0x40, 0x02, (packet_id >> 8) & 0xFF, packet_id & 0xFF]))


func _mqtt_packet(type_flags: int, body: PackedByteArray) -> PackedByteArray:
	var packet := PackedByteArray([type_flags])
	packet.append_array(_encode_remaining_length(body.size()))
	packet.append_array(body)
	return packet


func _encode_remaining_length(length: int) -> PackedByteArray:
	var out := PackedByteArray()
	var value := length
	while true:
		var digit := value % 128
		value /= 128
		if value > 0:
			digit |= 0x80
		out.append(digit)
		if value == 0:
			break
	return out


func _utf8_field(text: String) -> PackedByteArray:
	var bytes := text.to_utf8_buffer()
	var out := PackedByteArray([(bytes.size() >> 8) & 0xFF, bytes.size() & 0xFF])
	out.append_array(bytes)
	return out


func _next_mqtt_packet_id() -> int:
	_mqtt_packet_id = (_mqtt_packet_id % 65535) + 1
	return _mqtt_packet_id


func _send_raw(bytes: PackedByteArray) -> Error:
	if _out_buffer.size() + bytes.size() > MAX_OUT_BUFFER:
		return ERR_OUT_OF_MEMORY
	_out_buffer.append_array(bytes)
	_last_send_msec = _now()
	return OK


func _flush_out() -> void:
	if _stream == null:
		return
	while not _out_buffer.is_empty():
		var result: Array = _stream.put_partial_data(_out_buffer)
		var sent: int = result[1]
		if sent > 0:
			_out_buffer = _out_buffer.slice(sent)
			_last_send_msec = _now()
		if sent == 0:
			# Would block (or dead socket; _poll_stream detects that via
			# stream status). Leave the rest queued for the next poll.
			break


func _poll_stream() -> void:
	if _stream == null:
		_transport_error = true
		return
	for iteration in 64:
		if _tls != null:
			_tls.poll()
			var tls_status := _tls.get_status()
			if tls_status == StreamPeerTLS.STATUS_ERROR \
					or tls_status == StreamPeerTLS.STATUS_ERROR_HOSTNAME_MISMATCH \
					or tls_status == StreamPeerTLS.STATUS_DISCONNECTED:
				_transport_error = true
				return
		elif _tcp != null:
			_tcp.poll()
			if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_transport_error = true
				return
		var available := _stream.get_available_bytes()
		if available <= 0:
			break
		var result: Array = _stream.get_partial_data(mini(available, 65536))
		var data: PackedByteArray = result[1]
		if data.is_empty():
			break
		_in_buffer.append_array(data)
		if _in_buffer.size() > MAX_MQTT_PACKET * 4:
			_transport_error = true
			return
		_process_in_buffer()
		if _state == State.CLOSED:
			return


func _process_in_buffer() -> void:
	var generation := _generation
	while true:
		if _in_buffer.size() < 2:
			return
		# Decode remaining-length varint (1..4 bytes after the first byte).
		var remaining := 0
		var multiplier := 1
		var header_size := 1
		var complete := false
		for i in range(1, mini(_in_buffer.size(), 5)):
			var digit := _in_buffer[i]
			remaining += (digit & 0x7F) * multiplier
			multiplier *= 128
			header_size = i + 1
			if (digit & 0x80) == 0:
				complete = true
				break
		if not complete:
			if _in_buffer.size() >= 5:
				_transport_error = true # Malformed remaining length.
			return
		if remaining > MAX_MQTT_PACKET:
			_transport_error = true
			return
		if _in_buffer.size() < header_size + remaining:
			return # Wait for the rest of the packet.
		var type_flags := _in_buffer[0]
		var body := _in_buffer.slice(header_size, header_size + remaining)
		_in_buffer = _in_buffer.slice(header_size + remaining)
		_last_recv_msec = _now()
		_handle_mqtt_packet(type_flags, body)
		if generation != _generation or _state == State.CLOSED:
			return


func _handle_mqtt_packet(type_flags: int, body: PackedByteArray) -> void:
	match type_flags >> 4:
		2: # CONNACK
			if _state != State.MQTT_CONNECTING or body.size() < 2:
				return
			var return_code := body[1]
			if return_code != 0:
				_terminal_fail("mqtt_connack_refused_%d" % return_code, false)
				return
			_set_status("mqtt_connected")
			_state = State.SUBSCRIBING
			_stage_deadline_msec = _now() + CONNECT_STAGE_TIMEOUT_MSEC
			_send_subscribe()
			_flush_out()
		3: # PUBLISH
			_handle_mqtt_publish(type_flags, body)
		4: # PUBACK
			if body.size() >= 2:
				_inflight.erase((body[0] << 8) | body[1])
		9: # SUBACK
			if _state != State.SUBSCRIBING or body.size() < 3:
				return
			for i in range(2, body.size()):
				if body[i] == 0x80:
					_terminal_fail("mqtt_subscribe_refused", false)
					return
			_mqtt_ready = true
			_state = State.ACTIVE
			var was_reconnect := _ever_ready
			_ever_ready = true
			_reconnect_deadline_msec = 0
			_reconnect_backoff_msec = 1000
			if _is_host:
				_next_host_hello_msec = _now() + HOST_HELLO_INTERVAL_MSEC
				_set_status("host_ready:%s" % room_code)
				_send_control(_topic_presence(), MSG_HOST_HELLO, 0, "host_ready")
			else:
				_set_status("waiting_for_host:%s" % room_code)
				if not _welcomed:
					_welcome_deadline_msec = _now() + WELCOME_TIMEOUT_MSEC
				_send_hello()
			if was_reconnect:
				_set_status("reconnected")
			_flush_out()
		13: # PINGRESP
			pass
		_:
			pass # Anything else is not expected from this broker session.


func _handle_mqtt_publish(type_flags: int, body: PackedByteArray) -> void:
	if body.size() < 2:
		return
	var topic_length := (body[0] << 8) | body[1]
	if body.size() < 2 + topic_length:
		return
	var topic := body.slice(2, 2 + topic_length).get_string_from_utf8()
	var offset := 2 + topic_length
	var qos := (type_flags >> 1) & 0x03
	if qos == 1:
		if body.size() < offset + 2:
			return
		_send_puback((body[offset] << 8) | body[offset + 1])
		offset += 2
	elif qos == 2:
		return # We only subscribe at QoS 1; never expected.
	var payload := body.slice(offset)
	_handle_envelope(topic, payload)


func _prune_inflight() -> void:
	if _inflight.size() <= 1024:
		return
	var cutoff := _now() - 60000
	for packet_id in _inflight.keys():
		if _inflight[packet_id] < cutoff:
			_inflight.erase(packet_id)


# ---------------------------------------------------------------------------
# Relay envelope
# ---------------------------------------------------------------------------
# Fixed 32-byte little-endian header, then raw payload:
#   0..2  magic "PV3"        3  version        4  type       5  transfer mode
#   6..7  reserved           8  from (s32)    12  to (s32)  16  channel (s32)
#  20     sequence (u32)    24  chunk idx     26  chunk count (u16 each)
#  28     total length (u32, unchunked payload size)

func _make_envelope(msg_type: int, to_id: int, channel: int, mode: int, seq: int,
		chunk_index: int, chunk_count: int, total_length: int,
		payload: PackedByteArray) -> PackedByteArray:
	var envelope := PackedByteArray()
	envelope.resize(HEADER_SIZE)
	envelope[0] = 0x50 # 'P'
	envelope[1] = 0x56 # 'V'
	envelope[2] = 0x33 # '3'
	envelope[3] = ENVELOPE_VERSION
	envelope[4] = msg_type
	envelope[5] = mode & 0xFF
	envelope.encode_s32(8, _unique_id)
	envelope.encode_s32(12, to_id)
	envelope.encode_s32(16, channel)
	envelope.encode_u32(20, seq)
	envelope.encode_u16(24, chunk_index)
	envelope.encode_u16(26, chunk_count)
	envelope.encode_u32(28, total_length)
	envelope.append_array(payload)
	return envelope


func _next_seq() -> int:
	_seq += 1
	if _seq > 2000000000:
		_seq = 1
	return _seq


func _send_control(topic: String, msg_type: int, to_id: int, text: String) -> void:
	var payload := text.to_utf8_buffer()
	var envelope := _make_envelope(msg_type, to_id, 0,
			MultiplayerPeer.TRANSFER_MODE_RELIABLE, _next_seq(), 0, 1,
			payload.size(), payload)
	_publish(topic, envelope)


func _send_hello() -> void:
	_next_hello_msec = _now() + HELLO_RETRY_MSEC
	_send_control(_topic_presence(), MSG_HELLO, 1, "hello")
	_flush_out()


func _send_data(topic: String, to_id: int, buffer: PackedByteArray) -> Error:
	var seq := _next_seq()
	if buffer.size() <= CHUNK_THRESHOLD:
		var envelope := _make_envelope(MSG_DATA, to_id, _transfer_channel,
				_transfer_mode, seq, 0, 1, buffer.size(), buffer)
		return _publish(topic, envelope)
	var chunk_count := int(ceil(float(buffer.size()) / float(CHUNK_SIZE)))
	for index in chunk_count:
		var start := index * CHUNK_SIZE
		var chunk := buffer.slice(start, mini(start + CHUNK_SIZE, buffer.size()))
		var envelope := _make_envelope(MSG_DATA, to_id, _transfer_channel,
				_transfer_mode, seq, index, chunk_count, buffer.size(), chunk)
		var err := _publish(topic, envelope)
		if err != OK:
			return err
	return OK


func _handle_envelope(topic: String, payload: PackedByteArray) -> void:
	if payload.size() < HEADER_SIZE:
		return
	if payload[0] != 0x50 or payload[1] != 0x56 or payload[2] != 0x33:
		return
	if payload[3] != ENVELOPE_VERSION:
		return
	var msg_type := payload[4]
	var mode := payload[5]
	var from_id := payload.decode_s32(8)
	var to_id := payload.decode_s32(12)
	var channel := payload.decode_s32(16)
	var seq := payload.decode_u32(20)
	var chunk_index := payload.decode_u16(24)
	var chunk_count := payload.decode_u16(26)
	var total_length := payload.decode_u32(28)
	var data := payload.slice(HEADER_SIZE)

	if from_id == _unique_id:
		return # Our own presence traffic echoed back by the broker.
	if seq != 0 and _is_duplicate(from_id, seq, chunk_index):
		return # QoS 1 redelivery. (seq 0 = Last Will, handled idempotently.)

	match msg_type:
		MSG_HELLO:
			if _is_host and topic == _topic_presence():
				_host_handle_hello(from_id)
		MSG_WELCOME:
			if not _is_host and topic == _topic_to_clients() and from_id == 1 \
					and to_id == _unique_id:
				var first_welcome := not _welcomed
				_welcomed = true
				_host_present = true
				_host_wait_deadline_msec = 0
				if first_welcome:
					_set_status("connected:%s" % room_code)
					peer_connected.emit(1)
				else:
					_set_status("host_returned")
		MSG_REJECT:
			if not _is_host and topic == _topic_to_clients() and from_id == 1 \
					and to_id == _unique_id and not _welcomed:
				_terminal_fail("rejected_by_host:%s" % data.get_string_from_utf8(), true)
		MSG_KICK:
			if not _is_host and topic == _topic_to_clients() and from_id == 1 \
					and to_id == _unique_id:
				_server_gone("kicked_by_host")
		MSG_HOST_HELLO:
			if _is_host:
				# Another host is using this room code.
				_set_status("another_host_in_room")
			elif _mqtt_ready and (not _welcomed or not _host_present):
				if not _welcomed:
					_set_status("host_seen")
				_send_hello()
		MSG_HOST_BYE:
			if _is_host:
				_set_status("another_host_in_room")
			elif topic == _topic_presence() and from_id == 1:
				if _welcomed:
					_server_gone("host_left")
				else:
					# Host may be minimised/locked and return: keep searching
					# until the 70 s welcome deadline instead of failing now.
					_host_present = false
					_set_status("waiting_host_return")
					_next_hello_msec = 0
		MSG_BYE:
			if _is_host and topic == _topic_presence() and _clients.has(from_id):
				_clients.erase(from_id)
				_set_status("peer_left:%d" % from_id)
				peer_disconnected.emit(from_id)
		MSG_DATA:
			_handle_data(topic, from_id, to_id, channel, mode, seq,
					chunk_index, chunk_count, total_length, data)


func _host_handle_hello(client_id: int) -> void:
	if client_id <= 1:
		return
	if _clients.has(client_id):
		# Hello retry (our welcome may have been lost): resend the welcome,
		# do not emit peer_connected again.
		_clients[client_id] = _now()
		_send_control(_topic_to_clients(), MSG_WELCOME, client_id, "welcome")
		_flush_out()
		return
	if _refuse_new_connections:
		_send_control(_topic_to_clients(), MSG_REJECT, client_id, "refusing_new_connections")
		_flush_out()
		return
	if _clients.size() >= MAX_CLIENTS:
		_send_control(_topic_to_clients(), MSG_REJECT, client_id, "room_full")
		_flush_out()
		return
	# Register and queue the welcome before emitting peer_connected, so RPCs
	# the game sends from its peer_connected handler are queued after it.
	_clients[client_id] = _now()
	_send_control(_topic_to_clients(), MSG_WELCOME, client_id, "welcome")
	_flush_out()
	_set_status("peer_joined:%d" % client_id)
	peer_connected.emit(client_id)


func _handle_data(topic: String, from_id: int, to_id: int, channel: int, mode: int,
		seq: int, chunk_index: int, chunk_count: int, total_length: int,
		data: PackedByteArray) -> void:
	if _is_host:
		if topic != _topic_to_host() or not _clients.has(from_id):
			return # Data only from clients that completed the hello handshake.
		if to_id != 0 and to_id != 1:
			return
		_clients[from_id] = _now()
	else:
		if topic != _topic_to_clients() or from_id != 1 or not _welcomed:
			return
		if to_id != 0 and to_id != _unique_id:
			return # Addressed to another client; every client sees it, only
			# the addressee (or everyone, for to_id == 0) delivers it.
	if total_length > MAX_PACKET_SIZE or chunk_count == 0 or chunk_count > 1024 \
			or chunk_index >= chunk_count:
		return
	if chunk_count == 1:
		if data.size() != total_length:
			return
		_deliver_packet(from_id, channel, mode, data)
		return
	# Chunked packet: reassemble.
	var key := "%d:%d" % [from_id, seq]
	var partial: Dictionary = _reassembly.get(key, {})
	if partial.is_empty():
		var parts: Array = []
		parts.resize(chunk_count)
		partial = {
			"from": from_id, "channel": channel, "mode": mode,
			"total": total_length, "count": chunk_count, "parts": parts,
			"received": 0, "created": _now(),
		}
		_reassembly[key] = partial
	elif partial["count"] != chunk_count or partial["total"] != total_length:
		return
	var parts: Array = partial["parts"]
	var existing: Variant = parts[chunk_index]
	if existing != null and not (existing as PackedByteArray).is_empty():
		return
	parts[chunk_index] = data
	partial["parts"] = parts
	partial["received"] = int(partial["received"]) + 1
	_reassembly[key] = partial
	if int(partial["received"]) < chunk_count:
		return
	_reassembly.erase(key)
	var assembled := PackedByteArray()
	for part in parts:
		assembled.append_array(part)
	if assembled.size() != total_length:
		_set_status("error:chunk_reassembly_size_mismatch")
		return
	_deliver_packet(from_id, channel, mode, assembled)


func _deliver_packet(from_id: int, channel: int, mode: int, data: PackedByteArray) -> void:
	if _in_queue.size() >= MAX_IN_QUEUE:
		_set_status("error:incoming_queue_full")
		return
	_in_queue.append({
		"data": data,
		"peer": from_id,
		"channel": channel,
		"mode": clampi(mode, 0, 2),
	})


func _is_duplicate(from_id: int, seq: int, chunk_index: int) -> bool:
	var key := "%d:%d:%d" % [from_id, seq, chunk_index]
	if _seen.has(key):
		return true
	_seen[key] = true
	_seen_queue.append(key)
	if _seen_queue.size() > 8192:
		for i in 1024:
			_seen.erase(_seen_queue[i])
		_seen_queue = _seen_queue.slice(1024)
	return false


func _expire_reassembly() -> void:
	if _reassembly.is_empty():
		return
	var cutoff := _now() - REASSEMBLY_TIMEOUT_MSEC
	for key in _reassembly.keys():
		if int(_reassembly[key]["created"]) < cutoff:
			_reassembly.erase(key)
