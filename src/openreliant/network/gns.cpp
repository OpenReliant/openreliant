// The transport owns sockets. Zig owns admission, input validation and the simulation.
#include "gns_common.h"
#include <cstdio>
#include <steam/steamnetworkingcustomsignaling.h>
#if defined(_WIN32)
#include <conio.h>
#else
#include <poll.h>
#include <unistd.h>
#endif

enum class Status : int { incoming, authenticated, closed, unverified, lost, dropped, under_way, full };
extern "C" void session_status(uint32_t conn, Status status, const char *identity);
enum class LogLevel : int { err, warn, info };
// Logs what the transport says. It can come from the transport's own thread.
extern "C" void session_log(LogLevel level, const char *message);
extern "C" bool OpenReliant_SetTransportRoot(const char *key, size_t size);
extern "C" void OpenReliant_ClearTransportRoot();
extern "C" bool OpenReliant_SetTransportCertificate(const void *certificate, int size);
using DatagramHandler = int (*)(const uint8_t *packet, int size, const uint8_t *from, uint8_t *answer, int capacity);
extern "C" void OpenReliant_SetDatagramHandler(DatagramHandler handler);

// Why one side closes a connection, which the other side reads with the close.
enum class Reason : int { none, lag, under_way, full };

// The transport's code for a reason of the game's own.
constexpr int end_code(Reason reason) { return k_ESteamNetConnectionEnd_App_Min + static_cast<int>(reason); }

static Status closed_status(int code) {
    switch (code) {
        case end_code(Reason::lag): return Status::dropped;
        case end_code(Reason::under_way): return Status::under_way;
        case end_code(Reason::full): return Status::full;
        default: return Status::closed;
    }
}

// The host sends about 2 KB a step, so what one side holds unread covers a second of frames that
// take too long. What doesn't fit is lost.
constexpr int received_messages = 128;
constexpr int received_bytes = 64 * 1024;
// A pilot whose connection can't keep up fills this, which is how the host finds it.
constexpr int unsent_bytes = 4096;

static void report(ESteamNetworkingSocketsDebugOutputType type, const char *message) {
    session_log(type <= k_ESteamNetworkingSocketsDebugOutputType_Error ? LogLevel::err : LogLevel::warn, message);
}

static void log_end(const SteamNetConnectionInfo_t &info) {
    char message[k_cchSteamNetworkingMaxConnectionCloseReason + 64];
    snprintf(message, sizeof message, "connection %s, reason %d: %s",
             info.m_eState == k_ESteamNetworkingConnectionState_ClosedByPeer ? "closed by the other side" : "lost",
             info.m_eEndReason, info.m_szEndDebug);
    session_log(LogLevel::info, message);
}

static void changed(SteamNetConnectionStatusChangedCallback_t *event) {
    auto conn = event->m_hConn;
    const auto &info = event->m_info;
    switch (info.m_eState) {
        case k_ESteamNetworkingConnectionState_Connecting:
            if (info.m_hListenSocket != k_HSteamListenSocket_Invalid)
                session_status(conn, Status::incoming, nullptr);
            break;
        case k_ESteamNetworkingConnectionState_Connected: {
            if (const char *identity = openreliant::gns::authenticated_identity(info))
                session_status(conn, Status::authenticated, identity);
            else if ((info.m_nFlags & k_nSteamNetworkConnectionInfoFlags_Unauthenticated) &&
                     !(info.m_nFlags & k_nSteamNetworkConnectionInfoFlags_Unencrypted))
                session_status(conn, Status::unverified, nullptr);
            else
                session_status(conn, Status::closed, nullptr);
            break;
        }
        case k_ESteamNetworkingConnectionState_ClosedByPeer:
            log_end(info);
            session_status(conn, closed_status(info.m_eEndReason), nullptr);
            break;
        case k_ESteamNetworkingConnectionState_ProblemDetectedLocally:
            log_end(info);
            session_status(conn, Status::lost, nullptr);
            break;
        default:
            break;
    }
}

extern "C" bool session_set_certificate(const uint8_t *certificate, int size) {
    return OpenReliant_SetTransportCertificate(certificate, size);
}

extern "C" bool session_init(const char *root, size_t root_size,
                             const uint8_t *certificate, int size, int max_message) {
    SteamNetworkingErrMsg error{};
    if (!GameNetworkingSockets_Init(nullptr, error)) return false;
    auto *utils = SteamNetworkingUtils();
    utils->SetDebugOutputFunction(k_ESteamNetworkingSocketsDebugOutputType_Warning, report);
    const bool configured =
        (root ? OpenReliant_SetTransportRoot(root, root_size) : !certificate) &&
        openreliant::gns::require_encryption(utils) &&
        openreliant::gns::receive_limits(max_message, received_messages, received_bytes) &&
        utils->SetGlobalConfigValueInt32(k_ESteamNetworkingConfig_SendBufferSize, unsent_bytes) &&
        utils->SetGlobalCallback_SteamNetConnectionStatusChanged(changed) &&
        (!certificate || session_set_certificate(certificate, size));
    if (!configured) {
        GameNetworkingSockets_Kill();
        OpenReliant_ClearTransportRoot();
    }
    return configured;
}

extern "C" void session_deinit() {
    GameNetworkingSockets_Kill();
    OpenReliant_ClearTransportRoot();
}

extern "C" uint32_t session_open(const char *address, bool host) {
    SteamNetworkingIPAddr endpoint;
    if (!endpoint.ParseString(address) || !endpoint.m_port) return 0;
    auto *net = SteamNetworkingSockets();
    if (host) return net->CreateListenSocketIP(endpoint, 0, nullptr);
    return net->ConnectByIPAddress(endpoint, 0, nullptr);
}

extern "C" bool session_local_pair(uint32_t *server, uint32_t *client) {
    return SteamNetworkingSockets()->CreateSocketPair(server, client, false, nullptr, nullptr);
}

extern "C" bool session_peer_ip(uint32_t conn, uint8_t *address) {
    SteamNetConnectionInfo_t info{};
    if (!SteamNetworkingSockets()->GetConnectionInfo(conn, &info)) return false;
    std::memcpy(address, info.m_addrRemote.m_ipv6, sizeof(info.m_addrRemote.m_ipv6));
    return true;
}

extern "C" int session_ping_ms(uint32_t conn) {
    SteamNetConnectionRealTimeStatus_t status{};
    return SteamNetworkingSockets()->GetConnectionRealTimeStatus(conn, &status, 0, nullptr) ==
                   k_EResultOK
               ? status.m_nPing
               : -1;
}

extern "C" void session_datagram_handler(DatagramHandler handler) {
    OpenReliant_SetDatagramHandler(handler);
}

// --- Connections through ICE ---------------------------------------------------------------
//
// A host behind a router has no address a player can connect to. Both sides then open an ICE
// connection, and something else has to carry its signals between them: the directory's
// rendezvous. Zig owns that. Here a signal the transport wants sent is handed to Zig with the
// number of the exchange it belongs to, and a signal Zig received is handed to the transport.

// Hands Zig a signal to send in `exchange`. Called on the transport's thread.
extern "C" bool session_signal_out(uint32_t exchange, const uint8_t *signal, int size);

namespace {
class Signals final : public ISteamNetworkingConnectionSignaling {
  public:
    explicit Signals(uint32_t exchange) : exchange(exchange) {}
    bool SendSignal(HSteamNetConnection, const SteamNetConnectionInfo_t &, const void *signal, int size) override {
        return session_signal_out(exchange, static_cast<const uint8_t *>(signal), size);
    }
    void Release() override { delete this; }

  private:
    uint32_t exchange;
};

// The exchange whose signal the transport is reading, which a new connection's signals go back
// through.
thread_local uint32_t reading_exchange;

class Incoming final : public ISteamNetworkingSignalingRecvContext {
    ISteamNetworkingConnectionSignaling *OnConnectRequest(HSteamNetConnection, const SteamNetworkingIdentity &, int port) override {
        return port == 0 ? new Signals(reading_exchange) : nullptr;
    }
    void SendRejectionSignal(const SteamNetworkingIdentity &, const void *, int) override {}
};
}

// Turns ICE on, with the STUN servers each side learns its public address from. Only public
// addresses are offered, so that a machine's addresses on its own network stay private, unless
// `local` asks for those too, as a directory on this machine does for a test.
extern "C" bool session_ice_enable(const char *stun_servers, bool local) {
    auto *utils = SteamNetworkingUtils();
    constexpr int native = 1;
    const int offered = k_nSteamNetworkingConfig_P2P_Transport_ICE_Enable_Public |
                        (local ? k_nSteamNetworkingConfig_P2P_Transport_ICE_Enable_Private : 0);
    return utils->SetGlobalConfigValueInt32(k_ESteamNetworkingConfig_P2P_Transport_ICE_Implementation, native) &&
           utils->SetGlobalConfigValueInt32(k_ESteamNetworkingConfig_P2P_Transport_ICE_Enable, offered) &&
           utils->SetGlobalConfigValueString(k_ESteamNetworkingConfig_P2P_STUN_ServerList, stun_servers);
}

// A host's listener for ICE connections, beside its IP one.
extern "C" uint32_t session_ice_listen() { return SteamNetworkingSockets()->CreateListenSocketP2P(0, 0, nullptr); }

// A player's connection to the host at the other end of `exchange`.
extern "C" uint32_t session_ice_connect(uint32_t exchange) {
    return SteamNetworkingSockets()->ConnectP2PCustomSignaling(new Signals(exchange), nullptr, 0, 0, nullptr);
}

// Gives the transport a signal received in `exchange`. A host's first one opens a connection.
extern "C" bool session_signal_in(uint32_t exchange, const uint8_t *signal, int size) {
    static Incoming incoming;
    reading_exchange = exchange;
    return SteamNetworkingSockets()->ReceivedP2PCustomSignal(signal, size, &incoming);
}

extern "C" void session_listen_close(uint32_t listener) {
    SteamNetworkingSockets()->CloseListenSocket(listener);
}

extern "C" bool session_accept(uint32_t conn) {
    return SteamNetworkingSockets()->AcceptConnection(conn) == k_EResultOK;
}

extern "C" void session_close(uint32_t conn, Reason reason) {
    SteamNetworkingSockets()->CloseConnection(conn, end_code(reason), nullptr, false);
}

extern "C" void session_poll() { SteamNetworkingSockets()->RunCallbacks(); }

extern "C" bool session_send(uint32_t conn, const uint8_t *bytes, int size, bool reliable) {
    return openreliant::gns::send(conn, 0, bytes, size, reliable);
}

extern "C" int session_receive(uint32_t conn, uint8_t *bytes, int capacity, int64_t *age) {
    uint16_t lane;
    return openreliant::gns::receive(conn, bytes, capacity, lane, age);
}

extern "C" uint8_t session_key() {
#if defined(_WIN32)
    return _kbhit() ? static_cast<uint8_t>(_getch()) : 0;
#else
    pollfd input{STDIN_FILENO, POLLIN, 0};
    uint8_t key = 0;
    if (poll(&input, 1, 0) == 1 && (input.revents & POLLIN)) {
        if (read(STDIN_FILENO, &key, 1) != 1) return 0;
    }
    return key;
#endif
}
