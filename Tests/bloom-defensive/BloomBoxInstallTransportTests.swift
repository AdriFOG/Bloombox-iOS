import Foundation

@main enum TransportTests {
    static func main() {
        let remote = URL(string: "https://example.org/manifest")!
        let local = URL(string: "http://192.168.1.8:8000/app.ipa")!
        for value in ["http://localhost", "http://[::1]", "http://172.16.0.1", "http://box.local", "https://example.com"] {
            precondition(BloomBoxInstallTransport.accepts(URL(string: value)!))
        }
        precondition(BloomBoxInstallTransport.accepts(local, from: local))
        precondition(!BloomBoxInstallTransport.accepts(local, from: remote))
        precondition(!BloomBoxInstallTransport.accepts(URL(string: "http://example.org")!))
        precondition(BloomBoxInstallTransport.accepts(remote, from: local))
        print("Install transport passed")
    }
}
