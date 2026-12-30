import AuthenticationServices
import CryptoKit
import Foundation
import SwiftUI
import UIKit

/// Cloud identity (v0.100.40 prep): Google sign-in for the
/// hosted identity service, separate from the core (Mac)
/// sign-in — either can be signed in without the other, and
/// signing out of one never touches the other.
///
/// Flow: ASWebAuthenticationSession straight to Google with
/// the public iOS OAuth client and PKCE (S256, no client
/// secret — an iOS client has none), the authorization code
/// exchanged at Google's token endpoint, then the Google
/// id_token posted to the identity backend, which returns
/// its own JWT plus a per-device credential. The device
/// credential, the JWT, and the identity summary live in
/// this iPhone's Keychain (the existing `Keychain` helper);
/// the JWT is refreshed from the device credential when it
/// nears expiry or the backend refuses it. No credential
/// ever goes to the Watch — only role/tenant words ride the
/// snapshot.
///
/// Honest limits: the Portal/board does not accept this JWT
/// server-side yet, so board data still rides the pasted
/// Portal token; the UI says "JWT ready for board", never
/// that board-via-JWT works. Synthetic/demo data only.
struct CloudIdentity: Codable, Equatable {
    var userId: String
    var tenantId: String
    var deviceId: String
    var role: String
    var email: String?

    /// "startek_admin · tenant <id>" plus the email when known.
    var summaryLine: String {
        var parts = [role, "tenant \(tenantId)"]
        if let email, !email.isEmpty { parts.insert(email, at: 0) }
        return parts.joined(separator: " · ")
    }
}

@MainActor
final class CloudIdentityStore: NSObject, ObservableObject {
    static let shared = CloudIdentityStore()

    /// Public iOS OAuth client (bundle
    /// com.startekenterprises.gus). Public by design: the
    /// PKCE verifier, not a secret, proves this app.
    static let googleClientID =
        "721303561877-s8gv1fprbemrs92d8t3rs3bi2nnb0rgo.apps.googleusercontent.com"
    /// Reversed-client-id redirect scheme Google requires
    /// for iOS clients; also registered in Info.plist.
    static let redirectScheme =
        "com.googleusercontent.apps.721303561877-s8gv1fprbemrs92d8t3rs3bi2nnb0rgo"
    private static let redirectURI = redirectScheme + ":/oauth2redirect"
    private static let backendBase = "https://id.startekenterprises.com"

    private enum Keys {
        static let identity = "gus.cloud.identity"
        static let deviceCredential = "gus.cloud.deviceCredential"
        static let jwt = "gus.cloud.jwt"
    }

    @Published private(set) var identity: CloudIdentity?
    @Published private(set) var hasCloudJWT = false
    @Published private(set) var busy = false
    @Published private(set) var errorText: String?

    private var authSession: ASWebAuthenticationSession?
    private let presentationProvider = CloudAuthPresentationProvider()

    override init() {
        super.init()
        if let raw = Keychain.read(Keys.identity),
           let data = raw.data(using: .utf8) {
            identity = try? JSONDecoder().decode(CloudIdentity.self, from: data)
        }
        hasCloudJWT = !(Keychain.read(Keys.jwt) ?? "").isEmpty
    }

    var isSignedIn: Bool { identity != nil }

    /// Wellness-skin context line for the Caretaker /
    /// Personal Trainer personas or Caretaker mode: the
    /// same cloud identity, wearing the wellness skin.
    /// Synthetic note included — no real health data yet.
    static func wellnessSkinLine(personaID: String?,
                                 caretakerMode: Bool) -> String? {
        if caretakerMode || personaID == "caretaker" {
            return "Wellness skin: AI Caretaker. Synthetic/demo data only — no real health data."
        }
        if personaID == "personal-trainer" {
            return "Wellness skin: Personal Trainer. Synthetic/demo data only — no real health data."
        }
        return nil
    }

    // MARK: - Sign in / out

    func signInWithGoogle() async {
        guard !busy else { return }
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let verifier = Self.randomBase64URL(byteCount: 32)
            let state = UUID().uuidString
            let code = try await authorizeWithGoogle(
                verifier: verifier, state: state)
            let idToken = try await exchangeCodeAtGoogle(
                code: code, verifier: verifier)
            try await exchangeIDTokenWithBackend(idToken)
            await refreshMe()
        } catch let error as CloudAuthError {
            if case .cancelled = error { return }
            errorText = error.plainWords
        } catch {
            errorText = "Google sign-in didn't finish. Check the connection and try again."
        }
    }

    /// Signs out the CLOUD identity only: Keychain entries
    /// for this device are cleared and Google can be used
    /// again any time (reversible). The core sign-in, the
    /// board's Portal token, and everything local stay.
    func signOutCloudIdentity() {
        Keychain.write(Keys.identity, "")
        Keychain.write(Keys.deviceCredential, "")
        Keychain.write(Keys.jwt, "")
        identity = nil
        hasCloudJWT = false
        errorText = nil
    }

    // MARK: - Google OAuth (PKCE)

    private func authorizeWithGoogle(verifier: String,
                                     state: String) async throws -> String {
        let challenge = Self.base64URL(
            Data(SHA256.hash(data: Data(verifier.utf8))))
        var components = URLComponents(
            string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: Self.googleClientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: UUID().uuidString),
        ]
        guard let url = components.url else { throw CloudAuthError.badURL }
        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: Self.redirectScheme
            ) { callbackURL, error in
                if let callbackURL {
                    cont.resume(returning: callbackURL)
                } else if let authError = error as? ASWebAuthenticationSessionError,
                          authError.code == .canceledLogin {
                    cont.resume(throwing: CloudAuthError.cancelled)
                } else {
                    cont.resume(throwing: CloudAuthError.googleRefused)
                }
            }
            session.presentationContextProvider = presentationProvider
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            if !session.start() {
                cont.resume(throwing: CloudAuthError.googleRefused)
            }
        }
        authSession = nil
        let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems ?? []
        func value(_ name: String) -> String? {
            query.first { $0.name == name }?.value
        }
        guard value("state") == state else {
            throw CloudAuthError.stateMismatch
        }
        guard let code = value("code"), !code.isEmpty else {
            throw CloudAuthError.googleRefused
        }
        return code
    }

    private func exchangeCodeAtGoogle(code: String,
                                      verifier: String) async throws -> String {
        let form = [
            "code": code,
            "client_id": Self.googleClientID,
            "redirect_uri": Self.redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ]
        let data = try await Self.postForm(
            "https://oauth2.googleapis.com/token", form: form)
        struct TokenReply: Decodable { let id_token: String? }
        guard let idToken = (try? JSONDecoder().decode(
            TokenReply.self, from: data))?.id_token, !idToken.isEmpty
        else { throw CloudAuthError.googleRefused }
        return idToken
    }

    // MARK: - Identity backend

    private func exchangeIDTokenWithBackend(_ idToken: String) async throws {
        let data = try await Self.postJSON(
            Self.backendBase + "/auth/google/ios",
            body: ["idToken": idToken,
                   "deviceName": UIDevice.current.name])
        struct Reply: Decodable {
            let jwt: String
            let deviceCredential: String
            let userId: FlexibleString
            let tenantId: FlexibleString
            let deviceId: FlexibleString
            let role: String
            let email: String?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data)
        else { throw CloudAuthError.backendRefused(0) }
        // The email claim rides the Google id_token when the
        // backend doesn't echo it; /api/me can refine it.
        let email = reply.email ?? Self.jwtClaim(idToken, "email")
        let identity = CloudIdentity(
            userId: reply.userId.value, tenantId: reply.tenantId.value,
            deviceId: reply.deviceId.value, role: reply.role, email: email)
        Keychain.write(Keys.deviceCredential, reply.deviceCredential)
        Keychain.write(Keys.jwt, reply.jwt)
        save(identity)
        hasCloudJWT = true
    }

    /// A usable JWT: the stored one while it has life left,
    /// else a fresh one from the device credential
    /// (POST /auth/refresh). Nil when signed out or the
    /// refresh is refused.
    func validJWT(forceRefresh: Bool = false) async -> String? {
        let stored = Keychain.read(Keys.jwt) ?? ""
        if !forceRefresh, !stored.isEmpty, !Self.jwtExpiringSoon(stored) {
            return stored
        }
        guard let identity,
              let credential = Keychain.read(Keys.deviceCredential),
              !credential.isEmpty,
              let data = try? await Self.postJSON(
                Self.backendBase + "/auth/refresh",
                body: ["deviceId": identity.deviceId,
                       "deviceCredential": credential]),
              let reply = try? JSONDecoder().decode(
                RefreshReply.self, from: data), !reply.jwt.isEmpty
        else {
            if stored.isEmpty { hasCloudJWT = false }
            return stored.isEmpty ? nil : stored
        }
        Keychain.write(Keys.jwt, reply.jwt)
        hasCloudJWT = true
        return reply.jwt
    }

    private struct RefreshReply: Decodable { let jwt: String }

    /// GET /api/me with the JWT (one forced refresh + retry
    /// on a refusal), folding any email/role/tenant it
    /// reports back into the stored identity. Best-effort:
    /// a failure leaves the sign-in standing and says so.
    func refreshMe() async {
        guard identity != nil else { return }
        for attempt in 0...1 {
            guard let jwt = await validJWT(forceRefresh: attempt == 1)
            else { return }
            do {
                let data = try await Self.getJSON(
                    Self.backendBase + "/api/me", bearer: jwt)
                applyMe(data)
                return
            } catch let error as CloudAuthError {
                if attempt == 0, error.isAuthRefusal { continue }
                errorText = "Signed in to the cloud, but /api/me didn't answer (\(error.plainWords))."
                return
            } catch {
                return
            }
        }
    }

    private func applyMe(_ data: Data) {
        guard var current = identity,
              let object = (try? JSONSerialization.jsonObject(with: data))
                as? [String: Any] else { return }
        if let email = Self.findString(object, keys: ["email"]) {
            current.email = email
        }
        if let role = Self.findString(object, keys: ["role"]) {
            current.role = role
        }
        if let tenant = Self.findString(
            object, keys: ["tenantId", "tenant_id", "tenant"]) {
            current.tenantId = tenant
        }
        save(current)
    }

    private func save(_ newIdentity: CloudIdentity) {
        identity = newIdentity
        if let data = try? JSONEncoder().encode(newIdentity),
           let raw = String(data: data, encoding: .utf8) {
            Keychain.write(Keys.identity, raw)
        }
    }

    // MARK: - HTTP + encoding helpers

    private static func postJSON(_ urlString: String,
                                 body: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: urlString)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request)
    }

    private static func postForm(_ urlString: String,
                                 form: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: urlString)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded",
                         forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics
            .union(CharacterSet(charactersIn: "-._~"))
        request.httpBody = form
            .map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
            }
            .joined(separator: "&")
            .data(using: .utf8)
        return try await send(request)
    }

    private static func getJSON(_ urlString: String,
                                bearer: String) async throws -> Data {
        var request = URLRequest(url: URL(string: urlString)!)
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        return try await send(request)
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw CloudAuthError.backendRefused(status)
        }
        return data
    }

    private static func findString(_ object: [String: Any],
                                   keys: [String]) -> String? {
        for key in keys {
            if let value = object[key] as? String, !value.isEmpty {
                return value
            }
            if let value = object[key] as? NSNumber {
                return value.stringValue
            }
        }
        for value in object.values {
            if let nested = value as? [String: Any],
               let found = findString(nested, keys: keys) {
                return found
            }
        }
        return nil
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomBase64URL(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return base64URL(Data(bytes))
    }

    private static func jwtPayload(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func jwtClaim(_ jwt: String, _ claim: String) -> String? {
        jwtPayload(jwt)?[claim] as? String
    }

    private static func jwtExpiringSoon(_ jwt: String) -> Bool {
        guard let exp = jwtPayload(jwt)?["exp"] as? NSNumber else {
            return false
        }
        return exp.doubleValue < Date().timeIntervalSince1970 + 60
    }
}

/// Ids arrive as strings or numbers depending on the
/// backend's mood; both decode to their plain words.
private struct FlexibleString: Decodable {
    let value: String
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            value = string
        } else if let int = try? container.decode(Int.self) {
            value = String(int)
        } else {
            value = String(try container.decode(Double.self))
        }
    }
}

enum CloudAuthError: Error {
    case cancelled
    case badURL
    case stateMismatch
    case googleRefused
    case backendRefused(Int)

    var isAuthRefusal: Bool {
        if case .backendRefused(let status) = self {
            return status == 401 || status == 403
        }
        return false
    }

    var plainWords: String {
        switch self {
        case .cancelled:
            return "Google sign-in was cancelled."
        case .badURL, .stateMismatch, .googleRefused:
            return "Google didn't complete the sign-in. Try again."
        case .backendRefused(let status):
            return status == 0
                ? "The identity service answered in a shape GUS didn't recognize."
                : "The identity service refused the sign-in (HTTP \(status))."
        }
    }
}

/// The window ASWebAuthenticationSession presents from:
/// the key window of the active scene.
final class CloudAuthPresentationProvider: NSObject,
    ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(
        for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let key = scene.windows.first(where: { $0.isKeyWindow }) {
                return key
            }
        }
        return scenes.first?.windows.first ?? UIWindow()
    }
}

/// The cloud-account block shared by Login and Settings:
/// Google sign-in when signed out; email/role/tenant plus
/// a separate, reversible cloud sign-out when signed in.
/// Small on purpose — one job, honest words.
struct CloudIdentityView: View {
    @ObservedObject private var cloud = CloudIdentityStore.shared

    private var skinLine: String? {
        CloudIdentityStore.wellnessSkinLine(
            personaID: LocalBrain.activeStarter?.id,
            caretakerMode: UserDefaults.standard.bool(
                forKey: "gus.caretaker.enabled"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let identity = cloud.identity {
                Label("Cloud identity signed in", systemImage: "checkmark.circle")
                    .font(.subheadline)
                Text(identity.summaryLine)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(cloud.hasCloudJWT
                     ? "Cloud JWT on this iPhone, refreshed from its device credential in the Keychain. JWT ready for board — the Portal doesn't accept it yet, so board data still uses your pasted Portal token."
                     : "No cloud JWT stored yet; it refreshes from this device's Keychain credential.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button(role: .destructive) {
                    cloud.signOutCloudIdentity()
                } label: {
                    Text("Sign out cloud identity")
                }
                Text("Cloud sign-out is separate from signing out of your core, and reversible — Continue with Google signs back in. Your core connection and Portal token stay.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Button {
                    Task { await cloud.signInWithGoogle() }
                } label: {
                    Text(cloud.busy ? "One moment…" : "Continue with Google")
                        .frame(maxWidth: 280)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(cloud.busy)
                Text("Cloud identity is separate from your core sign-in: Google proves who you are to the hosted service (role + tenant), your Mac core stays yours. Synthetic/demo data only for now.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let skinLine {
                Text(skinLine)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let error = cloud.errorText {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
        .task { await cloud.refreshMe() }
    }
}
